# M11 — The calendar and stays

*Architect, 2026-12-11. Arc: from stays that know only what was entered in the app, to stays that show what's on
the calendar (tickets, tables, flights, the dentist), offer to mark what it confirms, and offer stays the flights
imply. One chosen calendar, read live, nothing stored, every change a tap. Decision:
[ADR-0019](../../decisions/0019-the-calendar-and-stays.md), on jon-platform
[ADR-0014](https://github.com/jonphillips/jon-platform/blob/main/docs/adr/0014-calendar-kit.md) (`CalendarKit`).
The repo is public, so every fixture uses invented events, places and venues.*

## Slice ledger

- [x] **S1** — `CalendarKit`, and Book-it on it
- [x] **S2** — The calendar on a stay's days
- [x] **S3** — Stays from the calendar

Each slice is one dispatch, in this order. After S3, the queue moves to the [stay recap](../../efforts/archive/stay-recap.md)
effort.

**Merges:** no slice changes the schema. The architect merges S1's jon-platform PR on approve, after rerunning its
listed verification in a worktree, and merges S1's companion PR, S2 and S3 on approve.

## S1 — `CalendarKit`, and Book-it on it

### Goal

jon-platform ADR-0014: build `packages/CalendarKit` from Galavant's calendar reading and Bright Lights' Book-it
writer, then move Book-it onto it with no change in what it does. A dispatch run from this app: the package PR in
jon-platform first, then the companion PR here (jon-platform `agent-collaboration.md` § Dispatches whose code lands
in jon-platform).

### Decisions pinned in this plan

1. **The package** is laid out as ADR-0014 D1 and D2 say: products `CalendarKit` (Foundation only) and
   `CalendarKitEventKit` (EventKit, swift-dependencies), platforms matching `BookingWindowKit`'s. Move the Galavant
   files named in D2 from `~/code/galavant` at its current `main`, changing only names D2 renames, `public` where
   needed, and the trip wording in comments. Galavant isn't changed in this slice.
2. **Encoded shapes:** a test decodes `CalendarEventTime`, `CalendarEventRecurrence` and `CalendarObservedEvent`
   fields from JSON copied out of Galavant's `CalendarReconciliationHistory` and ledger tests, and encodes them
   back unchanged.
3. **`CalendarRead`** (ADR-0014 D3): `CalendarReader.read(span:calendarID:in:)` returns `.events` or
   `.unavailable(.noAccess | .noCalendarChosen | .calendarMissing | .failed(String))`. A `nil` calendar ID is
   `.noCalendarChosen`; an ID not among the device's calendars is `.calendarMissing`; a thrown EventKit error is
   `.failed`. It never returns `.events([])` for any of those. It reads `span.queryInterval(in:paddingDays: 2)` and
   keeps only events `span.overlaps` with `true`.
4. **`AppEventPlan` and `AppEventReconciler`** (ADR-0014 D4): `BookingCalendarReconciliationPlan`'s logic with
   `openingID` renamed `key` and `BookingCalendarEvent` replaced by `AppEvent` (`key`, `title`, `start`, `end`,
   `url`, `notes`, `alarmOffsets: [TimeInterval]`). Alarm offsets join the compared fields. `CalendarWriter` has
   `event(identifier:)`, `save(_:calendarID:identifier:) -> String` and `remove(identifier:)`, with EventKit's
   alarms set from `alarmOffsets`.
5. **Book-it moves onto it.** `BookingCalendarPlan.desired` returns `[AppEvent]`, with alarms −30 minutes and 0,
   as now. `BookingCalendarReconciliationPlan`, `BookingCalendarReconciler` and the event half of
   `BookingCalendarClient` are deleted. The device-local identifier map and its key stay as they are, so no
   existing Book-it event is duplicated or lost on upgrade. Access and the calendar list stay in the app's client
   until S2.
6. **The marker line.** Book-it notes end with a blank line and `Added by Bright Lights` (ADR-0019 D4), exposed as
   `BookingCalendarPlan.marker`. Existing events gain it as an ordinary update on the next reconcile.
7. **Records:** a "Moved" row in jon-platform `EXTRACTION-NOTES.md` for both halves, and the "Galavant adoption of
   CalendarKit" row in `SEAM-LEDGER.md` changed to say the package has landed.

### Tests

- In the package: the Galavant tests that cover the moved types, moved with them; `CalendarDaySpan` overlap for
  each kind of time and with no zone given (`nil`); every `CalendarRead` case against a test reader; the
  encoding fixture; and Bright Lights' reconciler tests, moved and renamed, plus a changed alarm being an update.
- In the app: `BookingCalendarPlan.desired` producing `AppEvent`s with the marker and the alarms; an upgrade where
  the stored map names events made before S1, which are updated in place and not recreated.

### Done when

- The package PR lists its verification (`swift test --package-path packages/CalendarKit` through `quiet-run`) and
  merges; the companion PR's tests pass, the builds are green through `quiet-run`, and SwiftLint is clean.

### S1 device pass

On TestFlight on the iPhone, with Booking reminders already on: open the app. Existing Book-it events are still
there once each, now with "Added by Bright Lights" at the end of their notes. Pin a new place with a rule: its event
appears with both alerts.

## S2 — The calendar on a stay's days

### Goal

ADR-0019 D1 to D5: choose a calendar to read, show its events on a stay's days, mark what the app already has, and
offer what's missing.

### Decisions pinned in this plan

1. **The setting:** device-local `@Shared(.appStorage("brightLightsReadCalendar"))`, an identifier, empty when
   off. Settings → **Calendar** → **Read from**: off, or one of the device's event calendars. Turning it on asks for
   full access if it isn't granted. The Booking reminders row moves into the same section. Access and the calendar
   list now come from `CalendarKitEventKit`'s reader, and the app's `BookingCalendarClient` goes. Not on the Mac
   build's checking path: the Mac never reads the calendar.
2. **`StayCalendarProjection`**, pure, in `BrightLightsPlaces`: from a stay, a `CalendarRead`, the stay's plan
   projection, its kept and booked listings, places with coordinates, and the device's dismissals, it gives per
   New York day the calendar rows (title, time or all-day, location, event identity), the matches to existing app
   rows, and the offers. Events whose notes end with `BookingCalendarPlan.marker` are dropped first. An absolute
   time is projected in `America/New_York` (ADR-0019 D3).
3. **The span:** `CalendarDaySpan` from the stay's arrival for its day count, an open departure counting as
   seven days, as `StayRules` does.
4. **Matching** (ADR-0019 D5). Both sides' text is normalized the same way: lowercase, diacritics removed,
   punctuation and a leading "the" dropped, whitespace collapsed.
   - **Listing:** kept, interested or booked, `startsAt` within 60 minutes of the event's start on the same New
     York day, and the event's title or location contains the normalized venue (the source's name or the
     listing's room), or the listing's title or first performer. Booked: a mark. Otherwise: offer **Mark
     booked**, which sets the reaction as the listing's menu does.
   - **Place:** the event's title or location contains the place's normalized name (at least four characters),
     or the event has coordinates within 100 m of the place. On that stay day already: a mark. Otherwise: offer
     **Put *place* on *day, meal***, the meal from the event's New York start (before 11:00 breakfast, before
     15:00 lunch, before 22:00 dinner, else late night; all-day gives no meal), which pins it to that day as the
     plan's pin does.
   - Two or more candidates of either kind: no match, no offer.
5. **Dismissals:** device-local `@Shared(.appStorage("brightLightsCalendarDismissals"))`, a set of
   `externalIdentifier ?? id` plus the start's `identityDescription`. Kept for 120 days, then pruned.
6. **The plan view:** each day's list shows calendar rows among the app's rows, by time, with a `calendar` symbol
   and the calendar's color; all-day rows as a line at the top of the day. A matched app row gets the symbol
   too. An offer is a button on the calendar row, with **Not this** in its context menu. Tapping a calendar row
   opens the event (`EKEventViewController` on iOS; on macOS, Calendar at its date). A `.unavailable` read shows
   one line: "Choose a calendar in Settings to see it here", "Allow calendar access in Settings", or "Can't read
   the calendar right now".
7. **When it reads:** when the plan view appears, when the app comes forward while it's showing, and after the
   setting changes. No background reading.
8. **While we're here** shows today's calendar rows with tonight's listings, through the same projection.

### Tests

- `CalendarRead` handling: each `.unavailable` case gives its line and no rows.
- Projection: a timed event, a floating one, an all-day run across days, an event at 23:30 in another zone landing
  on its New York day, a Book-it event dropped, a recurring occurrence.
- Matching: a listing by venue, by performer, outside the hour, already booked; a place by name, by coordinates,
  already on the day; two candidates; a short name that mustn't match; dismissed and then moved.
- The meal mapping at each boundary.

### Done when

- Tests pass, the builds are green through `quiet-run`, and SwiftLint is clean.

### S2 device pass

On TestFlight on the iPad and iPhone, with the shared calendar chosen on both:
1. Put an invented-for-the-test show on the calendar at a kept listing's time and venue: its row offers Mark
   booked; tap it, and the listing is booked on both devices.
2. Book a real table through Resy for a place in Places during the next stay. Say which calendar it landed on. If
   it's the chosen one, it offers Put … on … dinner.
3. A dentist appointment on a stay day shows as a plain row; an all-day event shows at the top of its day.
4. Book-it events don't show on the plan.
5. Choose no calendar: the plan says so in one line, and nothing else changes.
6. Tell the architect what felt noisy or missing.

## S3 — Stays from the calendar

### Goal

ADR-0019 D6: the Stays screen offers the stays and departures the calendar implies.

### Decisions pinned in this plan

1. **`StayCalendarSuggestions`**, pure, in `BrightLightsPlaces`: from a `CalendarRead` over the next 183 days, the
   stays, and the dismissals, the offers:
   - **Arrival:** a flight event (D2) that lands in New York on a day no stay covers: **Start a stay on *date***,
     departure open.
   - **Departure:** a flight that leaves New York during a stay whose departure is open or tentative, or within
     seven days after an open stay's arrival: **Set departure to *date***, as booked.
   - **Span:** an all-day event of two or more days whose title names New York, NYC, Manhattan, Brooklyn or
     Williamsburg, overlapping no stay: **Add a stay *arrival–departure***, departure tentative.
2. **The flight recognizer**, pure, with a fixture table: an event is a flight when its title or notes contain
   "flight" or ✈, or match an airline code and number (two characters then one to four digits, like `B6 123`).
   Where it lands and leaves is read from airport codes in the title, location or notes, as "X to Y", "X → Y" or
   "X-Y"; New York is JFK, LGA or EWR. The landing date is the event's end, in New York. An event with no
   readable codes isn't a flight. Fixtures cover the shapes Apple Mail's found events, airline emails and typed
   entries take, all invented.
3. **The Stays screen** shows offers above the list, each with a button and **Not this**. Taking one goes through
   `StayRules.validate`, as the editor does; if it fails, the offer opens the stay editor filled in. Dismissals
   share S2's store.
4. **When it reads:** when the Stays screen appears and when the app comes forward while it's showing.

### Tests

- The recognizer across its fixture table, including near misses (a "flight of wines" dinner, a code-share with
  two numbers, a red-eye that lands the next day).
- Suggestions: arrival with no stay, arrival already covered, departure for an open stay and a tentative one, a
  booked departure left alone, a span overlapping a stay, a dismissed offer.

### Done when

- Tests pass, the builds are green through `quiet-run`, and SwiftLint is clean.

### S3 device pass

On TestFlight on the iPhone, with the shared calendar chosen: Jon's next real flight to New York shows as Start a
stay; take it and check the dates. Add its return flight (or a test event): the stay offers Set departure. Tell the
architect which real flight events weren't recognized, with their titles and locations.
