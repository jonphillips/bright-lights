# Effort — Getting home

**Status:** Ready · **Summary:** Venues get a location in the source registry, and the trip's evening shows say how
long it takes to get home: "12 min walk home" or "35 min home by transit", from Apple Maps at about the time the show
lets out. A listing's detail and a place's dossier show walking and transit minutes. No schema change.

**Implements:** [ADR-0024](../decisions/0024-getting-home.md). Branch `effort/getting-home`. One PR. Queued after
[trip-map-labels](archive/trip-map-labels.md).
**Model:** `docs/sources/registry.json` and its bundled copy, `RegistrySource` and `Source.checkingOptions(for:)`
(`BrightLightsSchema/SourceRegistry.swift`), `Household.apartment`, `WhatsOnItem`, `WalkingTimeClient`
(`BrightLightsMCP/Sources/BrightLightsMCPServer/WalkingTimeClient.swift`), `PlaceDistance`, `ListingRow` and
`InteractiveListingRow` (`BrightLights/ListingRow.swift`), `ListingDetailView` (`BrightLights/AppContainer.swift`),
`StayPlanView`'s day sections, and `PlaceDetailView` (`BrightLights/PlacesView.swift`).

## Why

BRAINSTORM: "A late show in the West Village means a late L train or a cab, while BAM, Bell House and Union Hall are
close. Each evening listing could show a small 'getting home' estimate." ADR-0024 has the reasons and what was
rejected.

## Decisions pinned in this plan

### A — Venue locations

1. **Registry field.** A source may carry `"location": {"address": "…", "latitude": 40.7…, "longitude": -73.9…}`.
   `RegistrySource` decodes it as an optional `VenueLocation` (`Sendable, Equatable, Decodable`: `address`,
   `latitude`, `longitude`). `Source.venueLocation(for registryID: String) -> VenueLocation?` reads it from the
   bundled registry, built the way `checkingOptionsByID` is. No column, no migration, no CloudKit field.
2. **Which sources.** Every non-`skip` source whose listings happen at one address, or in rooms a short walk apart,
   gets one: the `venue` sources, and presenters with one home (Cooper Union's Great Hall, 92NY, the Strand, the
   Greene Space, LIVE from NYPL, the Public, Atlantic Theater Company, Playwrights Horizons, UCB). Aggregators,
   festivals and editorial sources get none. The PR body lists each source left out with a few words on why.
3. **`scripts/venue-locations`**, a macOS Swift script, runs `MKLocalSearch` for each eligible source's `name` with
   "New York" in the New York region, and prints, per source, the registry ID, the top result's name, address line and
   coordinate, as JSON for pasting. It writes nothing and makes one request a second. Use it to fill decision 2, and
   correct by hand any result that's the wrong building. The PR body has a table: source, address used, and the Apple
   Maps result name.
4. **Bump `registry_version`** and copy the registry into `BrightLightsSchema/Resources`, as `check-drift.sh` requires.
   `check-drift.sh` also fails a `location` whose address is empty or whose coordinate is outside
   `PlaceSearchRegions.newYork` (latitude 40.555 to 40.905, longitude −74.135 to −73.785).

### B — The travel-time client

5. **`TravelTimeClient`** in `BrightLightsPlaces`, a dependency shaped like `PlaceTimeZoneClient` and registered as
   `\.travelTimeClient`:
   `minutes(from: Coordinate, to: Coordinate, mode: TravelMode, departingAt: Date?) async -> Int?`, where
   `TravelMode` is `.walking` or `.transit`. `liveValue` builds an `MKDirections.Request` with that transport type and
   `departureDate`, calls `calculateETA()`, and returns `Int(ceil(expectedTravelTime / 60))`, or nil on any error.
   `testValue` reports an unimplemented call; previews return fixed minutes.
6. **`TravelTimes`**, an actor in `BrightLightsPlaces`, wraps the client for the app: it remembers answers for the
   session, keyed by both coordinates rounded to 4 decimal places, the mode, and the departure rounded down to the
   hour; it shares one request among callers asking the same key at once; and it doesn't remember a nil. It sends one
   request to Apple Maps at a time, queuing the rest, as Galavant's `TripPlanningModel.fetchMissingETAs` does: MapKit
   throttles a burst of `calculateETA` calls, and a throttled call is a nil that leaves the row blank. The app holds
   one instance. Nothing is written to disk or synced.
7. **The MCP helper's `WalkingTimeClient.live`** calls `TravelTimeClient.liveValue` with `.walking` and no departure.
   Its public shape stays, so the MCP tests don't change.

### C — What it says

8. **`GettingHome`**, a pure type in `BrightLightsPlaces`:
   - `GettingHome.departure(for listing: Listing) -> Date?`: nil for a run (`closesAt` set) or a start before 5 PM
     New York time; otherwise `startsAt` plus 2 hours.
   - `GettingHome.rowText(walk: Int?, transit: Int?) -> String?`: "N min walk home" when `walk` is 20 or less;
     otherwise "N min home by transit" when `transit` is set; otherwise nil.
   - `GettingHome.detailText(walk: Int?, transit: Int?) -> String?`: "Walk N min · Transit N min", dropping a missing
     half, and nil when both are missing.
9. **The trip's rows.** In `StayPlanView`, a listing row (an option, an extra-day item, a running show, and a
   booking) asks, in a `.task` keyed on the listing's ID, for walking minutes from the venue to the apartment at
   `GettingHome.departure`, when all three of the venue location, the apartment and the departure are there, and for
   transit minutes only when the walk is over 20 minutes or has no answer (`rowText` doesn't read transit
   otherwise). `ListingRow` gains `gettingHome: String?`, shown as a `.caption` `.secondary` line with a `figure.walk` or
   `tram.fill` symbol after the date line. Rows elsewhere (Coming up, Events to Review) pass nil and ask nothing.
   Identifier `listing-getting-home`. The booking row in the day section shows the same line.
10. **`ListingDetailView`**, for a listing with a departure, a venue location and the apartment, adds a "Getting home"
    `LabeledContent` after When, valued `GettingHome.detailText`, with "leaving about 10:00 PM" (New York time) below in
    `.caption`. Identifier `listing-detail-getting-home`. Missing answers leave the row out.
11. **`PlaceDetailView`**, for a place with a coordinate when the apartment is set, adds "From the apartment" valued
    `GettingHome.detailText`, departing now, after the address. Identifier `place-detail-from-apartment`.

### D — Out

12. No chat tool gains travel times or venue locations, and the MCP helper's walking minutes behave as they do
    today. No model prompt carries the apartment. Listing pins on the trip's map, sorting by time home and a cab
    estimate are out (ADR-0024 Consequences).

## Tests

- `SchemaTests`, beside the registry tests: an eligible venue (Bell House) decodes its `location`; an aggregator (DoNYC) has none;
  every `location` in the bundled registry has a non-empty address and a coordinate inside the New York box.
- `GettingHomeTests`: `departure` is nil for a run and for a 2 PM start, and 10:00 PM for an 8 PM start; `rowText`
  picks walking at 20, transit at 21, nil with only a 45-minute walk; `detailText` drops a missing half.
- `TravelTimesTests`, with an injected client that counts calls: two callers with the same key make one request; a
  departure in the same hour reuses it, the next hour doesn't; a nil answer is asked again; two different keys asked
  at once reach the client one after the other, never overlapping.
- UI test, in the trip's class, with a launch seed that sets an invented apartment, a stay, and an 8 PM option at a
  venue with a location, and a `travelTimeClient` override returning 14 walking and 22 transit minutes:
  `listing-getting-home` reads "14 min walk home"; the detail's `listing-detail-getting-home` reads "Walk 14 min ·
  Transit 22 min". With no apartment seeded, neither shows.
- The apartment in every test and seed is invented: the repo is public. Venue addresses are public and may appear.

## Done when

The tests pass, `scripts/verify` passes ([verification.md](../verification.md)), the PR body has the venue table, and
closeout (ADR-0005 D16) appends the device gate below.

## Device gate (Jon)

**getting-home:** (feel) TestFlight, iPhone, with the apartment set and a stay holding evening shows at a nearby
venue (Union Hall, the Bell House) and a far one (Bowery Ballroom, Comedy Cellar). While we're here → the nearby show's
row says "N min walk home" and the far one's "N min home by transit" → open the far one → Getting home shows walking
and transit with "leaving about" two hours after the start → Places → open a place → From the apartment shows both.
Tell the architect whether the minutes look right against Apple Maps, whether 20 minutes is the right walking cut-off,
and whether two hours after the start suits comedy and concerts.
