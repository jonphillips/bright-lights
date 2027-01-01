# ADR-0025: Try for a table — a restaurant you want a booking at on every stay, until you get one

*Status: proposed — 2026-12-22. Summary: A restaurant can be marked **Try for a table**. While it's on, every upcoming
stay counts, with nothing pinned: Coming up shows when each night's booking opens, and the chosen calendar gets one
"Book it" event, for the first night. **Got it** records the night and ends the alerts for that stay; **Not this time**
skips the stay. The switch stays on for the next one. It isn't a standing: a place never tried and an old favorite can
both have it. Adds one column on `places` and one small synced table, so it owes a Production schema deploy.*

*[Amendment 1](#amendment-1--coming-up-says-each-restaurant-once-proposed-2026-12-28) proposed 2026-12-28: Coming up
shows a restaurant's next opening only, its two answers are buttons, and an opening can be added to the calendar.*

## Context

Jon, 2026-12-22: "There are restaurants I would like to get a reservation 'at' and am happy to try for each stay to see
if my Resy fingers get lucky. So restaurants should have some status there of 'if I can get a booking when I am in town
I would go there' … that notes future stays and alerts me of booking dates relative to those."

What exists:

- **ADR-0018 D10 and D11** turn a booking rule into a moment only for a place pinned to a stay (ADR-0008). The openings
  show in Coming up, and one device keeps "Book it" events on a chosen calendar. Pinning each wished-for restaurant to
  each new stay by hand is the step that gets forgotten, and a missed release is a missed table.
- **ADR-0008** calls going somewhere during a stay a fact about the stay, not the place. That holds for "this time we
  finally go to Peter Luger". This is the other kind: a wish that outlives any one stay.
- **ADR-0007 D2** gives a place one standing. "To try: high" doesn't fit, since the same wish applies to a place that's
  tried and loved.
- **Nothing says a table is booked.** A pin with a day looks the same before and after the booking, so its opening keeps
  alerting.

## Decision

1. **Try for a table is a switch on the place,** beside its standing. Shared by the household, with no owner. Stored as
   `Place.triesForTableSince: Date?`: nil is off, and the date tells the refresh queue when the wish began (D7). It's
   offered for food and drink. It has no effect while a place is Not for us, closed for good, or walk-in only.

2. **While it's on, every stay that hasn't ended counts.** The openings are computed from places, rules and stays, as
   pinned ones are. Nothing is written when a stay is added, so a changed or deleted stay needs no cleanup. A pin with a
   day narrows that stay to that day. A pin without one adds nothing.

3. **Every night is a chance, and the first is the alert** (Jon, 2026-12-22).
   - The nights run from arrival to the night before departure, leaving out nights its hours say it's closed or its
     season is over. An open-ended stay uses the seven days ADR-0008 already assumes.
   - **Coming up** has one row per restaurant and stay, for the next night still to open: "Lilia · Sun Mar 15 opens
     tomorrow 9:00 · Sat Mar 14 open now". A rule that opens every night at once shows them together.
   - **The calendar gets one event per restaurant and stay,** at the first night's opening. If that has already passed
     when the stay is added, there's no event, and Coming up says "Booking open now".
   - The row stays through the stay's last night, since a table can turn up late.

4. **Got it and Not this time settle one stay.**
   - **Got it** asks which night, and which meal if the place serves more than one. It pins the place to that day and marks
     the table booked.
   - **Not this time** skips the stay, and removes the place's pin from it if there is one.
   - Either one ends that stay's rows and removes its event if booking hasn't opened yet. Both can be undone. Got it also works on a
     place that's only pinned, which closes the gap above.
   - The switch isn't touched. Turning it off is its own tap, since getting a table once isn't a reason to stop.

5. **The outcome is its own row,** `TableOutcome`, one for each stay and place, `booked` or `skipped`. The night lives on the
   pin, so it's stored once. A skipped place has no pin, so the outcome can't be a column there.

6. **It's findable.** Places' Filters menu gains **Trying for a table**. A stay's plan lists the restaurants being
   tried for and not yet settled, with the same two actions.

7. **A place with no rule can't alert, so it's looked up first.** Turning the switch on puts a place with no booking rule
   in the first tier of ADR-0018's refresh queue until a refresh is accepted after that date. Its detail says "No booking rule
   yet. The next refresh looks for one."

## What was rejected

- **A new standing, or using To try: high.** It would hide whether we've been, or leave favorites out.
- **A label with behavior.** Labels are our own vocabulary (ADR-0013), and renaming one shouldn't stop alerts.
- **Pinning automatically to every new stay.** It would fill This stay with places we don't have, two devices could
  both write it, and "Didn't get to" (ADR-0008 D6) would list every miss.
- **An event for every night.** Five restaurants over four nights is twenty alerts.
- **Booking it, or watching for cancellations.** The app never logs in to a booking site.

## Consequences

- One Production deploy: `places.triesForTableSince` and the `tableOutcomes` record type.
- The mini's chat helper is reinstalled after the migration, as for any new one.
- `BookingWindowKit` is unchanged. The step from meal to opening is still each app's own (jon-platform `SEAM-LEDGER.md`,
  "From a planned meal to its booking opening").

## Amendment 1 — Coming up says each restaurant once (proposed 2026-12-28)

### Context

Jon, 2026-12-28, with a screenshot of Coming up: "I should be able to dismiss a Trying for a Table if I don't want it
for that visit. And any restaurant for which the booking window has not opened should only show once in the deadlines.
And maybe on this screen, have a button to add the booking date to the calendar?"

- I Cavallini has three Deadlines rows, one for each of the next three stays (D3). Only the first can be acted on.
- **Not this time** does what Jon asked for, but it's only in the row's swipe and long-press menu, and he didn't find it.
- **Booking reminders** (Settings → Errands and calendar) already puts openings on a calendar, for the one device it's
  turned on for. Nothing in Coming up says whether an opening is there.

### Decision

1. **One waiting row per restaurant.** Among a restaurant's openings that are still ahead, pinned or tried for, Deadlines
   shows the earliest. When two open at the same moment, the earlier stay's shows. The next one takes its place when that
   one opens or is settled. A row for nights that can already be booked always shows, so nothing bookable is hidden.
   This changes only Coming up: each stay's plan and the calendar events are as before (D3, D4).
   In Possible Bookings' groups (ADR-0008 Amendment 6 D9), a try with one night open and a later one still to open has a row
   in each: Open now for the nights that can be booked, Opening for the next release.
2. **The two answers are buttons.** A **Trying for a table** row shows **Got it** and **Not this time** under its text.
   These rows are few, and each one is a question. Deadlines rows keep both in the swipe and the long-press menu.
3. **Add to Calendar on a waiting row.** It opens the system's event editor, filled in as Booking reminders would fill
   it: title, time, alerts, booking link and notes. It starts on My New York calendar when one is chosen (Jon, 2027-01-01). Jon can
   pick another, and taps Add. It needs no setting turned on.
4. **A row whose opening is on a calendar says so,** with a calendar mark in place of the button. The app looks for its
   own event ("Added by Bright Lights") for that restaurant at that moment, on any calendar the device can read. So the
   mark also shows on the iPad for an event the iPhone made. Without calendar access, the button always shows.

### Considered and rejected

- **A visible … on each row.** jon-platform's row rule keeps actions out of a trailing glyph. Labelled buttons, only
  where the row is a question or has one obvious next step, are the narrow exception Jon asked for.
- **A "+2 later stays" line.** Jon asked for the restaurant once. The later openings are in each stay's plan.
- **The button turning on Booking reminders.** It would add every opening when Jon asked for one.

### Consequences

- No schema change.
- An event added with the button is Jon's: if the rule or the stay changes, the app doesn't move it. Turning on
  Booking reminders later can add a second event for the same opening.
