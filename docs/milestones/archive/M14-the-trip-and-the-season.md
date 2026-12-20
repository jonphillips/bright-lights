# M14 — The trip and the season

*Architect, 2026-12-19. Arc: a stay's days are drawn four ways on four screens. After M14 each screen answers one
question. While we're here is the trip: the stay plan for the current or next stay, with a map colored by day.
Stays is the season. Coming up is the to-do. Decision: [ADR-0008 Amendment 3](../../decisions/0008-the-stay-plan.md#amendment-3--the-trip-the-season-and-the-to-do-proposed-2026-12-19),
on Amendment 2 (#197). No model, no schema change. The repo is public, so every fixture uses invented listings,
venues, places and events.*

## Slice ledger

- [x] **S1** — The trip is the plan
- [x] **S2** — The trip's map
- [x] **S3** — Coming up is the to-do
- [x] **S4** — Stays is the season

Each slice is one dispatch, in this order.

**Merges:** no slice changes the schema. The architect merges each on approve.

## S1 — The trip is the plan

### Goal

One screen per stay. While we're here shows the stay plan for the current or next stay. Each day lists what's
fixed, then the options we picked. Stays' cards open the same screen. `WhatsOnScreen`'s While we're here mode goes.

**Model:** `StayPlanProjection` and `StayPlanDay` (`BrightLightsSchema/StayPlan.swift`), `WhatsOnProjection`'s
`whileHereGroup` and `WhileHere` (`BrightLightsSchema/WhatsOnProjection.swift`), `StayPlanView`
(`BrightLights/StayPlanView.swift`), and `WhatsOnScreen`, `ListingRow` and the While we're here route
(`BrightLights/AppContainer.swift`).

### Decisions pinned in this plan

1. **One rule for a stay's listings.** `whileHereGroup` becomes `public static func stayListings(_ stay: Stay,
   listings:sources:reactions:now:calendar:) -> WhatsOnStayGroup` on `WhatsOnProjection`. Performances start at
   the later of `now − 2h` and the stay's arrival, and runs count when they close on or after the later of today
   and the arrival. So a current stay keeps today's rule and a future stay starts at arrival (Amendment 2). An
   ended stay (its last shown day, extra day included, before today) gets an empty group, runs included. The end, the extra day and the ordering don't change. `WhatsOnProjection.whileHere` calls it
   and keeps its `.here`, `.next`, `.noStay` cases and its titles.
2. **The plan carries the options.** `StayPlanProjection` builds that group for its stay and adds:
   - `StayPlanDay.options: [WhatsOnItem]`: that day's items whose latest reaction is `.kept` or `.interested`, in
     the group's order. Booked listings stay in `bookings`, as today.
   - `running: [WhatsOnItem]`: the group's running items whose reaction `isPicked`.
   - `extraDay: WhatsOnDay?`: the group's extra day, its items filtered as options are.

   The init's signature doesn't change. It already takes the listings, sources and reactions.
3. **A trip day**, in `StayPlanView`. Every day shows, as now, with what's fixed in today's order (the calendar
   timeline, errands, places with no meal) and "Nothing planned" when that's empty and there are no options.
   Then, when the day has options, a quiet "Options" caption row and the option rows. An option a calendar event on
   that day matches (`matchedListingID`) is left out: the event's row stays and carries Mark booked. Option rows
   are While we're here's rows today: `ListingRow` with its reaction menu and detail link, moved out of
   `AppContainer.swift` so both screens use it.
4. **Running and the extra day.** A "Running" section comes before the first day when `running` isn't empty. "If
   you stay through Fri, Jan 9" follows the last day when `extraDay` has items. This Stay, On only now, Didn't get to
   and the recap don't change.
5. **A run reads its close, not a time.** `ListingRow`'s line shows "Through Jan 18" (New York date) for a listing
   with `closesAt`, instead of `startsAt`'s time, everywhere it's drawn. Its badge ("No longer listed") is
   unchanged.
6. **While we're here is the plan.** The sidebar's While we're here switches on `WhatsOnProjection.whileHere`:
   - `.here(group)`: `StayPlanView` for `group.stay`, scrolled to today's section when it opens.
   - `.next(group, daysUntil)`: `StayPlanView` for `group.stay`, with Amendment 2's header row first ("Jan 3–8?" over
     "Starts in 15 days", "Starts tomorrow" at 1). It's a plain row now, not a link. Identifier
     `while-here-next-stay`.
   - `.noStay`: today's "No stay planned" view with **Add stay**.

   The title is "While we're here" there, and the stay's title (`stayTitle`, "Jan 3–8?") when `StayPlanView` is
   opened from Stays or anywhere else. "Plan ·" goes from the title.
7. **What goes.** `WhatsOnScreen`'s `.whileHere` mode and everything only it used: `whileHereContent`,
   `whileHereList`, `whileHereCalendarProjection`, `readWhileHereCalendar`, the toolbar's Plan button, and the
   unbounded listings fetch #197 added for it. Coming up's mode is unchanged in this slice. `defaultScreen` doesn't
   change.

### Tests

- `StayPlanProjectionTests` (new cases, invented data):
  - A next stay 10 days out: a kept and an interested listing on day 2 are its `options`. A booked one is in
    `bookings`, not options. A cleared, a passed and an unreacted one are in neither. A listing the day before
    arrival is absent.
  - A current stay at 20:00 on its third day: a kept show that started at 18:30 is an option and one at 17:30
    isn't. Day 1's kept show (already past) isn't.
  - An ended stay has no options and no running.
  - A kept run that closes during the stay is in `running`. One that closes before arrival isn't, and neither is an
    unreacted run.
  - A tentative stay's extra day holds a kept show the day after its last day.
- `WhatsOnProjectionTests` stay green: `whileHere` reads through `stayListings`.
- `NavigationAndReviewUITests`: update `testWhileHereShowsAndOpensNextStay`. While we're here →
  `while-here-next-stay` reads "Starts in 10 days" → the arrival day's section shows → the screen has no Plan button.
  Then Stays → tap that stay's card → the navigation bar reads the stay's title. Update any test that waits for
  "Plan ·".

### Done when

`scripts/check-drift.sh` passes, the updated UI test passes on the iPad simulator, and closeout (ADR-0005 D16)
appends the device gate below.

### S1 device pass (feel)

(feel) TestFlight, iPad, between stays, with the shared calendar chosen. While we're here → the header names the
next stay and its countdown, and no Plan button shows → every day from arrival shows, an empty one reads "Nothing
planned" → each day lists its calendar events, bookings and places, then "Options" with the listings you kept →
a running show reads "Through …" → Stays → tap that stay's card → the same screen, titled with the stay's dates.
On iPhone → While we're here → the same days. Tell the architect whether the options read right under what's
fixed, and what you looked for and didn't find.

## S2 — The trip's map

### Goal

The trip gets a map colored by day. On the iPad it's the main surface with the day list beside it. On the iPhone
it's a toggle. It's Galavant's trip canvas pattern, not its code, and it's not an itinerary: no numbers, no lines.

**Model:** `StayPlanView` (after S1), `StayPlanProjection`, `StayCalendarProjection.Row`
(`matchedPlaceID`, `event.latitude`, `event.longitude`), `PlaceMapFraming` (`BrightLightsPlaces`). Galavant
references, to read and not import: `Galavant/Trips/DayPalette.swift`, `DayChipBar.swift`, `SequencePin.swift`,
and the iPad column in `TripPlanningView.swift`, with the rules in Galavant's `docs/trip-canvas.md` § Map as canvas,
day as lens.

### Decisions pinned in this plan

1. **`StayTripMap`**, pure, in `BrightLightsPlaces`: `static func pins(plan: StayPlanProjection, calendar:
   StayCalendarProjection, places: [Place]) -> [Pin]`, where `Pin` has an `id`, a `title`, a coordinate, a
   `dayIndex: Int?` (0 for arrival, by position in `plan.days`) and a `target` (`.place(Place.ID)` or
   `.event(StayCalendarProjection.Row.ID)`).
   - A place on a day: its day's index. A place pinned to the stay with no day: `nil`, a neutral pin.
   - A calendar event with a latitude and longitude: its day's index. One with neither but a `matchedPlaceID`:
     that place's coordinate.
   - A place that both sits on a day and is matched by that day's event is one pin, the place's.
   - Errands, bookings and options get no pin: they carry no location (ADR-0008 Amendment 3 D4).
   - Pins come in day order, then by the row order the day list uses.
2. **Day colors.** `DayPalette` in the app, with Galavant's colors and its `color(forDay:)` shape, so the two
   apps agree. A neutral pin uses `.secondary`. A pin is a filled circle in its color, with no number.
3. **Chips.** A row of chips above the map: All, then one per day ("Sun 3"). All frames every pin. A day frames
   its own pins and dims the others. A day with no pins shows a dimmed chip that still selects that day.
   Framing uses `PlaceMapFraming`. With no pins at all, the map shows the Places map's default region.
4. **Selection runs both ways.** Choosing a chip scrolls the list to that day's section. Tapping a pin selects
   its row and scrolls to it. Tapping a row that has a pin selects the pin and frames it. Selection is one optional
   value on the view (a `Pin.Target`), not flags.
5. **iPad (regular width):** the map fills the screen with the day list as a solid column on the trailing side,
   420 points wide, never floating over the map. **iPhone (compact):** the list, with a toolbar button
   (`map` / `list.bullet`) switching to a full-screen map with the chips. Tapping a pin there shows its title and
   day in a bar at the bottom. Tapping the bar opens what its row opens (the place's detail, or the event's).
6. The header row (S1) and the title stay above the list, not the map.

### Tests

- `StayTripMapTests` (invented places and events): a place on day 2 is `dayIndex` 1; a no-day pinned place is
  `nil`; an event with coordinates on day 1 is index 0; an event with only a matched place uses the place's
  coordinate; a day-2 place matched by a day-2 event is one pin; an event with no location and no match has no
  pin; the order is by day.
- UI test in `NavigationAndReviewUITests`, adding to the navigation seed a place with coordinates on the next
  stay's second day: iPad → While we're here → the map and the chip "All" show → tap the second day's chip → that
  day's section header is visible in the list.

### Done when

`scripts/check-drift.sh` passes, the new UI test passes on the iPad simulator, and closeout appends the device
gate below.

### S2 device pass (feel)

(feel) TestFlight, iPad then iPhone, with the shared calendar chosen and a few places pinned to days of the next
stay. While we're here → the map fills the screen with the days beside it, and pins are colored by day → tap a
day's chip → the map frames that day's pins and the list scrolls to it → tap a pin → its row is selected → tap a
place row → its pin is framed. On iPhone → the map button → the map with chips → tap a pin → the bar names it →
tap the bar → its detail opens. Tell the architect whether the map earns the space, and what you'd want pinned that
isn't.

## S3 — Coming up is the to-do

### Goal

Coming up keeps what needs doing and drops its stay groups, so a stay's listings show only on its trip.

**Model:** `WhatsOnProjection.comingUp` and `comingUpGroups` (`BrightLightsSchema/WhatsOnProjection.swift`), and
`WhatsOnScreen`'s `comingUpContent` (`BrightLights/AppContainer.swift`).

### Decisions pinned in this plan

1. **`WhatsOnProjection.comingUp` and `comingUpGroups` go.** `deadlines`, `showEverythingByWeek`, `passedItems`
   and `whileHere` stay.
2. **Coming up shows, in order:**
   - **Deadlines**, as today.
   - **One row per stay** that is current or starts within 60 days, linking to its trip (`StayPlanView`): the
     stay's title over "N options" (that stay's `StayPlanProjection` option count, days and extra day together),
     or "Here now · N options" for the current stay. Identifier `coming-up-stay-<stay id>`.
   - **Show everything**, the toggle and its weeks, with the Show filter, as today.
   - The passed count, as today.
3. **Empty states:** with no deadlines and no stays in the 60 days, "Nothing to do in the next 60 days" with the
   `checklist` image. The old "Nothing in the next 60 days" goes.
4. The Show filter menu shows only while Show everything is on. `defaultScreen` doesn't change.

### Tests

- `WhatsOnProjectionTests`: remove or rewrite the cases that read `comingUp`. Keep deadlines and Show everything
  covered.
- UI test: Coming up shows `coming-up-stay-<id>` for the seeded next stay → tap it → the stay's trip opens, titled
  with its dates.

### Done when

`scripts/check-drift.sh` passes, the UI test passes on the iPad simulator, and closeout appends the device gate
below.

### S3 device pass (feel)

(feel) TestFlight, iPad. Coming up → Deadlines first, then a row for each stay in the next 60 days with its option
count → tap one → its trip opens → back → Show everything → the weeks and the filter. Tell the architect whether
anything you used Coming up's stay groups for is now missing.

## S4 — Stays is the season

### Goal

Stays' day boxes show anchors and an option count, not small itineraries, and each card sums up its stay. It's the
screen for the next months' shape.

**Model:** `StayGlance` (`BrightLightsPlaces/StayGlance.swift`), `StayGlanceCard` (`BrightLights/StayGlanceCard.swift`),
`StaysView` (`BrightLights/StaysView.swift`), `StayPlanProjection` (after S1).

### Decisions pinned in this plan

1. **`StayGlance.Day` gains `optionCount: Int`**: that day's `StayPlanDay.options.count`. `items` keeps its order and
   matching.
2. **A box** shows at most two item lines: the title alone, or a short time and the title ("7p Lilia"), truncated
   at the end. Then "+N more" when items are left, then "N options" in the accent color when `optionCount > 0`. An
   empty box stays empty. Today's box stays marked.
3. **`StayGlance.summary(plan:) -> Summary`**, pure: `booked` (all days' bookings), `options` (all days' options and
   the extra day's), `places` (places on a day plus This stay's). The card's header shows it after the dates and
   "Tentative", leaving out zeros: "2 booked · 9 options · 3 places". With all three zero, nothing.
4. Tapping a card opens the stay's trip (S1). When to come next, the trips between stays, past stays and the
   calendar read don't change.

### Tests

- `StayGlanceTests`: a day's `optionCount` matches the plan's options. `summary` counts across days, the extra day
  and This stay. All zero gives an empty summary.
- UI test: Stays → the seeded next stay's card header reads its summary → a box with a kept listing reads
  "1 option".

### Done when

`scripts/check-drift.sh` passes, the UI test passes on the iPad simulator, and closeout appends the device gate
below.

### S4 device pass (feel)

(feel) TestFlight, iPad then iPhone. Stays → each upcoming stay's card header sums up its bookings, options and
places → its boxes show at most two lines and an options count → the trips between stays still show → tap a card
→ its trip opens. On iPhone → the boxes wrap and the summary fits. Tell the architect whether you can read the
next months' shape at a glance, and what you'd want there that isn't.
