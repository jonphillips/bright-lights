# Effort — Responsiveness

**Status:** Ready · **Summary:** Measure, then fix, the main-thread work that makes the iPad sluggish while
labeling a place and editing its pictures. A trace comes first, so the fixes are the ones it shows, not guesses.
No schema change.

**Implements:** jon-platform `swift-style.md` (observation and queries). Branch `effort/responsiveness`.

## What Jon saw (2026-12-10, iPad, TestFlight)

"I tapped on an Apple Maps button, worked to create a place, and then once I started assigning tags, things got
really sluggish. Editing images in another place and things are just not as responsive as I would expect.
Something is slowing down the main thread."

His store holds four lists, a few hundred places, labels on many of them, and pictures.

## Suspects, from reading the code

These are where to look, not what to fix:

- **Whole-table fetches high in the tree.** `AppContainer` fetches every `Place` (and listings, reactions, stays),
  `PlacesView` fetches nine whole tables, and `ListsView` thirteen. One label assignment or picture write wakes
  each live `@FetchAll` on that table, and each re-runs its view's `body`.
- **Projections rebuilt in `body`.** `ListsView.lensGalleryCard` rebuilds `PlaceImageCoverProjection.make` and
  `placeQueryContext` (the vocabulary, every place's label set, every membership) **for each lens card**. Places
  and the place detail rebuild similar dictionaries on each pass.
- **The map.** The Places map diffs every marker on each `body` pass behind the detail.
- **Pictures.** Thumbnail decoding, or saving a reordered set, on the main actor.

## The work

### A — A trace before any fix

**Decisions pinned:**
- **A seeded store at Jon's scale:** 300 invented places, four lists of 20–100 entries, two facets with labels on
  most places, and three pictures on 50 places, behind a UI-test launch argument as
  `NavigationAndReviewUITests` seeds.
- **Two UI tests are the workloads:** (1) Places → open a place → **Add label** → assign five labels one by
  one; (2) open a place with pictures → make another the cover → drag the order → remove one. Each also runs once
  with the Places map visible behind the detail on an iPad simulator.
- **Record each with `xctrace`** (the SwiftUI and Time Profiler templates) through `quiet-run`. The PR gives the
  hottest main-thread frames and the count of `body` evaluations per view for each workload, before and after.
  Don't commit traces.

### B — Fix what the trace shows

**Decisions pinned:**
- **Fix in this order where the trace agrees:** (1) narrow fetches to what a view shows (a `@FetchAll` with a
  `where`, or a `@FetchOne` of a projection, as the M8 S1 `PlaceQuery` does); (2) build a projection once per
  `body`, or once in a model, never per row or card; (3) move decoding and writes off the main actor.
- **Behavior doesn't change.** No screen, filter, sort or count may differ. The existing tests stay green, and
  any projection moved into a model gets a test of its output.
- **A fix the trace doesn't justify isn't in this PR.** If the hot spot is inside SwiftUI or MapKit and isn't
  ours, stop, push the measurements, and label the PR `question-for-architect`.

### Amended 2026-12-10, after the first trace (#139)

The first trace measured XCUITest, not the app. Each element query asks the app's main thread for an
accessibility snapshot, and with 300 markers on the Places map behind the detail, those snapshots are the hangs.
The SwiftUI template doesn't record on the simulator (`Hitches is not supported on this platform`, and no run
data), so it can't give body counts there. These decisions replace A's measurement method. B is unchanged.

**A′ — Measure without the test runner**

**Decisions pinned:**
- **An in-app workload driver, DEBUG only,** behind `-BrightLightsResponsivenessWorkload labels|pictures`, plus
  `-BrightLightsResponsivenessMapBehind`. On the seeded store, it opens the place detail the way the app does (over
  the Places map when asked). Then it makes the same writes the controls make, through the same operations:
  five label assignments, then make cover, move and remove. It waits about a second between steps so each
  observation settles. Each step is an `os_signpost` interval in a `…perf` subsystem.
- **Record with `xctrace record --template "Time Profiler" --launch`** on the iPad simulator, with no XCTest
  attached. Report each step's signpost duration and the hottest main-thread frames inside the intervals.
- **Body counts come from `Self._logChanges()`,** DEBUG only, gated by the workload argument. Put it in the
  suspects' `body`s: the root container, `PlacesView` and its map content, `ListsView`, `PlaceDetailView`, its
  labels section, and `PlacePicturesSection`. Count `com.apple.SwiftUI` "Changed Body Properties" lines per view
  per workload from the simulator's `log show`.
- **The UI tests stay** as the correctness workloads. They aren't timed.
- **No device trace from Jon in this effort.** If A′ still shows nothing of ours, stop and label the PR
  `question-for-architect` again.

**C — The picture reorder and removal crash**

The picture UI workload crashes now and then in SwiftUI's collection update after a reorder or a removal,
with `UICollectionView` reporting an invalid item count. Jon's gate drags the order and removes a picture, so this
effort fixes it. The likely cause is ours. `PlacePicturesSection.moveImages` writes in a `Task`, so when `onMove`
returns, the rows are still in the old order. The `@FetchAll` update lands in a later transaction, and a removal
can overlap it.

**Decisions pinned:**
- **Reproduce it first.** Run the picture UI test repeatedly (`-test-iterations 10`, or a loop) until it crashes
  on this branch's code, and keep that crash log for the PR.
- **The rows reflect a move or removal in the same update as the gesture.** Make the write synchronous on the main
  actor (`withErrorReporting { try database.write { … } }`, the SQLiteData idiom; one place's pictures are a few
  rows). If the `@FetchAll` still delivers a later transaction, show a local order set synchronously in
  `onMove`, and drop it once the fetch matches. Same for remove and make cover.
- **Done when ten runs in a row pass,** and the PR says how many runs crashed before the fix.

## Device pass

The completing PR adds this gate to `device-passes.md`:

`- **Responsiveness:** TestFlight, iPad. Add a restaurant from Apple Maps → add five labels one after another →
each lands without a stall. Open a place with pictures → change the cover, drag the order, remove one → each
responds at once. Tell the architect whether anything still feels slow, and where.`

## Done when

- The PR shows A′'s before and after measurements for both workloads: step durations, hot frames, body counts.
- C's picture test passes ten runs in a row.
- The build is green through `quiet-run`, and SwiftLint is clean.
