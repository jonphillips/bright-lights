# ADR-0019: The calendar and stays — read one chosen calendar live, show it on the stay's days, and offer what it suggests

*Status: proposed — 2026-12-11. Summary: Bright Lights reads **one calendar chosen on each device**, live, the way
it reads Reminders (ADR-0008 D7). It stores nothing from it and syncs nothing. A stay's days show what's on that
calendar. When an event lines up with a listing, a place or a flight, the app offers a change ("Mark booked?",
"Put Lilia on Thursday dinner?", "Start a stay on Jan 8?"), and only a tap makes it. The reading and writing code is
lifted from Galavant and from M10 S4 into jon-platform's `CalendarKit` (jon-platform ADR-0014). This replaces the
"calendar constraints" entry in PRODUCT's Later list.*

*Amended 2026-12-28 (Amendment 3, below, proposed): a second calendar, for one person's New York events, read beside
the shared one.*

*Extended 2026-12-30 by [ADR-0008 Amendment 5](0008-the-stay-plan.md) (proposed): an event during a stay counts as booked, and the offer to mark
its listing reads "Link to …". It still takes a tap.*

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

## Amendment 2 — a reservation is one row, and it can log the visit (proposed 2026-12-20)

### Context

Jon, 2026-12-20, looking at While we're here on the iPad: "can we do something smarter about matching dinner
reservations and including Log [visit]". In his screenshot, Le Crocodile is pinned to Monday's dinner and has a Log
visit button. The calendar's "Dinner at Le Crocodile, 7:00 PM, 80 Wythe Avenue" shows as a second row under it. Wenwen
and "Reservation: Wenwen" show the same way on Tuesday. "Dinner at Arthur" on Wednesday matched nothing, so it has no
Log visit and no offer.

Matching found Le Crocodile and Wenwen: the gray calendar glyph on their place rows is D4's mark. But the view never
dropped the matched event's row, which D4 says it should. The trip map already does (`StayTripMap` skips a matched
event's pin). Arthur most likely failed on D5's "more than one candidate": a place matches when its name is in the
event *or* its coordinates are within 100 m, so in Greenpoint any saved place next door makes a named reservation
ambiguous. (If Arthur isn't a saved place, D4 below covers it.)

### Decision

1. **A matched event and its place are one row.** When an event matches a place pinned to that day, the day shows
   the place's row only. It sorts at the event's time, reads "Dinner · 7:00 PM" (the pinned meal and the event's
   time), and keeps the calendar mark, Log visit and the details button. Its context menu gains **Open in
   Calendar**. The same goes for an event matched to a booked listing: the booking row stays and the event row
   goes. The fold happens in the library's timeline (`StayCalendarProjection.timelineRows`), so the stay plan,
   While we're here and the Stays day boxes all agree (Amendment 1 D5).
2. **A reservation for a saved place reads as that place.** When an event matches a place that isn't pinned to that
   day, its row shows the place's name, the event's time and location, the calendar mark, and **Log visit**,
   instead of D5's "Put *place* on *day, meal*" offer. The calendar already holds the place on that day, so pinning
   it first would be busywork. Nothing is written until a tap. Log visit opens the usual sheet with the event's day
   and meal (D5's meal from the time). Saving pins the place to that day and meal and logs the visit in one write,
   so the recap and "Went" read it like any plan item. Cancel writes nothing. **Not this** in the context menu
   dismisses the match (D5's dismissal, same key), and the event shows plain.
3. **Matching reads reservations, and names beat neighbors.** D5's place matching becomes tiered. The first tier
   with any candidate decides, and two or more candidates in it means no match, as before:
   1. **The venue's name.** A recognizer reads a venue from a reservation-shaped title ("Dinner at *X*",
      "Reservation: *X*", "*X* reservation", "Resy: *X*", "*X* for 2") or from the location's first line when it's a
      name over an address (Resy and OpenTable write it that way). A place whose name equals the venue matches.
   2. **A name in the text.** A place's name appears in the title or location as whole words (D5's rule, without
      matching inside words). When one candidate's name contains another's, the longer one wins.
   3. **The street address.** The event's location holds the place's street line (house number and street, with
      "Avenue" and "Ave" alike).
   4. **Coordinates within 50 m**, only when the event names no venue. A reservation at a place we haven't saved
      must not land on its neighbor.

   Listing matching (D5's first bullet) is unchanged, except that its names match on whole words too *(amended
   2026-12-25: a performer called Ona matched "Coronado Tavern", and the dinner vanished from the trip)*. Still
   deterministic, no model, a pure function with a fixture table of invented names.
4. **A reservation for a place we haven't saved offers to add it.** When tier 1's recognizer finds a venue and no
   place matches, the event offers **Add *venue***. It opens the Maps place picker searching the venue's name, and
   choosing a result adds the place as Places' Add does. The event then matches it, and D2 applies. Dismissing
   works as for D5's offers.

### Considered and rejected

- **Pinning automatically when a reservation matches.** It writes on a guess, and the house rule is that a tap makes
  every change (D5).
- **Keeping both rows and styling them as a pair.** Two rows for one dinner is what Jon is looking at. One row says it.
- **Asking a model to read the venue.** Reservation titles come from a few apps in a few shapes, and a recognizer
  with a fixture table covers them (jon-platform: deterministic before the model).

### Consequences

- No schema change. Dismissals stay device-local.
- The recognizer's patterns are tuned in the device pass against Jon's real calendar, and every fixture is invented
  (the repo is public).

## Amendment 3 — a second calendar, for one person's New York events (proposed 2026-12-28)

### Context

Jon, 2026-12-28: "It turns out, I'm going to be in NYC more than Wendy, so I need a way to pull in my NYC events to my
calendar. Can I allow a second calendar to sync, and I'll create one just for my personal NYC events?"

D1 reads one calendar on each device, the shared one. Two of the screens that read it treat an event that doesn't
name New York as time away: Stays shows a multi-day one as a trip between stays (Amendment 1), and When to come next
rules its week out (ADR-0020 D6). Adding Jon's calendar to the same read would make "Dentist, W 57th St" a reason not
to come to New York.

### Decision

1. **A second choice, "My New York calendar",** under "Read from" in Settings → Errands and calendar. Off by default,
   device-local and never synced, like the first (D1). Each works without the other.
2. **Everything on it is in New York.** That's what the calendar is for, so the app doesn't look for a place name:
   - Its events show on a stay's days, match listings and places, and make offers, as the first calendar's do.
   - They're never a trip between stays and never rule out a week.
   - An all-day event of two days or more offers a stay whatever its title says (D6's third case).
3. **Read together, shown once.** An event that's on both calendars shows once, as the shared calendar's. Each event
   keeps its own calendar's color.
4. **One failing doesn't hide the other.** If one can't be read, the other's events still show, with a line naming the
   one that's missing.

### Considered and rejected

- **Choosing any number of calendars.** The app would have to guess which ones mean New York and which mean home. Two
  named choices say it.
- **Stays that belong to one person.** A stay is the household's (ADR-0002), so one Jon adds for a solo trip shows for
  Wendy too, with its table openings. Whether that needs a "just Jon" mark is in `open-questions.md`, to decide after a
  solo trip or two.

### Consequences

- No schema change, and no `CalendarKit` change: its reader already takes one calendar at a time, and the app reads
  twice.
- As now, an event on a day no stay covers shows nowhere, unless it offers a stay.
