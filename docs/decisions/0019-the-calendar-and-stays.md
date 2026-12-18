# ADR-0019: The calendar and stays — read one chosen calendar live, show it on the stay's days, and offer what it suggests

*Status: proposed — 2026-12-11. Summary: Bright Lights reads **one calendar chosen on each device**, live, the way
it reads Reminders (ADR-0008 D7). It stores nothing from it and syncs nothing. A stay's days show what's on that
calendar. When an event lines up with a listing, a place or a flight, the app offers a change ("Mark booked?",
"Put Lilia on Thursday dinner?", "Start a stay on Jan 8?"), and only a tap makes it. The reading and writing code is
lifted from Galavant and from M10 S4 into jon-platform's `CalendarKit` (jon-platform ADR-0014). This replaces the
"calendar constraints" entry in PRODUCT's Later list.*

## Context

Jon, 2026-12-11: stays should line up with "tickets, reservations that end up on our iCal". Tickets, Resy and
OpenTable tables, and flights already reach the calendar without passing through Bright Lights. Today a stay's
plan shows only what was entered in the app.

Galavant does this with its ADR-0034: the calendar is in charge of real commitments, and a shared record of
changes, with questions to resolve, keeps the plan in step. Bright Lights doesn't plan stays as an itinerary
(PRODUCT, ADR-0008), so it doesn't need that record. Jon chose the lighter way on 2026-12-11: "let's go with all
your recommendations and we'll see how it feels", reading one chosen calendar.

What's already there: Bright Lights writes Book-it events to a calendar Jon chooses on one device (ADR-0018 D11),
and reads one shared Reminders list without copying it (ADR-0008 D7). Stays are New York days (`StayRules`).

## Decision

1. **One calendar, chosen on each device.** Settings → **Calendar** → "Read from". Off by default. Turning it on
   asks for full calendar access, which Book-it already asks for. The choice is device-local and never synced,
   since calendar identifiers describe one device's accounts. Wendy picks the shared calendar on her own devices.
   The checking Mac never reads it.
2. **Read live, store nothing.** Each device reads the calendar when a screen that shows it appears, and when the
   app comes forward. No event, title or identifier goes into the database. A suggestion becomes ordinary Bright
   Lights state only when someone taps it: a reaction, a plan item, a stay. If the calendar can't be read (no
   access, nothing chosen, the calendar gone), the screens say so in one line and everything else works. Not
   seeing the calendar never hides or changes anything (jon-platform ADR-0014 D3).
3. **Which days.** For a stay, all of its days from arrival through departure, the whole first and last day
   included, with an open departure counting as seven days as elsewhere. Days are New York days: an event at a real
   time lands on its New York date, while floating and all-day events keep their own dates.
4. **A stay's days show the calendar.** Each day in the stay plan (ADR-0008 D2) lists its calendar events beside
   what's booked in the app, by time, marked as from the calendar. All-day events show as a line at the top of the
   day, not as a busy block. Tapping one opens it in Calendar. Events Bright Lights made itself (Book-it) aren't
   shown: their notes end with the line "Added by Bright Lights", so every device can tell. An event that matches something in the app (D5) isn't shown twice: the app's row gets a calendar mark.
5. **Matching is deterministic and only ever offers.** No model is involved.
   - **A listing:** a kept listing starting within an hour of the event's start, on the same day, whose venue,
     title or performers match the event's title or location. If it's already booked, it gets the calendar mark.
     If not, the event offers **Mark booked**.
   - **A place:** the event's title or location contains the place's name, or its coordinates are within 100 m of
     the place. If the place is already on that day of the stay, it gets the calendar mark. If not, the event
     offers **Put *place* on *day, meal***, the meal read from the time (ADR-0007 D4's vocabulary).
   - **More than one candidate** means no offer. The event just shows.
   - Each offer can be dismissed. Dismissals are kept on the device, keyed by the event's identity and start, so
     an offer that's waved off stays gone unless the event moves.
6. **Stays from the calendar.** Looking ahead six months, the Stays screen offers what the calendar implies:
   - **A flight into New York** (an event naming JFK, LGA or EWR, or New York, as where it lands) on a day no
     stay covers: **Start a stay on *date***, with an open departure.
   - **A flight out of New York** during a stay whose departure is open or tentative: **Set departure to *date***,
     as booked.
   - **An all-day event spanning several days** whose title names New York, NYC, Brooklyn or Williamsburg, with
     no stay overlapping it: **Add a stay *dates***.

   The recognizers are a small pure function with a fixture table, tuned on Jon's real calendar in the device
   pass. Every fixture is invented: the repo is public.
7. **What's lifted.** The time values, the EventKit snapshot and reader, the day span, and the planner for
   app-made events move into jon-platform's `CalendarKit` (jon-platform ADR-0014), and Book-it moves onto it.
   Matching, offers and dismissals stay here.

## Considered and rejected

- **Galavant's whole approach** (ADR-0034: a shared record of calendar changes, changes applied automatically,
  questions to resolve, provenance). It's built for an itinerary, and Bright Lights deliberately has none. Jon
  chose to try the lighter way first. If it feels thin, the record can come later on the same `CalendarKit`.
- **Applying matches automatically** (a matching event marks a listing booked). The house rule is that the app
  offers and people decide, and a wrong match would be invisible.
- **Every calendar the device can see.** Jon chose one. It also keeps a work calendar out of a stay.
- **Copying events into the database** so both phones agree. Each phone reads the same shared calendar, so they
  already do, as with Reminders.
- **Writing the stay plan to the calendar.** Galavant tried a mirror and dropped it (its ADR-0034 §11). Book-it
  events stay the one thing Bright Lights writes.

## Consequences

- No schema change. The calendar choice and dismissals are device-local settings.
- Resy and OpenTable usually save to the default calendar. For their tables to show, that default needs to be the
  chosen one, or the event moved to it. The device pass checks how this works out in practice.
- M2's "when should we come next" can later read commitments at home through the same `CalendarKit` reader. It's
  out of scope here.
- Book-it events gain a last line in their notes, "Added by Bright Lights", so a device reading the calendar
  can leave them out (D4) even when Book-it is off on it.

## Amendment 1 — the Stays screen at a glance, and our trips between stays (proposed 2026-12-17)

### Context

Jon, 2026-12-17, looking at the Stays screen on the iPad: "I still want to be able to tap through and look at a
visit as you have it today, but it would be nice if this page was a bit more at-a-glance … 1) Have each stay be a
set of day boxes, à la a calendar, which shows the scheduled items for that day. Maybe the visits don't need to
align on a Sunday-Saturday grid … 2) if there are multi-day items on our calendar between the stays, I'd like those
mentioned briefly … so I have a good sense of when we are actually home."

Today each upcoming stay is one row with its dates and "Tentative". What's planned on its days is a tap away, in
the stay plan (ADR-0008 D2, D4 above). The calendar is already read on the Stays screen, six months ahead, for D6's
offers and ADR-0020's ruled-out weeks.

### Decision

1. **Each upcoming or current stay is a card of day boxes.** One box per day of the stay (D3's days), laid out in
   order and wrapping to the width, not on a Sunday–Saturday grid. Above each box, its weekday and date ("Sat 3").
   Inside, what the stay plan shows for that day, in its order: the calendar's events (all-day first), bookings,
   and places pinned to that day. Short lines, a few per box, then "+2 more". Offers, errands and places not on a
   day stay in the stay plan. Today's box is marked.
2. **Tapping the card opens the stay plan**, as the row does now. Editing and deleting stay in its context menu.
   Past stays keep their one-line rows.
3. **Trips between stays.** A multi-day event on the calendar that falls between today and the end of the last
   stay, outside the stays, shows as one quiet line in date order among the cards: "Jan 12–15 · Boston". Multi-day
   means an all-day event of two or more days, or a timed one of 12 hours or more crossing midnight (a hotel night
   counts; a red-eye doesn't). Free or busy doesn't matter, since all-day events default to free. New York events,
   Bright Lights' own and repeating ones are left out, as in ADR-0020's home commitments. The lines aren't tappable,
   and nothing about them is stored (D2).
4. **The read reaches the last stay.** The Stays screen reads the calendar through the later of six months ahead
   and the last stay's last day, so a far stay's boxes have their events too.
5. **Deterministic, no model, no schema change.** The boxes come from the same projections the stay plan uses, so
   both screens always agree.

### Considered and rejected

- **A week grid aligned Sunday to Saturday.** Jon didn't want it, and stays rarely start on a Sunday.
- **A "home N days" line between stays.** It would claim more than one chosen calendar knows. The trip lines and
  the gaps between cards say it without the claim. It can come later if the trips alone feel thin.
- **Showing trips after the last stay.** Jon asked for between stays; weeks further out are ADR-0020's job.
