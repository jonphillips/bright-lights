# M15 — Booked nights are lit

Summary: Bright Lights gets a look of its own, from its icon. A night with something booked is lit in amber, and amber means nothing else. Next Visit opens with a night-sky card whose day tiles pick the day, with the list left of the map and times in a column. All Visits shows each stay as one row of nights, with everything scheduled on each. Possible Bookings leads with dates, in three groups. Places trades 17 filter controls for a kind, what's on, and one Filter button, and its map goes to what you filtered. Nothing synced changes.

*Architect, 2026-12-31. Decisions: [ADR-0026](../../decisions/0026-the-look.md) (the look, with every color value) and
[ADR-0008 Amendment 6](../../decisions/0008-the-stay-plan.md#amendment-6--nights-and-one-color-of-pin-proposed-2026-12-31) (nights, pins,
groups). No model, no schema change. The repo is public, so every fixture uses invented listings, venues, places and events.*

## Slice ledger

**Dispatch 1**
- [x] **S1** — The foundation: colors, warnings, sidebar
- [x] **S2** — The trip

**Dispatch 2**
- [x] **S3** — All Visits
- [x] **S4** — Possible Bookings

**Dispatch 3**
- [x] **S5** — Places

Each dispatch is one PR, one commit per slice or more, in this order.

## The mockups

Real SwiftUI, drawn on the iPad and iPhone simulators with invented data. They're the spec for look: spacing, weight, what's quiet. Open the slice's mockup
before you write its view. Where one disagrees with this doc, this doc wins.

| Screen | Mockup |
| --- | --- |
| The trip, iPad | [light](../../mockups/M15/next.jpg), [dark with Wednesday picked](../../mockups/M15/next-dark.jpg) |
| The trip, iPhone | [light](../../mockups/M15/next-iphone.jpg) |
| All Visits | [light](../../mockups/M15/all.jpg), [dark](../../mockups/M15/all-dark.jpg) |
| Possible Bookings | [light](../../mockups/M15/bookings.jpg) |
| Places | [light](../../mockups/M15/places.jpg) |

Every slice keeps today's actions, context menus, swipes and accessibility identifiers unless it says otherwise. Text uses the system text styles, never a fixed
size. At accessibility text sizes, a row that puts things side by side stacks them.

## S1 — The foundation

1. **`BrightLights/Assets.xcassets`** with ADR-0026's five colors, light and dark. `project.yml` sets `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME: AccentColor` for the app
   and the share extension, and both include the catalog. The app icon stays where it is.
2. **`BrightLights/Theme.swift`:** an `enum Theme` naming `lit`, `onLit`, `bulb`, `night` and the trip card's fixed colors, and `StatusNote`, a small view for ADR-0026 D4:
   `exclamationmark.circle`, then the text. `.quiet` is secondary, `.asks` is primary.
3. **No more orange.** `StatusNote(.quiet)` for the badges in `ListingRow` and `StayPlanView`, Capture's status line, and a flagged source. `StatusNote(.asks)` for
   `ListImportReviewView`, `ChatPlacesReviewView`, `RefreshReviewView`'s flags, the mini's header in `RoundsList`, and Settings' store notice. A flag keeps `flag.fill`. **Not for us** and
   **Not this time** swipes are `.gray`.
4. **Capture says it once.** Under "Due · last captured last week", the facts line drops its own "Captured last wk.": `SourceFacts.line` leaves out the last read when the status is `.due`,
   `.behind` or `.empty`, whose line already says it.
5. **The sidebar has groups:** Next Visit, All Visits, Possible Bookings; then **The city**: Places, Lists; then **Keeping up**: Events to Review, Capture; then Settings, alone, with no header. All Visits' symbol
   becomes `calendar` and Possible Bookings' `ticket`, since a house is the apartment on the maps. Model it as `AppScreen.sidebarSections`, replacing `sidebarOrder`. The iPhone's tabs and More
   keep their order and take the new symbols.

**Tests.** Package: `SourceFacts.line` for a due source has no "Captured", and for an up-to-date one still does. App: `sidebarSections` holds every `AppScreen` once.

## S2 — The trip

`StayPlanView`, for Next Visit, Current Visit, and a stay opened from All Visits.

### The rule

In `BrightLightsPlaces`, on `StayGlance`:

- `Day.isLit`, by Amendment 6 D1. `days(…)` takes the stay's `TableOutcome`s, which it needs for a table we got.
- `NightCount`, with `booked: Int` and `total: Int?`, from the days and the stay. `total` is nil for an open departure. Nights come from `TableTry.stayNights`.
- `NightCount.text`: "4 of 5 nights booked", "1 of 1 night booked", "2 nights booked", and nil for none.

The trip's card and All Visits both read these, so they can't disagree.

### The card

1. **`StayCard`**, drawn as ADR-0026's Values say, with a 26 pt continuous corner. The title is `StayWindows.title`, which keeps its "?" on a tentative stay. The line under it is where we are, then the nights:
   - before: "In 3 days · 4 of 5 nights booked", "Tomorrow · …";
   - during: "Day 2 of 6 · …";
   - after: the nights alone.
2. **One tile per day,** equal widths, weekday over date. Past eight days, or when a tile would be under 40 pt, the row scrolls sideways. A tile's accessibility label is the full date, then "booked" when it's lit; picked is
   `.isSelected`. Identifier: `stay-card-day-<seconds>`, as `stay-glance-day-` does.
3. **Picking a day** does what the chips did: scroll to the day, frame its pins. The other tiles go to 40% and the other pins to 35%. **All days** appears at the card's top trailing corner. Today's tile has a white ring.
4. **On the iPad the card stays put** above the list, so another day is always one tap away. On the iPhone it's the list's first row and scrolls with it; in the map view it sits above the map, tiles only.
5. It replaces the day chips, the "Starts in 3 days" row, and the visible title on regular width. `navigationTitle` is still set, for the back button and VoiceOver. `while-here-next-stay` moves to the card.

### The list

6. **The list is on the left,** 430 pt, and the map fills the rest, up under the toolbar.
7. **A day's header** is "Monday 12" in `.title3` semibold, primary, or "Today · Monday 12". No month, except on the first day and the 1st, and no year. All-day events go at its trailing end in secondary, joined with commas, one line, truncated. They
   aren't rows any more; tapping one opens it as its row did, and several open a menu. A day with nothing at all has a secondary header, "Nothing planned" at its end, and no rows. Calendar problems keep their place, under the first day.
8. **A row is `TripRow`:** a trailing-aligned time column that fits "12:30 PM" and scales with the text size, then the title and one line of detail, then the glyphs. Times drop ":00", "7 PM". With no time, the column is empty. It draws calendar events, bookings, places, reservations and options:
   - **Booked** (it lights the day, or it's a booked listing, a reservation or a table we got): title in `.headline`, time in primary, and `ticket.fill` in `Theme.bulb`, labelled "Booked" for VoiceOver. Anything else is regular, with its time in secondary.
   - **From a calendar:** the detail starts with the `calendar` symbol in that calendar's color, which is how the two calendars are told apart (ADR-0019 Amendment 3).
   - **The detail** is the meal, or the venue, then the minutes home. For an event it's the location's first line, never the whole address.
   - **A sold-out title** loses its "SOLD OUT - " and the detail starts "Sold out", in this row only. The listing isn't changed.
   - **Info** stays on rows with a pin, on the iPad.
9. **Options** follow under the day's fixed rows, with no caption: they have no ticket, and that's the difference.
10. **Log visit** by Amendment 6 D7. From the day on it's the bordered button it is now. Before, it's in the row's context menu. "Went · …" is unchanged.
11. **Running** becomes **On all week** and moves below the days, before This stay. The other sections keep their order and take the new header style.

### The map

12. Pins are capsules in `Theme.night`: `.caption` bold white weekday, white 1.5 pt border. The selected pin is larger, as now. `StayTripMap.dayCode` returns "Mon", or "Mon 2" when the stay has eight days or more. `DayPalette` is deleted.

**Tests.** Package:

- `isLit`: a 7 PM calendar event; one at 5 PM and one at 4:59; a booked listing with a time and one without; a Went listing; a kept one, no; a table we got for Dinner with no time, and one for Lunch, no; an all-day event, no; a cancelled booking, no; an evening in
  New York read with the device in Los Angeles.
- `NightCount`: four lit of five; the last day lit and not counted; an open departure; none; a one-night stay.
- `dayCode` for a six-day stay and an eight-day one.
- The sold-out title: "SOLD OUT - X", "Sold Out: X", and a title that merely contains the words.

UI, `StaysUITests`:

- `testWhileHereShowsAndOpensNextStay` reads "In 10 days" from the card. The two `testTripMapDayChip…` tests tap tiles and pick up "All days"; a third picks a day after the list has scrolled, which the chips' own bar used to guarantee.
- `scrollTripList` and `scrollTripListBack` aim at the right-hand side: move them left.
- The two reservation tests seed a stay ten days out and look for Log visit: open it from the context menu, and add one with a stay that started yesterday that finds the button.
- `testCancelledBookingIsNamedOnTheTripAndTheStayCard` also checks that its tile isn't "booked".

**Done when** (S1 and S2, one PR): those pass; `scripts/verify` is green; `git grep -nE '\.orange|DayPalette' -- '*.swift'` prints nothing; and closeout has run.

### Dispatch 1 device pass

(feel) TestFlight, iPad, then iPhone, between stays. Next Visit → a night-sky card with the stay's days, the booked evenings lit → tap a lit day → the list goes to it, its pins stay bright and the rest dim → scroll the list → the card stays → All days → everything's back. Times line up in a
column and booked rows have a ticket. iPhone → the same card scrolls with the list → the map button → the tiles pick a day there too. Turn on Dark Mode → look again. Tell the architect whether a lit night is ever wrong, naming what was on it, whether you miss the day colors on the pins, and whether the
amber is too much or too little.

It covers M14's gate, whose chips and colors go away.

## S3 — All Visits

`StaysView` and `StayGlanceCard`.

1. **Each stay is its own section,** and a trip between stays is a quiet line on the page's background: suitcase, dates in medium, title. The "Upcoming and current" header goes.
2. **The card's top line:** the title in `.title2` bold, and at its trailing end, secondary: "Tentative" or "Open departure" (Booked says nothing), then "In 3 days" or "Day 2 of 6" on the current or next stay only, then `NightCount.text`, options and places. When it doesn't
   fit beside the title it goes under it. `stay-summary-…` stays on it.
3. **One row of days.** Every day gets an equal column when each would be at least 96 pt wide. Otherwise it's today's wrapping grid. A pure function in `BrightLightsPlaces` gives the column count for a width and a number of days. **Cells in a row are the same height: the fullest one's,** and at least 92 pt, scaled with the text size, so a row with nothing scheduled still reads as days. When the grid wraps, each row has its own height. Today a taller box pushes its own heading up out of line.
4. **A day's cell:** the date in `.title3` semibold with a small weekday after it, inside the cell; the month only on the first day and the 1st. Lit is `Theme.lit` with `Theme.onLit`; unlit is `.fill.quaternary`. Corner 12. Today keeps its ring, in the accent.
5. **Everything scheduled is in the cell,** by Amendment 6 D3: every one of `StayGlance.Day.items`, in the order it already has, with no limit and no "+N more". `anchors` and its priorities go.
   - An all-day event is one caption line.
   - Anything else is its time in caption, when it has one, over its name in `.subheadline`, on up to two lines. What lights the night is semibold. A cancelled show still says so.
   - "N options" is last.

   VoiceOver reads all of it, as `accessibilityDay` does now.
6. **When to come next** by Amendment 6 D8. When a week stands out it's first, as now. When none does, it's one line after the last stay, same words, and "N weeks ruled out by the calendar" follows it.
7. **Stays suggested by the calendar** stay first. Past stays stay last.

**Tests.** Package: column counts for six and eight days at iPad landscape, iPad portrait beside the sidebar, and iPhone widths; a day with an all-day event, a morning one, a lunch, a dinner and a place with no time keeps all five, in that order. `StayGlanceTests` drops its `anchors` cases. UI: `testStaysShowsSummaryAndDayOptions` and
`testCalendarEventCountsAsBookedWithoutAReaction` for the new line (the second seeds an evening event, and a daytime one that must show on its day and not count); a day with four things names all four, and has the same `minY` and height as a day of that stay with none; `testStaysSaysWhenNoWeekStandsOut` finds the line below the stays.

## S4 — Possible Bookings

`WhatsOnScreen` in `AppContainer.swift`. Move it to its own file first, in a commit that changes nothing else.

1. **Three sections,** each hidden when empty:
   - **Open now:** pins whose booking has opened, and tables that can be tried now, which is today's "Trying for a table" section.
   - **Opening:** what's waiting to open and what goes on sale, by date.
   - **Closing:** runs that close and seasonal places that end, by date.
2. **`BookingRow`:** a 52 pt date tile, the name, one line of detail, one control. The tile has the month over the day it opens, goes on sale or closes, in New York; in Open now it says "Now" on the accent. Below accessibility sizes it scales with the text.
3. **The detail lines,** built in `BrightLightsPlaces` and tested there, not in the view:
   - Open now: "For Tue, Nov 3", or the nights left for a table, as `TableTry.comingUpLabel` says them.
   - Opening: "Monday 8:00 AM · for Mon, Nov 2", with the place's own time when the zones differ, as `openingDescription` does now. A sale: "On sale Wednesday · Pretend Ballroom".
   - Closing: "Pretend Cinema · your last visit before it closes", "… · 3 visits before it closes", "… · before your next visit".

   The calendar's "Book it" event uses its own text and doesn't change. "For the 23rd onward" becomes "for Nov 2 onward", since the row may be a month away from it.
4. **The control:** **Book**, prominent, in Open now when the place has a booking link, which it opens. The row itself always opens the place; today a row with a link opens the link and turns blue. In Opening, `calendar.badge.plus` adds the event and `calendar.badge.checkmark` says it's there, labelled "Add to Calendar" and "On your calendar". A table that can be tried now keeps **Got it** and
   **Not this time** under its detail. Swipes and menus don't change.
5. **Show everything and "9 passed"** move to a `…` toolbar menu: a toggle, and "Passed (9)" when there are any. The Show filter still appears beside it when everything is showing.

**Tests.** Package: each detail line above, a place in another time zone, and zero, one and three visits before closing. UI: `testPossibleBookingsListsDeadlinesWithoutStays` finds "Opening" over the on-sale show; `testAWaitingTryInDeadlinesOffersTheCalendarNotTheAnswers` as it is; `testArtistPlaysShowOnTheReviewRowAndTheDetail` turns on Show everything from the
menu; a new one: a place whose booking is open shows Book, and tapping its name opens the place.

**Done when** (S3 and S4, one PR): those pass, `scripts/verify` is green, and closeout has run.

### Dispatch 2 device pass

(feel) TestFlight, iPad, then iPhone. All Visits → each stay is one row of days, all the same height, with everything scheduled on each and booked evenings lit → the line says how many nights are booked → tap a stay → its trip opens. Possible Bookings → Open now, Opening, Closing, each row led by its date → tap a name → the place opens; tap Book → its booking page
opens → … → Show everything. iPhone → the days wrap and nothing is cut off. Tell the architect whether you can see the open nights at a glance, whether a night count is wrong and what was on that night, whether anything scheduled is missing, and whether a busy stay gets too tall.

## S5 — Places

`PlacesView`. The map search, the dossier, the pins and the list's own rows don't change, except that a row with no picture shows its kind's symbol in the accent on the accent at 10%.

1. **The map goes to what you filtered.** With a label or neighborhood picked, the list narrows and the map doesn't move. `frameMap()` runs when the filter changes, but the label's assignments arrive afterwards, through `PlaceLabelAssignmentObserver`, so it frames an empty list and does nothing. The same happens
   at launch with a saved label. Do this first, with a UI test that fails on `main`: pick a neighborhood whose only place is off the map, and its pin is hittable. The fix frames once the assignments for the picked labels have arrived, and doesn't move the map when assignments change for any other reason, such as labelling a place.
2. **One row of chips, above the list,** in place of the two filter rows:
   - **The kind,** always there, a menu: "Food" with a chevron.
   - **Near me,** always there on the iPhone, where it's for being out. On the iPad only when it's on.
   - **Each filter that's on,** with an `xmark`; tapping it turns that one off.

   `PlaceFilter.activeFilters` in `BrightLightsPlaces` gives them in a fixed order (near, open, meal, list, neighborhood, labels, not for us, out of season, trying for a table), titled by `ChipTitle`. The row scrolls sideways.
3. **To try, Tried, Everything** is a full-width segmented picker under the chips.
4. **Filter,** a toolbar button (`line.3.horizontal.decrease`, filled when anything's on), opens one form: Near, Open on, Meal when the kind is Food, List, Neighborhood, Labels, and the three toggles, with **Clear** and **Done**. A popover on the iPad, a sheet with a medium detent on the iPhone. The list behind it follows each change. Labels
   pushes today's label sheet content. It's a `PlaceDestination` case, replacing `.labelFilter`. Clear keeps the kind and the standing, as now.
5. **The list and its chips are one column,** and the map runs the full height beside it, up under the toolbar. The title is inline.
6. **From Chat's banner** shows only when a set is waiting. Recent ones stay in the `…` menu.

**Tests.** Package: `activeFilters` for none, each one, and all, in order; turning each off changes only it. UI: `testPlaceFiltersClearNarrowingChoicesAndKeepKindAndStanding`, `testNeighborhoodMenuFiltersPlacesWithoutCountingAsLabels`, `testListFilterSortsAlphabetically` and the two apartment tests go through the Filter form and keep what they prove; one more
removes a single filter by its chip.

**Done when:** those pass, `scripts/verify` is green, and closeout has run.

### Dispatch 3 device pass

(feel) TestFlight, iPad, then iPhone. Places → Filter → pick a neighborhood you can't see on the map → the map goes there → its chip shows above the list → tap the chip → it's off. Quit and reopen with a neighborhood on → the map opens there. iPhone → Near me is still one tap. Tell the architect which filter you now reach for and find too far away.

## Out of scope

- **Lists,** redesigned on 2026-12-30, and **Capture** beyond S1. They pick up the accent and nothing else.
- **A dark-only app, custom type, motion beyond the system's.** ADR-0026.
- **Venue pins for options.** Still open in ADR-0008 Amendment 3 D4.
- **Titles in capitals** as sources write them. Changing case guesses at names; only "SOLD OUT" is a fact we already hold.
