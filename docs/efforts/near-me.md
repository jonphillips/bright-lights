# Effort — Near me: the blue dot and a distance filter on Places

**Status:** Ready · **Summary:** On iPhone and iPad, the Places map shows where you are, and a **Near me** filter
keeps the places within ½ mi (or ¼ mi or 1 mi), nearest first, with their distances. Location is asked for on the
first tap, is never stored or synced, and is silent when denied. The pattern is copied from Galavant's location
client. No schema change.

**Implements:** [ADR-0021](../decisions/0021-where-we-are.md). Branch `effort/near-me`. Queued after
[list-cleanup](archive/list-cleanup.md).
**Model:** Galavant's `Galavant/LocationClient.swift` and `Galavant/DeviceLocationModel.swift`, with their tests,
and its map control in `Galavant/Trips/TripCanvasMapView.swift`. Mine them, never import them. Here:
`PlaceFilter` and `PlaceCheckSheet` (`BrightLightsPlaces`), `PlacesView`'s `filterBar`, `Map` and `framing`, and
`PlaceCheckSheetRowView` (`BrightLights/PlacesView.swift`). Also `project.yml`.

## The work

### A — Location (app target, iOS only)

1. Copy `LocationClient` and `DeviceLocationModel` into `BrightLights/`, inside `#if os(iOS)`. Keep their shape: a
   `Sendable` client of closures with `liveValue` and `testValue`, registered as `@Dependency(\.locationClient)`, and
   the four states offered, asking, tracking and withheld. Bring over Galavant's tests for the model into
   `BrightLightsTests`.
2. `project.yml`, iOS target only: `NSLocationWhenInUseUsageDescription` = "Bright Lights shows where you are on the
   Places map and finds places near you. Your location stays on this device." No background modes. The Mac target
   is unchanged. Follow `drift-control.md`, so the project is regenerated and not hand-edited.
3. `PlacesView` holds one `DeviceLocationModel` in `@State`. Its updates run in a `.task` tied to the screen, so they
   stop when Places isn't showing.

### B — The blue dot

In the Places `Map`:
- **Tracking:** `UserAnnotation()`, and `MapUserLocationButton` in `.mapControls`.
- **Offered:** Bright Lights' own button in the same place (`location`), which asks.
- **Asking:** the same button, inert.
- **Withheld:** neither.

Galavant's ADR-0046 §5 holds: the location doesn't move the camera on its own. Only the button and Near me (C) move
it.

### C — Near me

1. **Library (`BrightLightsPlaces`):**
   - `PlaceNearness { latitude, longitude, radius: NearRadius }`. `NearRadius` is `.quarterMile`, `.halfMile` or
     `.mile`: 402 m, 805 m or 1,609 m, with titles "¼ mi", "½ mi" and "1 mi".
   - `PlaceDistance.meters(from:to:)`, a great-circle distance, and `PlaceDistance.text(_ meters:)`. Under 0.1 mi it
     reads feet rounded to 50 ("350 ft"). Otherwise it reads miles to one decimal ("0.4 mi").
   - `PlaceFilter` gains `near: PlaceNearness?`, default nil. `filtered` drops places farther than the radius. It
     isn't part of `query`, so a lens can never save it. `PlaceCheckSheet`'s meal-independent filter passes it
     through.
   - When `near` is set, `PlaceCheckSheet` sorts each standing group by distance, ties by name, and `Row` gains
     `distanceMeters: Double?`.
   - `PlaceNearness.shouldRefresh(from old:, to new:) -> Bool` is true when the device has moved more than 25 m, so
     the list doesn't reshuffle on every reading.
2. **The filter bar (iOS):** a **Near me** chip comes first, with the `location` symbol.
   - **Offered:** tapping it asks, then turns on ½ mi.
   - **Tracking:** it's a menu with **Off**, **Within ¼ mi**, **Within ½ mi** and **Within 1 mi**. Its title is
     "Near me" when off and "Within ½ mi" when on.
   - **Asking:** inert.
   - **Withheld:** hidden. If location is withheld while Near me is on, Near me turns off.

   The choice is `@State`, so it's off at launch.
3. **While it's on:**
   - Each row shows its distance (`PlaceDistance.text`) in its secondary line.
   - Until the first reading arrives, the list's empty state reads "Finding where you are…".
   - With no places in range, it reads "Nothing within ½ mi." and, below ½ mi, offers a **Within 1 mi** button.
   - The map frames the device's position and the places found. Pass the device's coordinate to `framing` alongside
     the places, so a single nearby place doesn't zoom in to street level.
4. **Mac:** no chip, no dot, no button. The Mac build doesn't compile any of A to C.

## Tests

- Package: `PlaceDistance` (a known pair of invented Williamsburg coordinates, and the text at 30 m, 160 m and
  1,500 m). Each radius's boundary, inside and outside. Near me combined with the kind and list filters. The
  distance order within a group, ties by name. `near` nil leaves everything as it was. `query` is identical with and
  without `near`. `shouldRefresh` at 10 m and 40 m.
- App: Galavant's `DeviceLocationModel` tests, adapted. Tapping Near me while offered asks and turns on ½ mi.
  Withheld hides it, and turns Near me off if it was on.
- **Simulator check (executor):** run the iPhone simulator with a custom location of 40.7144, −73.9614 (Williamsburg)
  and the invented UI-test seed. Turn on Near me and attach a screenshot to the PR showing the blue dot, the chip,
  and rows with distances.

## Done when

The tests above pass, the screenshot is on the PR, the build is green through `quiet-run` for iOS and Mac, and
SwiftLint is clean. Then closeout (ADR-0005 D16), appending the device gate below.

## Device gate (Jon)

TestFlight, iPhone, on the next stay:

1. Places → map → tap the location button → allow → the blue dot is where you are.
2. **Near me** → the list keeps the places within ½ mi, nearest first, with distances, and the map frames you and
   them. Switch to 1 mi → more appear.
3. Walk a block → the distances update without the list jumping around.
4. Tell the architect whether ½ mi is the right default.
