# Effort — Search on the map

**Status:** Ready · **Summary:** A search field over the Places map finds our own places first, then Apple Maps,
and moves the map to what's picked. Our place opens its card, and an Apple Maps place shows the Add place pill.
Galavant's overlay, on `MapPlacesKit`. No schema change, no store change.

**Implements:** [ADR-0016](../../decisions/0016-map-search-and-the-share-sheet.md) D1, plus a flaky test in the same package (D), on M4's map
([M4](../../milestones/archive/M4-places.md)) and Device-pass round 2's pill (H) and pin card (I). Branch
`effort/map-search`.

## The work

### A — The search field

- Adapt `~/code/galavant/Galavant/MapPlaceSearchOverlay.swift` into Bright Lights. It's a field laid over the
  top of the map ("Search places and Maps"), with a clear button and a results list below it while the field has
  focus and a query. Mine Galavant's view; don't import it. It's built on `GalavantPlaces`, while ours uses
  `MapPlacesKit`'s `MapPlaceSearchModel(viewport:)`, which already does as-you-type completions. Feed it the
  camera's visible region through `visibleRegionChanged`, as Galavant does.
- The field shows on iPad and iPhone. On the iPhone it doesn't cover the map's own controls.

### B — Our places first

- A pure function in `BrightLightsPlaces` returns the household's places whose name contains the query, ignoring
  case and accents. Names that start with the query come first, then the rest by name, at most 5. It looks at
  every place in the household, whatever the list's filters say.
- The results list has two groups: **Our places** (name, kind symbol, the standing word) and **Apple Maps**
  (title, subtitle). If an Apple Maps suggestion is one of ours (same `mapItemIdentifier` once resolved), it shows
  only under Our places.

### C — Picking a result

- **One of ours:** close the results, move the camera to the place (keep the zoom if it's already close, otherwise
  zoom to street level), select its pin, and open its card. This is the same state a pin tap reaches
  (`selectedPlaceID`, `.card(id, .pin)`).
- **An Apple Maps result:** resolve it (`MapPlaceSearchModel.resolve`), move the camera there, and set
  `destination = .mapItem(item)`, so the **＋ Add place** / **Open place** pill shows at the place, as for a tapped
  POI. Nothing is added until the pill is tapped.
- **Return** picks the first result. **Clear** empties the field and leaves the map where it is.

### D — The flaky pacing test

`ListMatchingTests` "paces fallback queries one and a half seconds apart" fails at random in CI: on main
(2026-12-05 16:48) and on #94. Both runs show an issue at the `clock.run(timeout: .seconds(5))` line, then a
`CancellationError`. That timeout is real time, so on a busy runner the three paced searches don't finish inside
it, and the test clock cancels the task. The app's pacing is fine. The test's wait is the problem.

- Make the test deterministic: no real-time timeout and no `Task.yield()` loops whose result depends on the
  runner's load. For example, step the `TestClock` one pause at a time, advancing exactly 1.5 seconds once each
  search has started, or record the durations `ListMatching` asks to sleep for and assert those. The assertion
  stays the same: searches start at 0, 1.5 and 3 seconds.
- Check the file's other clock-driven tests for the same `run(timeout:)` pattern, and fix any that have it.
- Done when the test passes 50 times in a row through `quiet-run swift test --filter fallbackQueryPacing`
  in a loop, with the package's other tests running in parallel.

## Tests

- The name match: prefix before contains, case and accents ignored, other households and the 5-result cap
  excluded, filters ignored.
- Merging: an Apple Maps result that resolves to one of our places appears once, under Our places.
- Picking decides `.card` or `.mapItem` as a pure function of the result, so it's tested without a map.
- Every place name in tests is invented: the repo is public.

## Not in this effort

- The share extension and the store move (their own efforts).
- Searching listings, lists or labels.
- Saving recent searches.

## Done when

- A, B and C are built, D's test is fixed, and the tests above pass.
- The build is green through `quiet-run`, and SwiftLint is clean.
- No simulator driving and no screenshots (jon-platform `agent-collaboration.md`, the runtime-check rule). What
  needs an eye is the device gate's.

## Device gate (Jon)

On TestFlight, iPad then iPhone:
1. Type part of one of our places' names. It's listed under **Our places**. Pick it: the map moves there and its
   card opens.
2. Type a restaurant we don't have. Pick the Apple Maps result: the map moves there and **＋ Add place** sits at
   the place. Tap it: the place is added.
3. Search for one of ours by its Apple Maps name. It shows once, under Our places.
