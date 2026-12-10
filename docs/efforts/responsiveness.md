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

## Device pass

The completing PR adds this gate to `device-passes.md`:

`- **Responsiveness:** TestFlight, iPad. Add a restaurant from Apple Maps → add five labels one after another →
each lands without a stall. Open a place with pictures → change the cover, drag the order, remove one → each
responds at once. Tell the architect whether anything still feels slow, and where.`

## Done when

- The PR shows the before and after measurements for both workloads.
- The build is green through `quiet-run`, and SwiftLint is clean.
