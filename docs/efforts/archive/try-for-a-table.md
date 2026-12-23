# Effort — Try for a table

**Status:** Ready · **Summary:** Mark a restaurant **Try for a table** and every upcoming stay shows when its booking opens, with one calendar event for the first night, until you tap **Got it** or **Not this time**. Two slices: the switch and its storage, then the openings and actions. Adds `places.triesForTableSince` and the `tableOutcomes` table, so S1 owes a Production schema deploy.

**Implements:** [ADR-0025](../../decisions/0025-try-for-a-table.md), on top of ADR-0018 D10 and D11. Read both.

- [x] **S1** — The switch, its storage, the filter and the refresh queue
- [x] **S2** — Openings for every stay, Got it, Not this time

Each slice is one dispatch and one PR, in this order. S1's PR sets `NEXT_UP.md` to S2.

## S1 — The switch

**Model:** `Place.swift`, `StayPlan.swift` (`StayPlanItem.id`), `PlaceMergeOperations.swift`, `DatabaseMigrations.swift`,
`Database.swift` (the synced table list), `PlaceRefreshQueue.due`, `PlaceFilter`, the Booking section in
`PlaceFactsViews.swift`, the Filters menu in `PlacesView.swift`.

1. **Migration "Add try for a table v24"** (the next free version):
   - `ALTER TABLE "places" ADD COLUMN "triesForTableSince" TEXT`
   - `CREATE TABLE "tableOutcomes"`, shaped as `stayPlanItems` is: `id` primary key, `stayID` referencing `stays` with
     cascade, `placeID` with no reference (one parent per shared record), `outcome`, `authorID`, `createdAt`,
     `updatedAt`, STRICT, and an index on `stayID`.
   - Register the table with the sync engine beside `StayPlanItem`, and add every new field to
     `cloudkit-expected-fields.txt`.
2. **`TableOutcome`** in `BrightLightsSchema`: `outcome` is an enum, `.booked` or `.skipped`, with stable raw values. Its ID
   is derived from the stay and place as `StayPlanItem.id` is, with a different suffix in the hashed text, so two devices
   settle one row.
3. **`TableOperations`,** each one transaction:
   - `setTrying(_:placeID:now:)`. Turning on a switch that's already on keeps its date.
   - `gotIt(placeID:stayID:day:meal:)` pins through `StayPlanOperations.pin` and writes `.booked`.
   - `skip(placeID:stayID:)` writes `.skipped` and removes the place's pin from that stay, if any. Undoing it doesn't
     bring the pin back.
   - `clearOutcome(placeID:stayID:)` deletes the row and leaves any pin.

   `StayPlanOperations.remove`, and `repin` for the stay it leaves, also delete a `.booked` row: no pin, no booking.
4. **Merging and deleting places.** A merge moves the copy's outcomes to the kept place, and the kept place's own row
   wins for the same stay. The switch is on if either was, with the earlier date. Deleting a place deletes its
   outcomes, as it does its plan items.
5. **Place detail:** a **Try for a table** toggle at the top of Booking, for food and drink that isn't Not for us,
   closed for good or walk-in only. On, with no rule, it adds "No booking rule yet. The next refresh looks for one." The
   place row's context menu gets the same toggle.
6. **Filter:** `PlaceFilter.onlyTryingForTable`, a **Trying for a table** toggle in the Filters menu, stored on the device
   as its neighbors are, counted in the Filters chip, and cleared with them.
7. **Refresh queue:** a place with the switch on, no rule and not walk-in only is in the first tier when `refreshedAt` is
   nil or earlier than `triesForTableSince`. Places pinned to an upcoming stay still come first. It needs no stay. After
   that refresh it waits its turn like any other place.

**Tests.** Package: the migration; each operation, including the same stay settled twice; merge and delete; the filter;
queue order for a pinned place, a trying place and an ordinary due one, before and after a refresh that found no rule.
`PlacesAndListsUITests`: turn the switch on in a place's detail, then filter to it.

**Done when:** those pass and closeout has run. **Schema deploy:** the architect imports the new fields to Development at
review, and Jon deploys to Production before the next TestFlight build.

**S1 device pass**

- **try-for-a-table S1:** (risk) After the schema deploy, TestFlight on the iPad and Wendy's phone. A restaurant → Booking → turn on Try for a table → it's on in Wendy's app too. Places → Filters → Trying for a table → only the places you turned on.

## S2 — Openings for every stay

**Model:** `BookingOpening.swift` and its tests, `BookingCalendarPlan`, `ComingUpView`'s deadlines and
`bookingReconciliationKey` in `AppContainer.swift`, `StayPlanView.swift` (`onOnlyNow` is the nearest section),
`Place.hours` (`OpeningHoursKit`'s `WeeklyHours`), `PlaceSeason`.

1. **`TableTry`**, pure, in `BrightLightsPlaces`: for one place and one stay, its nights in order, each with the moment
   booking opens.
   - **Which pairs:** places with the switch on that pass ADR-0025 D1, crossed with stays that haven't ended.
   - **Which nights:** arrival to the night before departure (the arrival day alone when they're the same day), minus
     nights its hours say it's closed or it's out of season. Unknown hours count as open.
   - **The moment:** the arithmetic `BookingOpening.all` already does, for dinner, or for the place's only meal if it doesn't
     serve dinner. Share that code; don't copy it. Days are read in New York, as today.
   - `anyTime` has no moments and reads "Book any time".
   - No rule → no try. The place's detail already says why.
2. **One source of openings per stay and place.** An outcome of either kind → nothing. Else a pin with a day → today's
   `BookingOpening`. Else the switch → `TableTry`. Else a pin with no day → today's "onward" opening. The key stays
   `place:stay`, so turning the switch on for a pinned place moves its event rather than adding a second.
3. **Coming up.**
   - A try with a night still to open is a Deadlines row, sorted by that moment: "Lilia · Sun Mar 15 opens Fri Feb 13,
     9:00 AM", with a second line for nights already open ("Open now: Sat Mar 14"). Nights that open together are one
     range.
   - A try with every night open, or that books any time, goes in a **Trying for a table** section under Deadlines, so
     old openings don't crowd out dates. It stays through the stay's last night.
   - Tapping opens the booking link, else the place, as today.
   - **Got it** and **Not this time** are in the row's context menu and its trailing swipe. They're also on today's
     booking rows for pinned places.
4. **Got it** opens a short sheet: the night (the stay's nights, starting on the first one open) and the meal when the
   place serves more than one. A place pinned to a day starts on that day. Save calls `gotIt`.
5. **The stay's plan** gets a **Trying for a table** section for that stay's unsettled tries, with the same two actions. A
   booked place shows "Booked" on its day. A skipped one shows in the section, dimmed, with **Try after all**. A booked
   place's context menu has **Not booked**. Both call `clearOutcome`.
6. **Calendar:** `BookingCalendarPlan.desired` also takes tries, and makes one event for the first night's opening, if it's
   still ahead. Title "Book Lilia (for Sat Mar 14)"; the notes add "Other nights open after this. See Coming up." when
   they do. Add outcomes, the switch, the hours and each stay's departure to `bookingReconciliationKey`: today a
   changed departure doesn't reconcile. Settling a stay removes an event whose opening is still ahead; past ones stay as
   history (ADR-0018 D11).

**Out of scope:** an event for each night; watching for cancellations; chat tools that read or set the switch; counting
tries that failed.

**Tests.** Package: nights for a booked, tentative, open-ended and one-night stay; a closed weekday and unknown hours;
30 days ahead gives one moment a night, and a monthly rule gives one for all; the order in item 2, case by case; the
event for a first night ahead and one that has passed; Got it and Not this time each remove a future event; a stay added
or moved changes the tries with nothing written. `StaysUITests`: Got it from the stay's plan shows Booked on that day.

**Done when:** those pass and closeout has run.

**S2 device pass**

- **try-for-a-table S2:** (risk) TestFlight on your iPhone, with Booking reminders on. Give a restaurant a hand rule whose first night opens in the next few days and turn on Try for a table → Coming up shows the next night's opening, and the calendar has one Book event for it. Add a stay further out → a second row and event appear with nothing pinned. Not this time on that stay → its row and event go. Got it on the first → pick a night → the stay's plan shows Booked that day, and its event is gone. Tell the architect whether the Coming up rows read clearly and whether the list feels too long.
