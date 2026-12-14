# M12 — When to come next

*Architect, 2026-12-12. Arc: from stays entered by hand or offered by flights, to the Stays screen suggesting which
week to come next, from what's only on then, with the calendar ruling out weeks we're busy at home. The app scores;
people decide; nothing stored. Decision: [ADR-0020](../../decisions/0020-when-to-come-next.md), on
[ADR-0019](../../decisions/0019-the-calendar-and-stays.md)'s calendar reader. The repo is public, so every fixture uses
invented listings, venues, places and events.*

## Slice ledger

- [x] **S1** — Candidate weeks
- [x] **S2** — The calendar rules weeks out

Each slice is one dispatch, in this order. After S2, [M13](../M13-crowd-lists.md) follows.

**Merges:** no slice changes the schema. The architect merges each on approve.

## S1 — Candidate weeks

### Goal

ADR-0020 D1–D5: the Stays screen shows up to three candidate weeks with their reasons, and Add this stay. No calendar
yet. Branch `m12/s1-candidate-weeks`.

### Decisions pinned in this plan

1. **`NextStayWindows.make(...)`**, pure, in `BrightLightsTaste`, from the listings (canonical), sources, reactions,
   taste records, places, stays, the blocked days (`[Date: String]`, New York day → the event's title; empty in S1),
   today, and a calendar. It returns the candidates, the ruled-out windows (empty in S1), and whether anything stood
   out.
2. **Windows** as ADR-0020 D2: length from the median of past booked or tentative stays (nights, clamped 4–10, default
   7); starts from the later of today + 7 and the latest entered stay's end + 14, through today + 120; no overlap with
   an entered stay. Reuse `StayRules` for New York days and `CoveredListing.uncovered` for the listings, as
   `WhatsOnProjection` does.
3. **Weights** exactly as ADR-0020 D3. The latest reaction per listing (`WhatsOnProjection.latestReaction`). The
   last-chance rule for runs and seasonal places: it's open on a day of the window and closes before window end + 28
   days. A seasonal place's dates come from `PlaceSeason.resolve`, as `StayPlanProjection`'s On only now reads
   them; don't write another season reader.
4. **Choosing three:** score every window; take the best, then the best that doesn't overlap any taken, up to three,
   ties to the earlier start. A window under 2 isn't a candidate. Each candidate keeps its items, weight first, then
   date.
5. **Stretch** (D4): for each candidate, score the window one day longer at each end (never into an entered stay);
   when the better one adds 2 or more, the candidate carries that day and the items it adds.
6. **Reasons text**, pure and tested: a listing reads "*title*, *Mon d*" plus "· only then" for a single performance,
   or "*title*, closes *Mon d*" for a run; a place reads "*name*, until *Mon d*". The summary phrase counts listings
   and closings: "3 we'd want · 1 closing". Stretch reads "Through the *d*th adds *title*" (or "Arriving the *d*th
   adds…"), one item named, "and *n* more" after it.
7. **The Stays screen:** a **When to come next** section above Upcoming and current (below M11's From your calendar
   offers when both show). Each candidate row: dates ("Feb 9–15"), the summary phrase, up to three reasons, the
   stretch line. Tapping the row pushes a list of every item that counted, each opening its listing detail or place
   detail. **Add this stay** opens the stay editor through `StaySuggestionDraft`, departure tentative. When nothing
   stands out, the one line from D4.
8. **When it computes:** in the view, from the fetched data, like the recap. No caching.

### Tests

`NextStayWindows` with fixtures: a one-night talk choosing its week; a booked listing with no stay outweighing a busier
week of unscreened shows; an unscreened listing with show evidence at 0.8 counting and one at base rate not; a nightly
source's unscreened listing counting zero and its interested one counting; a run counting only in its last-chance week;
a seasonal place by priority; a passed listing ignored; windows never overlapping an entered stay or starting within
14 days of its end; median length from past stays and the default; three non-overlapping candidates with the tie rule;
stretch at either end; nothing standing out. Reasons text for each shape.

### Done when

- Tests pass, the builds are green through `quiet-run`, and SwiftLint is clean.

### S1 device pass (feel)

(feel) TestFlight, iPad. Stays → When to come next shows up to three weeks with reasons you recognize, or the Nothing
stands out line → tap a week → every item opens its detail → Add this stay → the editor opens with those dates,
tentative. Tell the architect whether the weeks feel right and what's missing from the reasons. It lapses after 21
days like any feel gate; the weights are pinned in tests, so what it checks is taste, which daily use reports.

## S2 — The calendar rules weeks out

### Goal

ADR-0020 D6–D7: with a calendar chosen, home commitments rule weeks out, and the section says how many and why.
Branch `m12/s2-calendar-rules-weeks-out`.

### Decisions pinned in this plan

1. **`HomeCommitments.blockedDays(...)`**, pure, in `BrightLightsPlaces` beside `StayCalendarSuggestions`, from a
   `CalendarRead` over the candidate range, the listings and places, returns `[Date: String]` (New York day → the
   event's title; the earliest event's title when a day has several). An event blocks when it's busy, not recurring,
   not a Bright Lights event (ADR-0019 D4's notes line), not a New York event, and not a match (ADR-0019 D5). An
   all-day or multi-day event blocks each of its New York days.
2. **The New York test** is one function shared with `StayCalendarSuggestions`: a flight landing in or leaving New
   York (its existing recognizer), or a title or location naming New York, NYC, Manhattan, Brooklyn or Williamsburg.
   Extract it from S3's span recognizer without changing what that recognizes; S3's fixture table must still pass.
3. **Matching** reuses `StayCalendarProjection`'s listing and place matching. `matches` needs a stay plan for its
   offers, so split the candidate search (which listings and places an event names) out of it, unchanged, and call
   that. Any candidate, even more than one, means the event isn't a home commitment. S2's existing tests must still
   pass.
4. **`NextStayWindows`** rules out every window containing a blocked day and returns those windows with their first
   blocking title. Candidates are chosen from the rest, as S1.
5. **The section's foot:** "*n* weeks ruled out by the calendar" when any are, counting distinct non-overlapping weeks
   as S1 chooses candidates (so it isn't every start day). Tapping it lists them, "Feb 2–8 · *event title*". When the
   calendar is off or can't be read, one line, as the stay plan's: "Calendar not read; weeks aren't checked against
   it."
6. **When it reads:** with M11's Stays read (on appear and when the app comes forward), over today through today + 130.

### Tests

- `blockedDays`: a dentist appointment blocking its day; a weekly recurring class ignored; a free event ignored; a
  flight to New York and a "Brooklyn" all-day event ignored; an event matching a kept listing ignored; a Book-it event
  ignored; a three-day all-day event blocking three days; two events on one day.
- S3's recognizer fixture table unchanged and passing.
- `NextStayWindows`: a blocked day removing its windows and the next best taking its place; the ruled-out list and
  its count.

### Done when

- Tests pass, the builds are green through `quiet-run`, and SwiftLint is clean.

### S2 device pass

A risk gate: fixtures can't know how real home commitments are written, and a misread hides a week. TestFlight, iPad,
shared calendar chosen. Stays → a week you're busy at home isn't a candidate → tap "weeks ruled out" → it's listed with
the event that ruled it out → a week with only New York events (a flight, a Resy table) isn't listed. Tell the
architect any home commitment that didn't rule its week out, with its title (it may live on another calendar), and any
New York event that wrongly did.
