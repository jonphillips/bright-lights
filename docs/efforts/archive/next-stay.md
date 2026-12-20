# Effort — While we're here shows the next stay

**Status:** Ready · **Summary:** Between stays, While we're here shows the next stay day by day from its arrival,
under a header naming the stay and how far off it is, instead of "No current stay". The calendar's events show on
every day the screen shows, not only today, for the current stay and the next. No schema change, no model change.

**Implements:** [ADR-0008 Amendment 2](../../decisions/0008-the-stay-plan.md#amendment-2--while-were-here-shows-the-next-stay-proposed-2026-12-19).
Branches `effort/next-stay-a` and `effort/next-stay-b`: a paired run, per [NEXT_UP.md](../../NEXT_UP.md). Each is one PR, and one merges.
**Model:** `WhatsOnProjection` and `WhatsOnStayGroup` (`BrightLightsSchema/WhatsOnProjection.swift`), `StayWindows`
(`BrightLightsSchema/StayWindows.swift`), `StayCalendarProjection` (`BrightLightsPlaces/StayCalendarProjection.swift`),
and `WhatsOnScreen`'s `whileHereContent`, `whileHereCalendarProjection`, `readWhileHereCalendar` and toolbar
(`BrightLights/AppContainer.swift`).

## Why

Jon, 2026-12-19, quoted in the amendment: While we're here, Coming up and Stays draw a stay's days four ways, and
While we're here is blank about three weeks a month. This is the first step toward one view of a stay. He chose it
first.

## Decisions pinned in this plan

### The projection

1. **`WhatsOnProjection.whileHere` becomes an enum**, in `BrightLightsSchema`:

   ```swift
   public enum WhileHere: Sendable {
     case here(WhatsOnStayGroup)
     case next(WhatsOnStayGroup, daysUntil: Int)
     case noStay
     public var group: WhatsOnStayGroup? { … }   // the group in .here or .next
   }
   ```

   - `.here` is today's group, built exactly as today.
   - `.next` is built when there's no current stay and `nextStay` isn't nil. `daysUntil` is the count of New York
     days from today to the stay's arrival (1 the day before).
   - `.noStay` when neither exists.
2. **`whileHereGroup` takes where its days start.** For `.here` it's today's rule (`startsAt >= now − 2h`, running
   listings closing on or after today). For `.next` it's the arrival: performances with `startsAt >= arrivesOn`, and
   running listings with `closesAt >= arrivesOn`. The end, the extra day and the ordering don't change. The `.next`
   group's `title` is `StayWindows.title(stay, calendar:)`. The `.here` group keeps "While we're here".
3. **`StayCalendarProjection.shownDates(listingDays: [Date], calendarDays: [StayCalendarProjection.Day], from start: Date) -> [Date]`**,
   pure, in `BrightLightsPlaces`: the sorted union of `listingDays` and the dates of `calendarDays` that have at
   least one row with `matchedListingID == nil`, keeping only dates on or after `start`.

### The screen

4. **`whileHereContent` switches on `projection.whileHere`.**
   - `.here` and `.next` share one list body, given the group, the stay and the first day to show (today for
     `.here`, the arrival for `.next`).
   - `.next` puts a header row first, outside any section's title: the group's title as the headline,
     then "Starts in N days" ("Starts tomorrow" when N is 1) in secondary. It's a `NavigationLink` to
     `StayPlanView(stay:)`. Identifier `while-here-next-stay`.
   - `.noStay` shows `ContentUnavailableView` with "No stay planned", the `house` image, and the **Add stay** link
     as today. The "No current stay" label and the "Your next stay starts…" line go.
5. **Days.** The list's days are `shownDates(listingDays: group.days.map(\.date), calendarDays: calendarProjection?.days ?? [], from: firstDay)`.
   Each day's section shows its unmatched calendar rows (`CalendarEventRow`, as today's code does for today), then
   that day's listings, with the calendar mark on matched ones. A day with only calendar rows has no listing rows.
   The `.unavailable` line shows once, at the top of the first day, as today. Running and "If you stay through…"
   are unchanged.
6. **The calendar read** in `readWhileHereCalendar` and the stay in `whileHereCalendarProjection` use
   `projection.whileHere`'s stay (`.here` or `.next`), not `projection.currentStay`. The span is that stay's whole
   `dayRange`, as today.
7. **The toolbar's Plan button** shows for `.here` and `.next`, opening that stay's plan.
8. **No change to** `defaultScreen` (the app still opens on Coming up between stays), Coming up, Stays or the
   stay plan.

## Tests

- `WhatsOnProjectionTests`: update the existing `result.whileHere?` reads to `result.whileHere.group?`. New:
  - With no current stay and a stay arriving in 10 days: `.next` with `daysUntil == 10`, its title from
    `StayWindows.title`, a listing on the arrival day in its first day, a listing tomorrow (before the stay) absent,
    and a run that closes before arrival absent while one closing during the stay is in `running`.
  - A stay arriving tomorrow gives `daysUntil == 1`.
  - With a current stay and a later one: `.here`, unchanged from today's expectations.
  - With no stays, or only past ones: `.noStay`.
  - A tentative next stay gets its extra day, as a current one does.
- `StayCalendarProjectionTests`: `shownDates` with a listing day, a calendar-only day, a day whose only event
  matched a listing (listed once, from the listing), and a calendar day before `start` (left out), in date order.
- UI test in `NavigationAndReviewUITests`, adding a stay arriving 10 days after launch to the navigation seed if it
  has none: While we're here → `while-here-next-stay` reads "Starts in 10 days" → tap it → the stay plan opens.

## Done when

The tests pass, `scripts/check-drift.sh` passes, and closeout (ADR-0005 D16) appends the device gate below.

## Device gate (Jon)

**next-stay (feel):** TestFlight, iPad, between stays, with the shared calendar chosen. While we're here → the
header names the next stay and how many days off it is → its days show the same calendar events as that stay's
boxes on Stays, with kept listings under them → tap the header → the stay plan opens. Tell the architect whether
the screen is worth having between stays, and what you looked for and didn't find.
