# ADR-0024: Getting home

*Status: proposed — 2026-12-21. Summary: A venue's location goes in the source registry, so an evening show on the
trip says how long it takes to get home: "12 min walk home" when it's walkable, else "35 min home by transit", from
Apple Maps at about the time the show lets out. A listing's detail and a place's dossier show both. Nothing is stored
or synced, and the apartment's coordinate goes only to Apple Maps.*

## Context

BRAINSTORM, 2026-11-18: "From Williamsburg, rank by travel time from the apartment, not distance. A late show in the
West Village means a late L train or a cab, while BAM, Bell House and Union Hall are close. Each evening listing could
show a small 'getting home' estimate." PRODUCT lists it under Later. ADR-0023 gave it an origin, and left walking
times from the apartment for later.

What already exists:

- `Household.apartment` (ADR-0023): an address and a coordinate, synced.
- `WalkingTimeClient` in the MCP helper (M7): `MKDirections.calculateETA` for walking minutes, which the chat uses for
  "where to eat before the show".
- `Source.checkingOptions(for:)` reads registry-only fields from the bundled `registry.json` by `registryID`, with no
  column and no sync.
- Places have coordinates. Listings don't: a listing's venue is its source, and a source has no location. That's also
  why the trip's map can't pin listings (ADR-0008 Amendment 3 D4).

## Decision

1. **A venue's location is registry data.** A source whose listings happen at one address, or in rooms a short walk
   apart (Comedy Cellar's, say), gets an optional `location` in `registry.json`: an address line, a latitude and a
   longitude. Venue addresses are public, so they belong in the repo. The app reads them from the bundled registry by
   `registryID`, as it reads checking options: no column, no CloudKit field, no migration. Aggregators, festivals and
   editorial sources get none, and their listings get no estimate.
   - **Not a column on `sources`:** the registry owns everything else about a venue, and a synced column would need a
     schema deploy to change a fact that only changes when a venue moves.
   - **Not a place per venue:** ADR-0007 keeps venues out of Places.
2. **Filled once by a script.** `scripts/venue-locations` searches Apple Maps for each source's name in New York and
   prints a proposed `location` per source with the result's name, for review in the PR. It writes nothing. A source
   added later runs it again.
3. **One travel-time client.** `TravelTimeClient` (a dependency) answers minutes from one coordinate to another by
   walking or by transit, departing at a given time, through `MKDirections.calculateETA`. A failure is nil, and the
   app says nothing rather than guess. Answers are remembered for the app's session, and never stored or synced.
4. **What a row says.** Only on the trip (While we're here), only for a listing at a single time starting at 5 PM or
   later, and only when the venue has a location and the apartment is set. The trip leaves the show's venue about two
   hours after the start. If the walk home is 20 minutes or less, the row says "12 min walk home". Otherwise, with a
   transit answer, it says "35 min home by transit". With neither, it says nothing.
   - **Transit, not a cab.** A late L train is the real question. A cab is the fallback Jon already knows, and
     driving times would mostly say "15 min".
   - **The trip only.** It's the screen where "is it worth the trek tonight?" is asked, and it bounds the Apple Maps
     requests to one stay's shows.
5. **Details show both.** A listing's detail, for the same listings, shows a Getting home row with walking and transit
   minutes and the leaving time it assumed. A place's dossier shows "From the apartment" with both, leaving now.
6. **The apartment goes only to Apple Maps.** A directions request carries the apartment's coordinate to Apple, as the
   picker's search already carried its address. ADR-0023 D5 still holds: no repo, model or chat tool gets it.

## Consequences

- No schema change. A registry change bumps `registry_version`, which `check-drift.sh` enforces.
- Apple Maps throttles directions requests. The trip's rows ask only as they appear, remember answers, and show
  nothing on a throttled request rather than retry.
- Venue locations also make listing pins on the trip's map possible. That stays an open question, decided from M14's
  device pass.
- Later: sorting by time home, a cab estimate, and the chat's `near` taking "the apartment". Each is a small change
  once this has been used on a stay.
