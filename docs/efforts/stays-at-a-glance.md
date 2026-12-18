# Effort — The Stays screen at a glance

**Status:** Ready · **Summary:** On the Stays screen, each upcoming or current stay becomes a card of day boxes
(weekday and date above each, the day's events, bookings and pinned places inside), not aligned to a week grid.
Tapping a card still opens the stay plan. Multi-day trips on the calendar between stays show as one quiet line each
("Jan 12–15 · Boston"), so the time at home reads at a glance. No schema change, no model.

**Implements:** [ADR-0019 Amendment 1](../decisions/0019-the-calendar-and-stays.md#amendment-1--the-stays-screen-at-a-glance-and-our-trips-between-stays-proposed-2026-12-17).
Branch `effort/stays-at-a-glance`. Queued after [every-source](archive/every-source.md).
**Model:** `StaysView` (`BrightLights/StaysView.swift`: `stayRow`, `readCalendar`, `stayTitle`),
`StayPlanProjection` and `Stay.dayRange` (`BrightLightsSchema/StayPlan.swift`), `StayCalendarProjection` and its
`timelineRows` (`BrightLightsPlaces/StayCalendarProjection.swift`), `HomeCommitments` (its day arithmetic and its
filters), `StayCalendarSuggestions.isNewYorkEvent`, `StayWindows.title` (`BrightLightsSchema/StayWindows.swift`).

## Why

Jon, 2026-12-17, quoted in the amendment. The Stays screen lists each stay as dates and "Tentative"; what's on its
days is one tap away, and our other trips aren't on it at all.

## Decisions pinned in this plan

1. **`StayGlance`, pure, in `BrightLightsPlaces`.**
   - `days(plan: StayPlanProjection, calendar: StayCalendarProjection, newYork: Calendar) -> [StayGlance.Day]`.
     A `Day` has `date` and `items: [Item]`. `Item` is an enum: `.event(title:, time: Date?)` (nil for all-day),
     `.booking(title:, time: Date)`, `.place(name:, meal: Meal?)`.
   - Items come from `StayCalendarProjection.timelineRows` for that day, so they match the stay plan's order and its
     de-duplication of matched events, then the day's places with no meal, by name. Offers and errands aren't items.
2. **`AwayTrips`, pure, in `BrightLightsPlaces`:**
   `trips(from read: CalendarRead, stays: [Stay], today: Date, calendar: Calendar) -> [AwayTrip]`, where `AwayTrip`
   has `title`, `firstDay`, `lastDay` (New York start-of-day dates) and an `id` from the event's identity.
   - Empty unless the read is `.events` and some stay's last day (`StayWindows.lastDay`) is today or later.
   - An event counts when it covers two or more New York days by `HomeCommitments`' day arithmetic (move it to an
     `internal` helper both call), and is all-day, or timed and at least 12 hours long.
   - Left out: `isNewYorkEvent`, Bright Lights' own (the `BookingCalendarPlan.marker` line), recurring. Availability
     is ignored.
   - Kept when at least one of its days is from today through the last stay's last day and inside no stay.
   - The same title over the same days once. Sorted by `firstDay`, then title.
3. **The date title.** Add `StayWindows.rangeTitle(first:last:calendar:)` ("Jan 12–15", "Jan 29–Feb 3", one day
   "Jan 12"), and have `title(_:)` call it. Stay rows and cards use `StayWindows.title` in place of `StaysView`'s
   private `stayTitle`, so Stays reads as the ribbon does ("Jan 3–8?").
4. **The card, `StayGlanceCard`,** replacing `stayRow` for upcoming and current stays:
   - A `NavigationLink` to `StayPlanView(stay:)` whose label is a header line (the title in `.headline`, then
     "Booked", "Tentative" or "Open departure" in secondary) over a `LazyVGrid` of
     `GridItem(.adaptive(minimum: 112), spacing: 8)`. The existing context menu (Edit, Delete) moves onto it.
   - Each box: above it, "Sat 3" in `.caption.weight(.semibold)`, secondary; a box whose date is the 1st of a month,
     or the stay's first day, reads "Sat Jan 3". Below, a rounded rectangle (corner 8, `.quaternary` fill) at least
     72 pt tall, its items as single lines in `.caption`, truncating at the tail: an event or booking is its time
     then its title ("7:30p Lilia", "8p Union Hall show"; all-day events have no time), and a place is its name.
     At most 4 lines, then "+N more" in secondary. An empty day is an empty box.
   - Today's box has a 2 pt accent-color border and its date line in the accent color.
   - VoiceOver: each box reads "Saturday, January 3: 7:30 PM Lilia, Union Hall show", or "Saturday, January 3:
     nothing planned".
   - Past stays keep their rows, with the new title.
5. **Trip lines.** In "Upcoming and current", cards and trips are one list sorted by first day (a stay before a trip
   on the same day). A trip row is one line in `.subheadline`, secondary: `Image(systemName: "suitcase")`, then
   "Jan 12–15 · Boston", the title truncating at the tail. Not tappable. VoiceOver: "Away, January 12 to 15,
   Boston".
6. **The read.** `readCalendar()`'s `dayCount` becomes the larger of 183 and the days from today through the last
   stay's last day, plus one. iOS only, as now: on the Mac the boxes show the app's items, and there are no trip
   lines.
7. **The projections per stay.** `StaysView` builds a `StayPlanProjection` and `StayCalendarProjection` for each
   card from the data it already fetches, adding `@FetchAll private var planItems: [StayPlanItem]`, with dismissals
   read as `StayPlanView` reads them.

## Tests

`StayGlanceTests` and `AwayTripsTests` in `BrightLightsPlacesTests`, every event invented:
- `StayGlance`: a day with an all-day event, a timed event, a booking and a dinner place comes out in that order; an
  event matching a booking appears once; a place with no meal comes last; an empty day has no items; the day count
  matches the stay's days, open departure included.
- `AwayTrips`: a three-day all-day trip between two stays is kept; a one-day all-day event isn't; a 20-hour hotel
  night is kept and an 8-hour red-eye isn't; a free all-day trip is kept; New York, Bright Lights and recurring
  events aren't; a trip inside a stay isn't, one overlapping a stay's last day is; one after the last stay isn't; a
  trip that began yesterday keeps its real first day; duplicates merge; no stays or an unavailable read gives none.
- `StayWindowsTests`: `rangeTitle` same month, across a month, one day.

## Done when

The tests pass, `scripts/check-drift.sh` passes, and closeout (ADR-0005 D16) appends the device gate below.

## Device gate (Jon)

TestFlight, iPad, with the calendar chosen in Settings:
1. Stays: each upcoming stay is a card of day boxes with the weekday and date above each, and your real
   reservations, tickets and pinned places inside. Tap a card and the stay plan opens as before.
2. A trip on the calendar between stays shows as one line in the right place. A one-day event doesn't.
3. iPhone: the boxes wrap, and the card still opens on a tap.
