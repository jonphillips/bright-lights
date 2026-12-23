# Effort — A map opens on its places

**Status:** Ready · **Summary:** A list's map, and a stay's trip map opened from its row, can open with pins off both edges: they frame their places before the sidebar takes its share of the width, then keep that zoom. Both frame again when their size changes, until someone moves the map. One dispatch, no schema change.

**Implements:** the fix for `list-map-first-frame`, found in #226 and moved here from `docs/bugs.md`.

## The cause, measured

On `main` (f6456cf), landscape iPad simulator, with the size and camera logged:

- **List map** (pushed: Lists → On several lists): laid out at 895 points wide and framed for that (0.026° of longitude, right for places 0.02° apart). About 20 ms later the sidebar's inset makes it 575 points wide. MapKit keeps the zoom, so 0.0167° shows and the outer pins are off both edges.
- **Trip map** (pushed: Coming up → a stay's row): the same, 956 points and then 636.
- **Not affected on opening:** the Places map, and the trip map opened from the sidebar. Each is framed at its final size.

**Setting the same region again does nothing.** The camera already equals `.region(frame)`, so the assignment is no change and the map ignores it. That was tried and failed. The region has to depend on the map's size.

## Decisions

1. **`PlaceMapFraming.fitted(_:width:height:)`**, pure, beside `region(latitudes:longitudes:)`. It grows one axis of a region to the map's own shape and never shrinks either. With `scale = cos(latitude)`:
   - `latitudeDelta = max(latitudeDelta, longitudeDelta * scale * height / width)`
   - `longitudeDelta = max(longitudeDelta, latitudeDelta / scale * width / height)`, from the region's own deltas
   - a zero width or height returns the region unchanged.
2. **`PlaceListMapPane`** (`ListsView.swift`), which lists and lenses share, keeps its size from `onGeometryChange` and frames through `fitted`. It frames again on a size change only while all three hold:
   - no place is selected;
   - `camera.positionedByUser` is false;
   - no place has been selected since the last framing. Opening the dossier changes the map's size too, and closing it must not throw away the zoom.

   A filter change frames, as today, and starts this over. Framing on a size change isn't animated.
3. **The trip map** (`StayPlanView.framePins`) does the same. It remembers what it last framed (the pins, and whether the apartment was included) and frames that again on a size change while `mapCamera.positionedByUser` is false. A chosen day or pin stays framed, since it was the last thing framed.
4. **No delays,** and no `.id` that rebuilds the map.

The architect tried D1 and D2 on `main`: the new list test failed before, and all of `PlacesAndListsUITests` passed after. D3 is untried.

## Tests

- **Package,** `PlaceMapFramingTests`: a wide box in a tall map grows its latitude; a tall box in a wide map grows its longitude; two widths give two regions; a zero size changes nothing.
- **`PlacesAndListsUITests.testSeveralListsMapOpensWithItsPlacesInView`,** landscape: open On several lists, touch no filter, and pins 601, 602 and 615 exist and are hittable. Red on `main`. Take the "first framing is a recorded bug" comment out of `testSeveralListsMapShowsTheFilteredPlaces`.
- **`StaysUITests`,** landscape: open the next stay from its Coming up row (`coming-up-stay-…`), with two invented places pinned at one latitude and 0.02° of longitude apart. Both pins are hittable without touching the map. The seed's `place` helper needs a longitude. Run it on `main` first: the measured widths say it's red there. If it isn't, say so in the PR and keep the test.

## Done when

- Those pass, `scripts/verify` has run, and the PR says which new tests were red before the fix.
- `docs/device-passes.md`: once the list test passes, **several-lists** becomes the line below, exactly. #226 held it back for this bug.

  `- **several-lists:** (feel) TestFlight, iPad → Lists → On several lists → tell the architect whether the order looks right, and whether a place you know is on two lists is missing (it may be two places that need Same place as…). After the next mini install, ask the chat "which places on several of our lists haven't we tried?" → it names the same places as the app, in the same order. ([brief](efforts/archive/several-lists.md))`

## Device pass

None. Every step passes or fails on one device with local data, so the tests carry it.

## Out of scope

The Places map; how any map keeps its zoom after someone moves it; the 1.3 padding and the 0.006° minimum.

## Dispatch ledger

- [ ] Dispatch 1 — `fitted`, the list and lens map, the trip map, and the tests
