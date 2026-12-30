# Effort — A show with no stated time says so

Status: Ready
Summary: A show whose page gives only a date reads "time not stated" instead of 12:00 AM, and stays in What's On for the whole day instead of vanishing at 2 AM. A time we already know is never replaced by a missing one. A venue's "Closed" nights stop appearing as shows, and capturing one event page no longer adds its show twice. No schema change.

**Implements:** [ADR-0004 Amendment 2](../../decisions/0004-one-extraction-engine.md). One dispatch, one PR. Takes both open bugs,
**model-midnight** and **event-page-twin**. Every fixture is invented.

- [ ] **S1** — Time not stated, and one show per capture

## What the data shows (the mini's snapshot, 2026-12-29)

- 56 of 2,585 listings are single performances at exactly midnight in New York. By their titles, none is a midnight show:
  - 39 model rows from pages that list dates only or cut the time: Kings Theatre 18 (fixed by #255), 92NY 10 of its 11,
    Strand 9 of its 25, The Skint 2.
  - 7 Brooklyn Bowl rows titled "Closed", "Closed for a Private Event" or "Closed for Christmas".
  - 1 model row from the NY Comedy Festival.
  - 9 JSON-LD rows: 7 from Eventbrite and 2 multi-day passes. So this isn't only the model's doing.
- No check report has ever counted a date-only drop. The prompt calls a date without a time invalid, so the model writes
  `T00:00:00` or leaves the show out, and the engine never hears about it.
- **It hides shows.** `WhatsOnProjection.isOn` keeps a performance until two hours after its start, so one stored at midnight
  leaves What's On at 2 AM on its own day, even if we kept it. `NewProjection` drops it at midnight.
- 92NY and the Strand are manual sources (92NY's robots.txt answers with a bot challenge, the Strand with a 403), so the Mac can't
  read their event pages for the time, as it does for Kings Theatre.

## S1 — Time not stated, and one show per capture

### The time

1. **`ExtractedListing.Time` gains `.day(Date)`,** the start of a New York day. One function turns a start into `.day` when it falls
   exactly on midnight in New York and `.performance` otherwise. The engine's rungs and `Listing.time`'s getter both use it, so rows
   already stored read correctly with no migration and no writes. `.day` stores as that midnight with no `closesAt`.
   - A real midnight show also reads "time not stated". That loss is accepted (A2 D1); say so in a comment there.
   - The hash key for `.day` uses the same text as `.performance` at that instant, so no stored key changes.
2. **The model may say it doesn't know.** The prompt asks for `yyyy-MM-dd` in `startsAt` when the page prints no clock time for the
   show, and says never to write 00:00 or guess. `modelListing` keeps a date-only start as `.day`. The date-only drop, its
   counter and its warning go. A clock-only start is still dropped. `modelExtractionVersion` becomes "4", so each model
   source is read once more on its next check.
3. **A known time survives a missing one.** In `Listing.reconcile`, when an item is `.day` and its row is a performance with a real
   time on the same New York day, the row keeps its `startsAt` and its `rung`. On another day, the item wins.
4. **It lasts all day.** `Listing` gets one property for the moment it's over: a performance's start, or the end of the New York day
   for a `.day` or a run's last day. `NewProjection` and `ClearedListingRows` compare against it. `isOn` and the
   `performanceStart` filter in `stayListings` keep a `.day` through its day, and keep their two hours for timed shows. This also
   keeps a run in Events to Review on its last day.
5. **It matches the calendar.** In `StayCalendarProjection.matchingCandidates`, a `.day` listing skips the one-hour test, but then its
   title or first performer must match: the venue or room alone isn't enough. A booked `.day` show takes its place in the
   day, and its time in the stay card, from the matched event.
6. **Every place that prints a start** says the date, then "time not stated" (ADR-0018's words), or just "Time not stated" where the row
   prints only a time. Switch on `Listing.time`, so the compiler finds them:
   - `ListingRow`, the detail's When, `ScreenList.metadata`, `StayPlanView`, both lists in `SourcesView`, `CaptureScreen.listingDate`;
   - `StayGlance.Item.booking`'s time becomes optional, and the card prints the title alone, as it does for an event;
   - `TastePrompt` prints the date alone;
   - the chat's `time` is left out of `StayBookingOutput` and `ListingOutput`, and the tools' descriptions say what that means.
     Today it's also "00:00" for a run; leave it out there too.
7. **A closed night isn't a show.** `modelListing` drops a title that is "Closed" or starts "Closed for ", ignoring case, and counts it
   in a warning like the other drops.

### One show per capture

8. **`ExtractionEngine.deduplicated` also joins a twin.** An item with a hash key is dropped when exactly one other item in the same
   extraction has a key of its own, the same title (normalized, ignoring case) and the same start, and their rooms don't differ
   (equal, or either is missing). The one that stays takes the room, ticket link, on-sale date and performers it lacks, and the
   twin's status if its own is `.listed`.
   - Two items with keys of their own are never joined, and a hash that fits two of them stays (ADR-0002 A2 D3).
   - With one item left, `reconcile`'s own twin rule can fold in a double that an earlier capture stored. Test it.

**Tests.** Package, each seen failing first where it's a bug:

- model: a date-only start and a `T00:00:00` start both become `.day`; a clock-only start is dropped; "Closed for a Private Event" is
  dropped, and "Closed Captions Live" isn't;
- JSON-LD: a date-only start is `.day`, with the key it has today; a date-only end on a later day is still a run. `HuntLateShowTests`
  and `modelRejectsDateOnlyPerformance` change to match;
- reconcile: a `.day` item leaves a 7:30 PM row alone on the same day and moves it on another; a timed item fills in a `.day` row;
- a kept `.day` show is in What's On and its stay at 11 PM on its day and gone the next; a timed show still leaves after two
  hours; Events to Review keeps a `.day` show and a run's last day;
- calendar: a `.day` listing matches an evening event by title, not by venue alone;
- the chat leaves `time` out for a `.day` show and a run;
- twins, through `BrowserCapture`: one page with two `Event`s, one with a `url`, writes one row; a stored double becomes one row
  with its reaction; two URLs with one title and start stay two; a hash that fits two stays.

UI, in `StaysUITests`: a booked show with no stated time says "time not stated" on its trip, and not 12:00 AM.

**Done when:** those pass, `scripts/verify` is green, and closeout has run.

**Device pass:** none for Jon. After the mini's next install and one night's checks, the architect reads the check report and
the snapshot: no source lost shows to the new prompt, and Brooklyn Bowl has no new "Closed" rows.

## Out of scope

- Finding the missing times. Capturing a show's own event page in the browser fills its time in when that page prints one.
- A synced "time unknown" field (A2, rejected).
- Doubles across two pages of one source.
