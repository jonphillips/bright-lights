# Effort — Faster UI tests

**Status:** Ready · **Summary:** Verification line 2 drops from about 23 minutes to about 10. The crash-loop UI test
does two trips each instead of ten, `NavigationAndReviewUITests` splits into one class per area over a shared base
class, and `check-drift.sh` runs the app tests on three parallel simulator clones. No app code, no schema change.

**Implements:** [verification.md](../verification.md) line 2, after [app-tests-run](archive/app-tests-run.md).
Branch `effort/faster-ui-tests`. One PR.
**Model:** `scripts/check-drift.sh`, `BrightLightsUITests/` (today one file, `NavigationAndReviewUITests.swift`),
and `docs/verification.md`.

## Why

Jon, 2026-12-20, after #210: "Geez our test suite take a LONG time." The last line 2 run (2026-12-20, 16:49 to
17:12) took 23 minutes. `test-without-building` took 18.5 of them: 36 UI tests, one at a time, all in one class.
`testLeavingNewAndListsForSettingsDoesNotCrash` alone took 339 s, since it ends each of its 20 trips with a full
relaunch. The iOS Release build took about 3 minutes, and everything else about 1.5. CI on `main` takes 5–8 minutes
and runs no app tests, so it isn't the problem.

## Decisions pinned in this plan

### A — The crash loop

1. **`testLeavingNewAndListsForSettingsDoesNotCrash` runs each loop twice, not ten times.** Change only the two
   `0..<10` ranges to `0..<2`, and leave the steps and `openSettingsAndRelaunch` unchanged. The crash it guards
   against ([device-pass round 2](archive/device-pass-round-2.md) § C) was structural: SwiftUI trapped whenever a
   bound, non-empty stack was swapped for an unbound one in the detail column, and it tripped on the first move
   away from New. One trip catches that crash returning. The second catches one that needs state left by a
   relaunch.

### B — One class per area

2. **A base class holds what every test shares.** Add `BrightLightsUITests/BrightLightsUITestCase.swift` with
   `class BrightLightsUITestCase: XCTestCase`. Move into it `setUp` (with its portrait pin), the seed and fixture
   constants, and every helper the tests call (`launchSeededApp`, `launchResponsivenessApp`,
   `resetFilterArguments`, `selectSidebar`, `openSettingsPane`, `openSettingsAndRelaunch`, `openLabelsSettings`
   and the rest). A helper only one class calls may live in that class. Helpers become `internal` (or `final`
   members of the base class), never `public`.
3. **Four `final` subclasses, one file each, by what the test opens first.** Every one of today's 36 tests moves
   into one of these, with its body unchanged:
   - `StaysUITests`: While we're here, Stays, Coming up and the trip map
     (`testWhileHereShowsAndOpensNextStay`, `testStaysShowsSummaryAndDayOptions`, `testComingUpOpensNextTrip`,
     `testTripMapDayChipScrollsTheList`).
   - `PlacesAndListsUITests`: Places, the map and its cards, dossiers, Lists and lenses, and the apartment chip.
   - `SettingsUITests`: tests that start in Settings, including the crash loop, Labels and capture pages.
   - `CaptureAndResponsivenessUITests`: the `testCapture…` tests and the two `testResponsiveness…` tests.

   Where a test fits two classes, it goes in the one that holds fewer seconds of tests, by the durations in the
   last line 2 log. `NavigationAndReviewUITests.swift` is deleted. The PR body lists each class with its test count
   and its total seconds from the parallel run.
4. **No test may depend on another's state.** Every launch already starts from an empty database
   (verification.md § Bright Lights gotchas). If a test passes alone but fails in its new class or under
   parallelism, it's a hidden dependency: fix the test's own setup, and name the test and the cause in the PR.
   Don't edit an assertion to make it pass. If the fix would mean changing app code, label the PR
   `question-for-architect` and stop.

### C — Parallel clones

5. **`check-drift.sh` runs the app tests in parallel.** Add `app_test_workers=3` beside `app_test_simulator` at the
   top of the script, and add `-parallel-testing-enabled YES -parallel-testing-worker-count "$app_test_workers"` to
   the `test-without-building` call. Leave the name lookup, the boot and the uninstall as they are: the clones are
   made from that simulator after the uninstall. The unit tests in `BrightLightsTests` run the same way.
6. **Nothing else in the script changes.** The iOS Release build, the macOS build and their order stay. The flag
   and its "COMPILED AND LINKED, NOT RUN" message stay.

### D — The record

7. **Verification.md gains one gotcha**, after "Every UI test starts in portrait.":

   > - **UI tests run in parallel, one class per area.** Line 2 runs the app tests on three clones of the iPad
   >   simulator, one class at a time per clone. A new UI test goes in the class for the screen it opens first
   >   (`StaysUITests`, `PlacesAndListsUITests`, `SettingsUITests` or `CaptureAndResponsivenessUITests`) and
   >   uses the helpers in `BrightLightsUITestCase`. No test may rely on another having run.

8. **Measure it.** The PR body gives the wall time of `test-without-building` and of the whole line 2 run, from
   the `quiet-run` logs, before (16:49–17:12 on 2026-12-20: 18.7 and 22.8 min) and after. If the whole line 2 run
   still takes more than 12 minutes, say so and include the per-class times. That's a finding, not a failure.

## Tests

No new tests. The whole UI target and the whole unit target pass under line 2, in parallel, twice in a row (the
second run catches order dependence between clones). Run the crash-loop test alone once as well.

## Done when

Line 2 passes twice in a row at the PR head, the PR body has the timings from decision 8 and the class table from
decision 3, and closeout (ADR-0005 D16) has run. No device gate: nothing a person sees changes.

## Out of scope

- The iOS Release build in line 2 (about 3 minutes). It catches Release-only compile errors, and nothing has replaced
  it.
- Running app tests in CI.
- Shortening any other test, or editing an assertion.
