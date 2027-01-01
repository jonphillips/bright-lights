# ADR-0008: The stay plan — a list and the days, with errands from Reminders

*Status: accepted — 2026-11-21 (PR #28). Summary: Each stay gets a **plan** view with two parts. **The days** hold what's
fixed: booked listings, places put on a day, and errands with a due date. **This stay** is a list of what we mean
to do sometime during the stay: places pinned to it, and errands. Seasonal places that are on during the stay are
offered there, and one tap pins them. Errands stay in a shared Apple **Reminders** list, which Bright Lights reads
and can tick off but never copies. It's a menu with a few fixed points, not an itinerary.*

*Amended 2026-12-16 (Amendment 1, below, proposed): the next stays show as a ribbon where Jon screens and captures,
and each listing being screened says whether it falls in a stay.*

*Amended 2026-12-19 (Amendment 2, below, proposed): between stays, While we're here shows the next stay, with the
calendar on every day it shows.*

*Amended 2026-12-19 (Amendment 3, below, proposed): three heights, one job each. While we're here becomes the stay
plan for the current or next stay, with a map colored by day; Stays is the season; Coming up is the to-do.*

*Amended 2026-12-30 (Amendment 5, below, proposed): Stays is now **All Visits** and Coming up is **Possible Bookings**, which no longer
lists the stays. Anything on the calendar during a stay counts as booked.*

*Amended 2027-01-01 (Amendment 7, below, proposed): what we kept shows by name on All Visits, and on Possible Bookings when no visit covers it;
All Visits shows the weeks at home; with a day picked, the map's pins say the time.*

## Context

Jon wants a calendar view of an upcoming stay that can hold things to do as well as shows, and he doesn't want to
rebuild Reminders. Talking it through on 2026-11-21 sorted the things to do into three kinds:

- **Places,** lasting or seasonal (ADR-0007). "See the Christmas windows" is a place with a yearly season.
- **The intention to go somewhere during a particular stay,** like "this time we finally go to Peter Luger." That's
  a fact about the stay, not about the place.
- **Errands,** like "buy a sauté pot." Nobody wants them on a map, nothing closes, and Reminders already handles
  them: shared lists, Siri, and a reminder when you arrive somewhere.

Settled things this has to respect:

- **The app doesn't plan stays like an itinerary** (BRAINSTORM, PRODUCT). It gives a short menu with deadlines.
- **The iPad lays a stay out as a calendar** (BRAINSTORM, settled).
- **Galavant's guide lens** (Galavant ADR-0053 D8) shows each trip day's lunch and dinner slots and fills them from
  the guide. That's the closest precedent. Galavant's full itinerary, with stops, alternatives and timing, is more
  than Bright Lights wants.

Jon settled on 2026-11-21: seasonal things are places, errands live in a shared Reminders list, and the stay view
is a list beside the days.

## Decision

1. **Every stay has a plan view.** It covers the stay's days, from arrival through the departure date (tentative
   or booked). An open departure counts as seven days, as `StayRules` already does. It's for the current stay and
   any upcoming one. A past stay's plan stays readable.
2. **The days hold what's fixed:**
   - **Booked listings,** at their times. They come from reactions and aren't copied into the plan.
   - **Places put on a day,** optionally at a meal: "Thursday, dinner: Lilia."
   - **Errands with a due date** that falls inside the stay.

   Nothing here is a timeline. A day is a short list, booked things first, by time.
3. **"This stay" holds what has no day:**
   - **Places pinned to the stay** with no day.
   - **Errands with no due date,** shown on the current stay, or on the next stay when you're not in town. Never
     on more than one stay.
   - **On only now:** to-try places whose season overlaps the stay and aren't pinned yet, with when each ends. These
     are offers, not plan rows. One tap pins one. Nothing is pinned without a tap.

   Dragging a pinned place onto a day, or back off it, is allowed and never required.
4. **`StayPlanItem` is a new synced table.** One row means "this place, this stay":
   - It's a child of `Stay` through its one real foreign key, so it shares with the household
     (jon-platform persistence-and-sync, the single-foreign-key rule). The place is a **loose `placeID` column**,
     not a foreign key.
   - It has an optional **day** and an optional **meal** (ADR-0007 D4's vocabulary). Each is useful alone: "Thursday"
     and "a lunch sometime" are both real plans. It also has an attribution-only author.
   - **Deleting a place deletes its plan items** in the same transaction, and a plan read skips any item whose
     place is missing. Deleting a stay deletes its items by the cascade.
   - **A day outside the stay counts as no day.** If the stay's dates change so the day falls outside, the item shows
     under This stay, and its stored day is left alone.
   - **One row per place per stay.** Pinning a place that's already pinned changes its day or meal. Since unique
     indexes are off limits for synced tables (house rule), the ID is derived from the stay and the place, so two
     devices land on the same row.
5. **Going there logs a visit.** "Went" on a plan item writes an ADR-0007 `PlaceVisit` with the item's day (or
   today) and meal, and moves a to-try place to tried, through ADR-0007 D3's sheet. The plan item stays, so the
   stay's plan reads as what happened.
6. **When a stay ends, what you didn't get to is offered to the next stay.** "Didn't get to: X, Y. Move them to the
   next stay?" Moving creates rows on the next stay and leaves the old ones. Nothing moves without a tap.
7. **Errands live in one shared Reminders list.**
   - Bright Lights reads one Reminders list through EventKit, with full Reminders access. The list is chosen once
     on each device, and the choice is stored on that device, since EventKit list identifiers aren't shared across
     devices.
   - **Nothing from Reminders is stored in Bright Lights' database or synced.** Each device reads its own Reminders,
     which iCloud keeps in step. Wendy sees the errands when the list is shared with her in Reminders.
   - Incomplete reminders are shown (D2, D3). Completed ones aren't. Ticking one in Bright Lights completes it in
     Reminders.
   - A **quick add** in This stay creates a reminder in that list, with a title and an optional due date. Anything
     more (notes, locations, alerts) is done in Reminders, and a reminder opens there.
   - With no list chosen, or access declined, the plan shows no errands and one line offering to set it up. Nothing
     else depends on it.
   - The checking Mac never reads Reminders.

## Considered and rejected

- **Errands as Bright Lights rows.** That rebuilds Reminders, without Siri, location alerts or sharing that already
  works. Jon ruled it out.
- **The whole plan in Reminders,** places included. That loses the map, seasons and the closing warnings, and a
  reminder can't point at a place row.
- **Pinning as a column on `Place`** ("next stay"). A place can be pinned to more than one stay, and a pin needs a
  day and a meal. It also loses the history of what each stay held.
- **Galavant's itinerary model** (stops, alternatives rings, timing). That's for planning trips, and Bright Lights
  deliberately doesn't plan stays that way.
- **Seasonal places pinned automatically.** The app offers and people decide, as everywhere else in the house.
- **Reminders written to Apple Calendar,** or the stay's plan exported there. Reading the shared calendar for home
  commitments is separate later work (BRAINSTORM, Galavant ADR-0034) and doesn't wait on this.

## Consequences

- One more synced table. It goes in the CloudKit Development schema now, and Production waits for TestFlight (M2),
  like the rest. It depends on ADR-0007's `Place`, so the places slices come first.
- A new permission prompt (full Reminders access), the first time someone sets up errands. The usage string goes in
  `project.yml`.
- The plan view is where the iPad's "stay laid out as a calendar" lives, so it's where What's on's While we're here
  should link to on the iPad. The slice plan decides how the two screens meet.
- Wendy's errands work through Reminders sharing, outside Bright Lights' share, so a list shared with only one of
  them shows errands on only that person's devices. Setting it up is a step in inviting Wendy (M2).

## Amendment 1 — the next stays where Jon screens (proposed 2026-12-16)

### Context

Jon, 2026-12-16: "I feel like I need some sort of ribbon at the top reminding me of upcoming stays … certainly when
I'm looking at Capture, Events to Review." Coming up groups listings by stay, but Events to Review, the Capture list
and the screen of a source's new listings never mention stays. Deciding keep or clear on a show means remembering
whether we'll be in town that week. The open question "Interested in a listing we'll be away for" is the same gap
seen from the other side.

### Decision

1. **A stays ribbon** sits at the top of Events to Review, the Capture list, and the screen of a source's new
   listings. It names the stay we're in, if any, and up to three more that start within 120 days: "Here now · Jan
   8–15", "Next · Feb 5–12 · Mar 12–19?". A tentative departure ends in "?", and an open one reads "Mar 12 →". With
   none, it reads "No stay planned" with **Add a stay**. Tapping it opens Stays.
2. **Each listing being screened says where it falls**, from its New York date: inside a stay, "Jan 8–15 stay"
   in the accent color; before the end of the last stay entered but inside none, "Away"; after the last stay
   entered, nothing, since we can't know yet.
3. **One pure function decides both**, in the library, from the stays and the date. The stay's days are the ones
   What's on already uses: arrival through departure, an open departure counting as seven days. No schema, no
   model, nothing stored.

### Consequences

- What's on keeps its own groups. The date logic it holds privately moves to the shared function, so the ribbon
  and Coming up can't disagree about a stay's last day.
- "Away" makes the open question's case visible while screening, without a new reaction. That question stays open.

## Amendment 2 — While we're here shows the next stay (proposed 2026-12-19)

### Context

Jon, 2026-12-19, looking at While we're here, Coming up and Stays on the iPad: "Trying to understand if these are
redundant in any way or could be combined or need some reconciliation." They are. A stay's days are drawn four
times, each with different contents:

| | Calendar events | Booked | Picked or interested | Places on a day, errands |
| --- | --- | --- | --- | --- |
| While we're here (the current stay) | today only | ✓ | ✓ | — |
| Coming up (stays in the next 60 days) | — | ✓ | ✓ | — |
| Stays' day boxes (ADR-0019 Amendment 1) | ✓ | ✓ | — | ✓ |
| The stay plan (D2) | ✓ | ✓ | — | ✓ |

So on the same day, Stays showed the hotel and dinners while Coming up didn't, Stays showed empty boxes on days
where Coming up had listings, and Coming up left out a stay that Stays showed because it fell after its 60 days.
Between stays, which is about three weeks a month, While we're here showed only "No current stay" and the next
stay's date.

The direction, which Jon agreed to on 2026-12-19: one view of a stay, used everywhere. Each day holds what's fixed
(calendar, bookings, places on a day) with picked listings beneath it as options. While we're here is that view
for the current or next stay. Stays is the index of stays. Coming up becomes deadlines and Show everything. Jon
chose to start with While we're here between stays: "Let's start with showing the next stay."

### Decision

1. **Between stays, While we're here shows the next stay.** It's the same day-by-day layout as the current stay
   (running listings, then each day, then "If you stay through…" for a tentative or open departure). Its days run
   from arrival, not from today. A header row names the stay and how far off it is: "Jan 3–8?" over
   "Starts in 15 days" ("Starts tomorrow" the day before). The header and the toolbar's Plan button open that stay's
   plan. With no current or upcoming stay, the screen reads "No stay planned" with **Add stay**.
2. **The calendar shows on every day While we're here shows**, not only today, for the current stay and the next
   one. A day appears when it has a listing or a calendar event the app doesn't already show as a listing
   (ADR-0019 D4's match). This supersedes M11's "today's calendar rows" on While we're here.
3. **The app still opens on Coming up between stays.** The deadlines are what matters most then.

### Consequences

- Until Coming up drops its stay groups, the next stay's listings show in both While we're here and Coming up.
- Places on a day and errands aren't on While we're here yet. They come with the one stay view, which, like Stays'
  boxes counting options and Coming up becoming deadlines only, gets its own plan when this one has landed.

## Amendment 3 — the trip, the season and the to-do (proposed 2026-12-19)

### Context

Jon, 2026-12-19, on the iPad after Amendment 2 landed, looking at While we're here between stays beside Stays: "It
kind of feels like … if While we're here felt more like a Galavant travel … show the map, have days, color coded
itineraries … our next stay as a European vacation tool … which is fundamentally different from … what is the
shape of all our upcoming stays in the next six months, to understand what our overall 1–2 quarter strategy is."

Amendment 2's direction was one view of a stay, drawn alike on every screen. Jon's point is that the screens answer
different questions at different heights, so each should answer one:

| Height | The question | Screen |
| --- | --- | --- |
| **The trip** | What are we doing on this stay, day by day, and where? | While we're here, which becomes the stay plan |
| **The season** | What do the next months look like, and which weeks are worth coming? | Stays |
| **The to-do** | What do we have to book or buy now? | Coming up |

His screenshots that day showed both halves. While we're here read as a calendar dump: whole street addresses, no
map, no sense of where a day happens, and empty days left out. Stays already has the season's frame (stays, the
trips between them, When to come next), but its day boxes try to be small itineraries and truncate ("7p Dinner at
L…"). Jon chose, the same day, one screen per stay (the plan and While we're here merge) and the map as the iPad's
main surface.

D2's "nothing here is a timeline" and the Considered-and-rejected line on Galavant's itinerary model still hold.
The trip is a stay laid out by day and place, not a schedule: no stops in order, no route, no timing, no
alternatives, and no schema change.

### Decision

1. **Three heights, one job each:** the trip (While we're here and the stay plan, D2–D4 below), the season (Stays,
   D6) and the to-do (Coming up, D5). This replaces Amendment 2's "one view of a stay, used everywhere".
2. **The trip is the stay plan, and While we're here is the trip for now.** One screen shows a stay: the stay plan
   (D1–D3 above), for any stay. While we're here shows it for the current stay, or the next one between stays
   (Amendment 2 D1), with Amendment 2's header row ("Jan 3–8?" over "Starts in 15 days"), which no longer links
   anywhere since the plan is the screen. Stays' cards open the same screen. The toolbar's Plan button goes. The
   title is "While we're here" from the sidebar and the stay's own title ("Jan 3–8?") when opened from Stays.
   *(Jon, 2026-12-22: from the sidebar it's now "Current visit" during a stay and "Next visit" otherwise.)*
3. **A trip day holds what's fixed, then the options.** Every day of the stay shows, arrival through departure, as
   the plan's days do today, with "Nothing planned" on an empty one. A tentative or open departure adds "If you
   stay through Fri, Jan 9" after the last day, as While we're here does today. Each day lists:
   - **What's fixed**, as D2 and ADR-0019 order it now: the calendar's events (all-day first), bookings, places at
     a meal, then errands due that day and places on the day with no meal.
   - **The options:** listings we kept or marked interested that start that day, under a quiet "Options" line. A
     listing a calendar event already matches (ADR-0019 D4) isn't repeated there, since the event's row carries
     its Mark booked offer.

   Running listings open during the stay come first, as today, and a run reads "Through Jan 18", never a time.
   There's no Show filter on the trip: it shows what we picked, and everything else is Coming up's Show
   everything. The passed count stays on Coming up. This Stay, On only now, Didn't get to and the recap are
   unchanged.
4. **The trip has a map, colored by day.** On the iPad the map is the main surface, with the trip's day list as a
   solid column beside it (Galavant's trip canvas: map as canvas, day as lens). On the iPhone the list comes first,
   and a toolbar button switches to the map. Chips above the map pick All or one day. All shows every day's pins
   in that day's color; a day frames its own pins. A place on a day, and a calendar event with a location or a
   matched place, get a pin in its day's color. A place pinned to the stay with no day gets a neutral pin.
   Selecting a pin selects its row, and the other way round. Pins have no numbers and no lines join them, since
   order isn't planned. Listings have no location (venues aren't places, ADR-0007), so they stay in the list. The
   apartment has no stored location either: both are open questions.
5. **Coming up is the to-do.** It keeps its deadlines (on sale soon, closing soon, booking openings), Show
   everything and the passed count, and drops its stay groups, so a stay's listings show only on its trip. The app
   still opens on Coming up between stays (Amendment 2 D3).
6. **Stays is the season.** Each stay's card keeps its day boxes (ADR-0019 Amendment 1), but a box shows anchors,
   not an itinerary: at most two lines of what's fixed (all-day events first, then bookings, then places on the
   day, each line just a title and a short time) and "+N more", then "N options" for that day's kept or
   interested listings. The card's header adds one line for the whole stay: "2 booked · 9 options · 3 places".
   When to come next and the trips between stays are unchanged.
7. **Deterministic, no model, no schema change.** Every height reads the same projections, so a day's anchors and
   options agree wherever they show.

### Considered and rejected

- **One view of a stay drawn everywhere** (Amendment 2's direction). It made Stays a stack of small trips and
  Coming up a second copy of them. The season wants less per day, not the same.
- **Numbered pins and route lines,** as Galavant draws a day. They promise an order we don't plan.
- **Keeping While we're here and the plan as two screens.** They'd stay two drawings of the same days, which is
  the problem Amendment 2 started from.
- **A Show filter on the trip.** The trip is what we picked. Browsing everything belongs to Coming up.

### Consequences

- Amendment 2 D1's header link and Plan button go, and `WhatsOnScreen`'s While we're here mode is replaced by the
  plan. `WhatsOnProjection.whileHere` still decides which stay While we're here shows.
- The stay plan gains listings it never had (options, running, the extra day), so its projection grows. The
  While we're here group rules (what starts in the stay, runs open during it) move with them.
- The map comes from Galavant's pattern, not its code (`DayPalette`, `DayChipBar`, `SequencePin` and the iPad
  column in `TripPlanningView` are the references). The shape is in jon-platform's seam ledger.
- The stays-at-a-glance device gate is passed on the iPad (Jon's screenshot, 2026-12-19). The season slice owes
  the iPhone half.

## Amendment 4 — pins say their day and their name (proposed 2026-12-21)

### Context

Jon, 2026-12-21, after using M14's map: "color coded dots need names next to them … the colors are not enough. And
the day capsules across the top need to have their color dot so I can know which day is which." He also asked
whether a pin could carry its day and its place in the day, "M1" for Monday's first stop, "TH1" for Thursday's.

The pins hide their titles (`.annotationTitles(.hidden)`), and the chips are gray capsules with no color, so the
map's only key is remembering which color is which day. Ten colors include near neighbors (red and pink, blue,
indigo and cyan, orange and brown), and a week's stay uses seven.

### Decision

1. **A pin shows its place's name.** MapKit draws the title beside the pin and drops it where titles would collide,
   so a zoomed-out map stays readable and zooming in brings the names back.
2. **A pin carries its weekday.** Inside the day's color: M, Tu, W, Th, F, Sa or Su, from the day's date in New York.
   Two letters at most, so it fits a small circle and is readable without the color. A stay of eight days or more
   repeats a weekday, in a different color, and the chips tell them apart. A place pinned to the stay with no day
   keeps its neutral pin, with no letters.
3. **The day chips carry the day's color.** Each day chip starts with a dot in its day's color, so the chips are the
   map's key. All has none.
4. **Pins still have no numbers.** D4's reason holds: a day's list isn't a planned order. Places with no meal come
   after the timed rows and errands, so a "3" would read as the third stop when it's only the third row. The name
   now does what a number would have: it ties a pin to its row.

### Considered and rejected

- **"M1", "TH1":** weekday and position. It fits (a capsule about 30 points wide for "Th12"), but it's wider than
  the letters alone, and its number promises the order D4 rejected. If a busy day's pins prove hard to match to their
  rows once names show, revisit it as a number on both the pin and its row.
- **Color alone, with a legend.** A legend is a second place to look, and color is the problem.

## Amendment 5 — all visits, possible bookings, and what's booked (proposed 2026-12-30)

### Context

Jon, 2026-12-30, on Coming up: Feb 23–Mar 1 "has several booked events from our shared calendar, but this list makes me
think there's only one option." Later that day: "if something is from iCal, it should be considered to be booked", and "I keep getting Stays and
Coming Up somewhat conflated. I think a reordering of the Sidebar and maybe a renaming could help."

Amendment 3 gave each screen one job, but the names don't say the jobs. "Coming up" could be the next stays, and "Stays" sat five rows below it.
Amendment 3 D5 also meant Coming up to drop its stays, and M14 left a line for each, so the two screens still overlapped.

### Decision

1. **The names say what's inside** (Jon's). **Stays** becomes **All Visits** and **Coming up** becomes **Possible Bookings**. The sidebar starts Next Visit, All
   Visits, Possible Bookings: this trip, every trip, then what we could book. The jobs are Amendment 3's.
2. **Possible Bookings doesn't list the stays.** All Visits is the row above it. What's left is what to act on: what's going on sale, opening
   for booking, closing, or worth trying for a table.
3. **An event on a calendar we read, during a stay, is booked** (Jon's). It counts in All Visits' "3 booked · 9 options · 2 places" beside listings marked
   Booked and tables we got. An event that matches one of those is one thing with it.
4. **Two kinds of event aren't bookings:** an all-day event of three days or more, which names the trip itself, and Bright Lights' own reminders to book.
5. **Booked on the calendar isn't written to the listing without a tap.** ADR-0019 rejected that because a wrong match would be invisible, and it still
   would be. The offer now says **Link to** the show, since the event is already booked and only the link is in question.
6. **"Stay" is still the word for the thing,** in the code and on buttons like Add to stay. A **visit** to a place is already what Log visit records.

### Considered and rejected

- **"3 planned", with the first two titles, on Coming up's stay lines.** This amendment's first draft. It fixed the count and kept the overlap.
- **Counting only events that look like reservations.** `reservationVenue` misses a concert or a museum ticket, and an undercount is
  what Jon reported.

## Amendment 6 — nights, and one color of pin (proposed 2026-12-31)

### Context

[ADR-0026](0026-the-look.md) draws a booked night lit. That needs a rule for "booked night", and it can't share a map with ten
day colors: orange and yellow are two of them. Looking at the screens for it also showed that:

- "7 booked" on a stay with four dinners counts daytime errands from the calendar. By Amendment 5 D3 that's right, but it doesn't
  answer the question the season asks: which nights are still open?
- **Log visit** is on every reservation days before anyone could have gone.

### Decision

1. **A night is lit when something booked starts that day at 5 PM or later,** New York time. What's booked is Amendment 5 D3 and D4's:
   an event on a calendar we read, a listing marked Booked or Went, or a table we got. With no stated time, a booked listing
   counts, and so does a table for Dinner or Late night. An all-day event doesn't, and neither does a cancelled show.
2. **The line counts nights:** "4 of 5 nights booked · 1 option · 2 places", replacing "7 booked". Nights run from arrival to the night
   before departure, as Try for a table counts them (`TableTry.stayNights`). An open departure has no total: "2 nights booked". None
   booked says nothing. An evening booked on the last day lights it but isn't counted. What's booked by day still shows on its
   day, so nothing Amendment 5 surfaced is lost.
3. **All Visits shows everything scheduled** (Jon, 2026-12-31: "I want to really get an overview of the whole stay"). A day lists all of
   it, in the trip's order: all-day events, then by time, with places that have no time last. Then "N options", still a count, since
   options aren't scheduled. Boxes in a row are the same height, that of the fullest one, with a minimum for a row with nothing yet.
   This replaces Amendment 3 D6's two lines and "+N more".
4. **The stay's day tiles replace the map's chips.** They sit in the trip's card, above the list. Tapping one scrolls the list and
   frames that day's pins, and the other tiles and pins dim. Tapping it again, or **All days**, shows everything. A ring marks
   today, and only today.
5. **Every pin is night blue, with its weekday written out:** "Mon". This replaces Amendment 3 D4's color per day and Amendment 4 D2
   and D3. Amendment 4 already found that color alone didn't say the day; the word does, and it's the same word as the tile. In a
   stay of eight days or more a weekday repeats, so the pin adds the date: "Mon 2". A place with no day keeps its neutral dot.
6. **The list is left of the map,** as on Places. Amendment 3 D4 put it "beside" the map.
7. **Log visit's button shows from the day itself on.** Before that it's in the row's menu. This narrows ADR-0019's reservation row.
8. **When to come next leads All Visits only when a week stands out.** When none does, it's one quiet line after the stays.
9. **Possible Bookings is three groups by what to do:** Open now, Opening, Closing. Each row leads with the date that matters.

### Considered and rejected

- **Keeping the day colors on the map only.** It's the rule Galavant follows, and it works there. Here the amber tiles sit beside the
  map, and an orange Tuesday pin would read as booked.
- **Lighting a day for anything booked.** An 8 AM delivery would light it, and the open nights would disappear again.
- **Two lines a day, then "+N more",** led by what lights the night. This amendment's first draft. It kept the boxes short by hiding
  the plan, and the plan is what the overview is for.
- **"4 dinners".** Shows and dinners both fill a night, which is what the count is for.

## Amendment 7 — what we kept, and the weeks at home (proposed 2027-01-01)

### Context

Jon, 2027-01-01, after using M15:

- "If I keep an event but it does not occur during a planned visit, it just kind of disappears." It does: once a stay is entered, only Show
  everything still lists it, and only for 60 days ahead.
- "If I went to the trouble to keep an event as an option, I'd like to see it there without having to click," on All Visits, knowing it makes
  the days taller.
- All Visits doesn't show "how many weeks are at home … The goal is to feel good that we are not travelling all the time."
- Pins that all say the day in blue will confuse "if more things are booked, like dinner before a show".

On 2026-12-10 he wanted events we'll be away for to "go away". A group at the end of Possible Bookings, out of the way of what needs doing, answers both.

### Decision

1. **Possible Bookings ends with Not during a visit:** every listing we kept, marked interested or booked that's still to come and that no
   stay covers, by date, however far ahead. One near a stay says so ("2 days after Feb 23–Mar 1"), since a longer stay would catch it. This adds a
   fourth group to Amendment 6 D9's three.
2. **A day on All Visits names its options,** under the word Options, after what's scheduled. This replaces Amendment 6 D3's "N options" on the day. The
   stay's line keeps its count. What's on all week, and what's on if we stay a day longer, get a line under the days.
3. **The weeks between visits are on All Visits, one small row each,** with a dot for each day, filled at home and hollow away. A week says Home or names its
   trip. Above them: "33 of 38 days at home". This replaces the line for each trip.
4. **Home means no trip on the shared calendar.** When that calendar can't be read there are no weeks, because we'd be guessing.
5. **With a day picked, its pins say when:** "6:15 PM", "8 PM", or the meal. With All days they keep the weekday (Amendment 6 D5), since there the question is
   which day. Pins stay night blue.
6. **A booked show is pinned at its venue,** from the source registry (ADR-0024), when its calendar event has no location. Dinner was on the map and the show after
   it wasn't. Options still aren't pinned.

### Considered and rejected

- **Bringing back a color per day.** Dinner and the show after it are on the same day, so they'd be the same color.
- **The weekday and the time on every pin.** "Tue 7:30 PM" is more than twice as wide as "Tue", and a week's pins would cover each other.
- **Numbered pins.** Amendment 4 D4 still holds. A time says the order without promising one we didn't plan.
- **"5 weeks at home" above the weeks.** Visits start and end midweek, so a count of weeks needs a rule for the partial ones. Days don't.
- **A "Would go, but away" reaction.** Nothing needs it yet: these show in one place, and Pass still takes one off.
