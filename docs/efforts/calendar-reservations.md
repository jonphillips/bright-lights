# Effort — A reservation is one row, and it can log the visit

**Status:** Ready · **Summary:** A calendar event that matches a place pinned to its day folds into that place's row
(the event's time, the calendar mark, Log visit), and an event matched to a booked listing folds into the booking. A
reservation for a saved place that isn't pinned reads as that place, with Log visit. Place matching becomes tiered,
so a named reservation isn't lost to a neighbor's coordinates. A reservation for an unsaved place offers **Add
*venue***. No schema change.

**Implements:** [ADR-0019](../decisions/0019-the-calendar-and-stays.md) Amendment 2. Branch
`effort/calendar-reservations`. One PR. Queued after [calendar-pickers](archive/calendar-pickers.md).
**Model:** `StayCalendarProjection` (matching, `Row`, `Offer`, `TimelineRow`, `timelineRows`) and `StayGlance` in
`BrightLightsPlaces`. `StayPlanView` (`placeRow`, `pin`, `logVisit`, the timeline `switch`) and `CalendarEventRow`
in the app. `MapPlacePicker(initialQuery:)` and `PlaceOperations.add` for the Add offer, as `AddPlaceView` uses
them. `StayPlanOperations.pin` for the pin. `CalendarKit` is jon-platform's. Don't change it.

## Why

Jon, 2026-12-20, on While we're here: "can we do something smarter about matching dinner reservations and
including Log [visit]". His screenshot shows each matched dinner twice (the place row with its calendar mark, then the
calendar event), and an unmatched "Dinner at Arthur" with no Log visit. The amendment's Context has the diagnosis.

## Decisions pinned in this plan

### A — Matching (library)

1. **The venue recognizer.** `StayCalendarProjection.reservationVenue(for: CalendarObservedEvent) -> String?`, pure.
   Patterns are case-insensitive and run on the title. The venue comes out trimmed:
   - `^(breakfast|brunch|lunch|dinner|supper|drinks) (at|@) (.+)$`
   - `^reservations?( at|:| -| –)\s*(.+)$`
   - `^(resy|opentable|tock|sevenrooms)\s*[:\-–]\s*(.+)$`
   - `^(.+?)\s+(reservation|resy|opentable)$`
   - Before matching, strip a party-size or source tail: ` for \d+`, `, party of \d+`, ` \(\d+\)`,
     ` [-–|] (resy|opentable|tock)`.
   - When the title gives nothing, and the location has two or more lines and its first line has no digit, the
     first line is the venue only if the title or notes also mention resy, opentable, tock, sevenrooms or
     "reservation". This catches "Wenwen\n1025 Manhattan Ave…" without treating every multi-line location as a venue.
   A venue shorter than 2 characters, or one that's only a meal word, is nil.
2. **Tiered place candidates** replace the union in `matchingCandidates`. The first tier with any candidate is the
   candidate list, and the existing `count <= 1` rule decides:
   1. `normalized(place.name) == normalized(venue)`.
   2. The normalized name, at least 4 characters, appears in the normalized title or location on word boundaries.
      Then drop any candidate whose name is a proper substring of another candidate's.
   3. Street line: the first comma-separated segment of `place.address`, normalized with `avenue→ave`,
      `street→st`, `place→pl`, `boulevard→blvd`, must start with a house number and appear in the normalized location.
   4. Coordinates within **50 m**, only when `reservationVenue` is nil.
   `hasMatchingCandidate` (home commitments) uses the same tiers. Listing candidates are unchanged.
3. **Rows say what they matched.** `Row` gains `reservationVenue: String?`. `Offer` loses nothing but gains
   `.addPlace(venue: String)`, given when the venue is non-nil, no place or listing matches, and the event isn't
   dismissed. `.pinPlace` is no longer produced for a place match (ADR-0019 Amendment 2 D2). Leave the case only if
   removing it ripples beyond this file and the row view. Say which in the PR.

### B — Folding (library)

4. **`TimelineRow` carries the fold.** `.booking(WhatsOnItem, event: Row?)`, `.place(StayPlanPlace, event: Row?)`,
   and a new `.reservation(Row, Place)` for a matched place that isn't pinned to that day. `timelineRows` takes
   `places: [Place]` (for `.reservation`). It:
   - folds an event whose `matchedListingID` is a booking on that day into that booking, and drops the event row;
   - folds an event whose `matchedPlaceID` is a place pinned to that day into that place row, positioned at the
     event's start (not the meal anchor), and drops the event row. Several events matching one pinned place: the
     earliest folds, the rest show as `.calendar`;
   - turns an event matched to an unpinned place into `.reservation`;
   - leaves everything else as today.
   Unmealed pinned places (the view's `unmealedPlaces`) can fold too, so `timelineRows` returns them folded when an
   event matches them, and the view's `unmealedPlaces` excludes those. Put that in the library, not the view.
5. **`StayGlance` and `StayTripMap` follow.** `StayGlance` reads the new cases: a folded place shows once with the
   event's time, and a reservation shows as the place's name. `StayTripMap` already skips a matched event when the
   place is pinned. Make a `.reservation` pin once, at the place, targeting the event row.
   `shownDates` counts a day with a `.reservation`.

### C — The rows (app)

6. **Folded place row.** `placeRowLabel` shows the meal and, when folded, the event's time: "Dinner · 7:00 PM". It
   shows the calendar mark (the existing `matchedPlaceIDs` set can go, since the fold carries it). Log visit and
   "Went" are unchanged. The context menu adds **Open in Calendar** for the folded event.
7. **Folded booking row.** The existing calendar glyph, plus **Open in Calendar** in a context menu.
8. **Reservation row.** A new small view beside `CalendarEventRow`: calendar mark, place name (headline), the event's
   time and location (caption), the details button (`PlaceDetailView`), and **Log visit**. Log visit presents
   `LogPlaceVisitView(place:initialDay:initialMeal:)` with the event's day and `StayCalendarProjection.meal(for:)`.
   On save, one `database.write` runs `StayPlanOperations.pin(... day:, meal: ...)` then inserts the visit, as
   `logVisit` does. The context menu has **Not this** (the existing `dismiss(row.event)`) and **Open in Calendar**.
9. **Add offer.** `CalendarEventRow` renders `.addPlace(venue)` as a bordered **Add *venue*** button. It presents
   `MapPlacePicker(initialQuery: venue, title: "Add place")`, and selecting a result runs `PlaceOperations.add` as
   `AddPlaceView.select` does. Factor that selection into a shared function rather than copying it. The next read
   then matches the event (tier 1 or 2), and the row becomes a reservation row. Don't pin on add.

## Tests

In `StayCalendarProjectionTests`, with invented names only (the repo is public): "Le Lézard", "Lézard Lounge",
"Halfmoon Noodle", "Orchard Room".
- Recognizer: each pattern, the tails stripped, the location-first-line rule with and without a reservation word, and
  a meal word alone returning nil.
- Tiers: a named reservation with a second saved place 40 m away matches the named one (today's bug); "Lézard
  Lounge" beats "Le Lézard" when the title says "Lézard Lounge"; an address-only event matches by street line; a
  venue-less event matches by coordinates within 50 m and not at 80 m; a venue we don't have doesn't fall through to
  coordinates and offers `.addPlace`.
- Folding: a pinned dinner plus its event gives one `.place` row at the event's time; a booked listing plus its event
  gives one `.booking`; an unpinned match gives `.reservation`; two events for one pinned place fold the earliest;
  dismissing a reservation turns it back to `.calendar`.
- `StayGlanceTests`: a day box lists a folded dinner once.
UI tests: none new. Existing ones pass.

## Done when

The tests pass, verification lines 1 and 2 pass ([verification.md](../verification.md)), and closeout (ADR-0005
D16) appends the device gate below.

## Device gate (Jon)

**calendar-reservations:** (risk) TestFlight, iPad, While we're here, with the read calendar holding your January
reservations. Le Crocodile (pinned) shows once, reading "Dinner · 7:00 PM", with Log visit, and the "Dinner at Le
Crocodile" row is gone. Same for Wenwen. Dinner at Arthur shows either as Arthur with Log visit (if it's saved) or
with **Add Arthur** (if not). Tap Log visit on a reservation row, save, and it reads "Went", pinned to that day. The
Stays day boxes list each dinner once. Note any reservation title the recognizer missed.
