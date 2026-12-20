# Effort — The apartment

**Status:** Ready · **Summary:** Settings → Household → The apartment picks the apartment from Apple Maps and stores
its address and coordinate on the household, synced. A house pin marks it on the Places map and the trip's map, and
a **Near the apartment** filter on Places keeps the places within ¼, ½ or 1 mile of it, nearest first. Three new
synced columns on `households`.

**Implements:** [ADR-0023](../decisions/0023-the-apartment.md), and jon-platform `persistence-and-sync.md`
§ Adding a synced table or column. Branch `effort/the-apartment`. One PR. Queued after
[looking-counts](archive/looking-counts.md).
**Model:** `Household` (`BrightLightsSchema/Household.swift`), `DatabaseMigrations`, `cloudkit-expected-fields.txt`,
`PlaceNearness` and `NearRadius` (`BrightLightsPlaces/PlaceNearness.swift`), `MapPlacePicker`
(`BrightLights/MapPlacePicker.swift`), `SettingsView.householdSection`, `PlacesView`'s `nearness`, `nearMeChip`,
`frameNearby` and its map content, `StayPlanView.tripMap` and `framePins`, and `MKCoordinateRegion.framing(_:including:)`
(`BrightLights/PlacesView.swift`).

## Why

Jon, 2026-12-20: "Adding the apartment location would be fun." ADR-0023 has the reasons and what was rejected.

## Decisions pinned in this plan

### A — The schema

1. **Migration "Add the apartment v23"** (or the next free version): `ALTER TABLE "households"` adds `homeAddress`
   TEXT, `homeLatitude` REAL and `homeLongitude` REAL, all nullable. `Household` gains the three as optionals.
2. **`Household.Apartment`**, a `Sendable, Equatable` struct with `address: String`, `latitude: Double` and
   `longitude: Double`. `Household.apartment: Apartment?` is non-nil only when all three columns are set and the
   address isn't empty after trimming.
3. **One write sets or clears all three:** `Household.setApartment(_ apartment: Apartment?, householdID:, in db:)`
   updates the household row in one statement. Nothing else writes the columns.
4. **CloudKit:** add `homeAddress` (`ENCRYPTED STRING`), `homeLatitude` and `homeLongitude` (`ENCRYPTED DOUBLE`), each
   with its `sqlitedata_icloud_userModificationTime_<column>` (`ENCRYPTED INT64`), to `cloudkit-expected-fields.txt`
   and to a validated Development proposal in `docs/cloudkit/`, as capture-pages did. Don't import it: the architect
   imports at review, and Jon deploys.

### B — Choosing it

5. **Settings → Household** gains a row after the household's name: "The apartment", with the address in
   `.secondary` below it, or "Not set". Unset, the row's button is **Choose…**. Set, it's a menu with **Change…** and
   **Remove**. Choose and Change present `MapPlacePicker(initialQuery: "", title: "The apartment")` in a sheet.
   Picking a `MapPlace` writes its address line (`MapPlace.address`, falling back to `name`) and
   coordinate through decision 3. Remove clears all three. Identifier `settings-apartment`.

### C — The house pin

6. **Places map:** when `household.apartment` is set, the map content adds
   `Annotation("The apartment", coordinate:, anchor: .bottom)` with a `house.fill` symbol in a small circle, drawn
   below the place pins and not part of selection. Framing on filters is unchanged.
7. **The trip's map** (`StayPlanView.tripMap`) adds the same annotation. Where the map frames the whole stay (the
   initial camera, and choosing all days), the apartment's coordinate joins the pins' in
   `PlaceMapFraming.region`. A single day's or pin's framing leaves it out. `StayTripMap.pins` doesn't change: the
   apartment isn't a pin target.

### D — Near the apartment

8. **`PlacesView`** gains `@State private var apartmentRadius: NearRadius?`, `nil` at launch. `nearness` uses the
   apartment when `apartmentRadius` and `household.apartment` are both set, and otherwise today's Near me path.
9. **The chip** "Near the apartment" (`house`), beside Near me, on every platform, shown only when the apartment is
   set. It's a menu like Near me's tracking menu: Off, then "Within ¼ mi", "Within ½ mi" and "Within 1 mi" (from
   `NearRadius.allCases`). Choosing a radius sets `apartmentRadius` and calls `location.setNearRadius(nil)`. Choosing
   a Near me radius sets `apartmentRadius = nil`. Identifier `places-near-apartment`.
10. **Rows, order and the map** behave as Near me's do: nearest first with distances, the empty state's "Within 1
    mi" widen button, and the map framed on the places with the apartment included (`framing(_:including:)` with
    the apartment's coordinate). Lenses don't save it, as with Near me.

### E — Out of the chat

11. No chat tool's output includes the three columns. `BrightLightsMCPServer` reads the household only for its ID
    today; leave it that way.

## Tests

- Schema, in `BrightLightsSchemaTests`: the migration adds the three columns; `apartment` is nil with any column
  nil or a blank address, and set with all three; `setApartment` round-trips and `setApartment(nil)` clears all
  three.
- `PlaceNearness` from an invented apartment coordinate keeps and orders three invented places by distance, and
  drops one outside the radius.
- `BrightLightsMCPTests`: with an invented apartment set, `get_stay` and `find_places` output doesn't contain its
  address.
- UI test, with a new launch seed that sets an invented apartment: Places shows `places-near-apartment` → choose
  Within 1 mi → the rows show distances, nearest first. Without the seed, the chip is absent. Settings → Household
  shows `settings-apartment` with the invented address.
- Every address in a test or seed is invented: the repo is public.

## Done when

The tests pass, verification lines 1 and 2 pass ([verification.md](../verification.md)), and closeout (ADR-0005
D16) appends the device gate below and the deploy line under the setup steps.

## Device gate (Jon)

Setup, before the gate: deploy `households.homeAddress`, `households.homeLatitude` and `households.homeLongitude` to
CloudKit Production, then a TestFlight build.

**the-apartment:** (risk) TestFlight, iPad and Wendy's phone. Settings → Household → The apartment → Choose… →
search the apartment's address → pick it → the row shows it → Wendy's Settings shows the same address. While we're
here → the trip's map shows the house pin, framed with the stay's pins. Places → Near the apartment → Within ½ mi →
places nearest first with distances → Near me → the apartment chip turns off. Remove the apartment on the iPad → the
pin and the chip are gone on both devices.
