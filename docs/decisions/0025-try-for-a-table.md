# ADR-0025: Try for a table — a restaurant you want a booking at on every stay, until you get one

*Status: proposed — 2026-12-22. Summary: A restaurant can be marked **Try for a table**. While it's on, every upcoming
stay counts, with nothing pinned: Coming up shows when each night's booking opens, and the chosen calendar gets one
"Book it" event, for the first night. **Got it** records the night and ends the alerts for that stay; **Not this time**
skips the stay. The switch stays on for the next one. It isn't a standing: a place never tried and an old favorite can
both have it. Adds one column on `places` and one small synced table, so it owes a Production schema deploy.*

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
