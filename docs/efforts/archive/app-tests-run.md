# Effort — The app tests run

**Status:** Ready · **Summary:** `BRIGHT_LIGHTS_RUN_APP_TESTS=1 scripts/check-drift.sh` removes the app from the
iPad simulator and runs `BrightLightsTests` and `BrightLightsUITests` there, and without the flag the script says
plainly that they were compiled and not run. No schema change.

**Implements:** [verification.md](../../verification.md) line 2, after Yes Chef's `YESCHEF_RUN_APP_TESTS`.
Branch `effort/app-tests-run`.
**Model:** `scripts/check-drift.sh`, plus whatever in `BrightLights/` and `BrightLightsUITests/` turns the eight
tests that are red on `main` green (decision 5, added in answer to the question on #206).

## Why

Bright Lights had no verification contract, so each slice ran the one UI test its brief named, and nothing ran the
whole `BrightLightsUITests` target. In the M14 S4 review (#204), `testWhileHereShowsAndOpensNextStay` was found red
on `main`: a stay left on the simulator by an earlier run came first, and the countdown read 9 days, not 10. It
passed once the app was removed from the simulator. Neither the executor nor the review would have noticed.

## Decisions pinned in this plan

1. **The flag is `BRIGHT_LIGHTS_RUN_APP_TESTS`.** When it's set, after the existing `build-for-testing` stage:
   - **Find the simulator by name**, `iPad Pro 13-inch (M5)`, in one variable at the top of the script. If
     `xcrun simctl list devices available` doesn't name it, fail and say which simulator is missing.
   - **Boot it** (`xcrun simctl bootstatus <udid> -b`), then **remove the app**:
     `xcrun simctl uninstall <udid> com.jonphillips.BrightLights`. An app that isn't installed isn't a failure;
     any other uninstall error is.
   - **Run** `xcodebuild test-without-building -project BrightLights.xcodeproj -scheme BrightLights -destination
     'platform=iOS Simulator,id=<udid>' -onlyUsePackageVersionsFromResolvedFile` through `quiet-run`, with no
     `-only-testing`: both app test targets run.
2. **A guard that inspects nothing fails** (jon-platform `drift-control.md`). Count `BrightLightsUITests`' Swift
   files and fail on zero, as the script already does for `BrightLightsTests`.
3. **Without the flag, say so.** Print, before the final summary line:

   ```text
   App tests: COMPILED AND LINKED, NOT RUN.
   Set BRIGHT_LIGHTS_RUN_APP_TESTS=1 to run them on the iPad simulator (verification.md line 2).
   ```

   With the flag, the final summary line names the app test run.
4. **Red on `main` is a question, not a fix.** If a test fails on a clean run of this branch, check whether it
   fails on `main` too. Don't edit an assertion or a seed. Open the PR with the failing tests listed, label it
   `question-for-architect`, and stop.
5. **The eight red on `main` are fixed in this PR** (architect, answering #206, 2026-12-20). Line 2 is no gate while
   it's red, so the effort isn't done until it's green. The eight are `testDetailNoteSavesAndAppearsOnTheListCard`,
   `testLabelsSettingsAddsLooseLabelAndOpensEditableLabelPage`, `testListMapCardOpensPlaceAndStaysOpen`,
   `testMergePlacesAndAddToList`, `testPictureHeaderDoesNotChangeTheNoteRowWidth`,
   `testPlaceMapPinOpensAndReopensItsCard`, `testResponsivenessAssignsFiveLabelsWithMapBehindDetail` and
   `testResponsivenessEditsPicturesWithMapBehindDetail`.
   - **Start with the orientation.** Every passing test that opens the map dossier rotates to `.landscapeLeft`
     first; the failing ones don't, so they run in portrait. There the iPad Pro 13-inch is 1032 pt wide, and the
     failures put the dossier's Close and Edit buttons at x ≈ 1036–1110: off the screen's right edge. The likely
     cause is `PlaceMapSplitView`'s regular-width branch (`PlacesView.swift`): the list column (min 320 pt) plus the
     410 pt dossier and its padding over the map don't fit beside the sidebar in portrait. Confirm it from the
     tests' own screenshot attachments in the `.xcresult`. Don't drive or screenshot the simulator yourself.
   - **Portrait is a real layout, so fix the app, not the test.** Jon uses the iPad both ways. Where the regular-width
     layout can't fit the list, the map and the 434 pt dossier side by side, the dossier opens as the compact
     branch's sheet (`.medium`/`.large` detents) instead. Decide fit by the width the split view is given, not by
     orientation or device.
   - **Pin the starting orientation.** `setUp` sets `XCUIDevice.shared.orientation = .portrait`, so no test
     inherits a rotation from the run before it. The landscape tests keep setting and restoring their own.
   - **A test may change only where a merged brief deliberately changed what it checks.** Cite that brief in the
     PR. Otherwise the rule in decision 4 stands: no edits to assertions or seeds, and the app gets the fix.
   - **Every UI-test launch gets a fresh database** (architect, second answer on #206). The seeds upsert their own
     rows and leave everything else, so 200 responsiveness places left by an earlier test covered the pin
     `testPlaceMapPinOpensAndReopensItsCard` taps. Follow `-BrightLightsOneReviewUITest`'s path: a launch with any
     UI-test argument opens a new temporary SQLite file, with sync unavailable, and then runs the normal bootstrap and
     its seeds. Line 2's uninstall stays.
   - **A test may change how it drives the UI, but not what it checks.** Submitting with `typeText("\n")` instead of
     tapping the software keyboard's Return key is such a change.
   - **The last three** (architect, third answer on #206):
     - `testDetailNoteSavesAndAppearsOnTheListCard`: the merged places-dossier brief
       (`docs/efforts/archive/places-dossier.md`, "What the card showed moves into the dossier") retired the card, so
       "the card shows it" now means the reopened dossier's inline note field holds the text. The last assertion
       checks `place-note-field`'s `value`, citing that brief. That's a merged brief changing what the test checks.
     - `testMergePlacesAndAddToList`: a row that looks like a button takes a tap across its whole width. The
       **Add to list…** menu's label fills the row (`.frame(maxWidth: .infinity, alignment: .leading)` and
       `.contentShape(.rect)`), as the **Add label** button beside it already does. The app changes; the test doesn't.
     - `testResponsivenessAssignsFiveLabelsWithMapBehindDetail`: on the iPad the Labels picker is a 580 × 640 pt
       sheet, so Cuisine 5 and 6 sit below its fold and aren't in the hierarchy until scrolled. The test swipes the
       picker's list up until each label is hittable before tapping it: a change to how it drives, not what it checks.
   - **The width starts unknown, not zero.** `PlaceMapSplitView` holds the measured width as an optional. Until it's
     measured, neither the overlay nor the sheet shows, so a place that's already open never flashes a sheet on the
     first frame.
   - The PR lists each of the eight with one line: the cause, and whether the app or the test changed. If one
     needs a design choice beyond the dossier rule above, ask in the PR again.

## Tests

None in Swift. The script is the change.

## Done when

- All eight from decision 5 pass inside the full target run, and the PR lists each one's cause and fix.
- `BRIGHT_LIGHTS_RUN_APP_TESTS=1 scripts/check-drift.sh` passes twice in a row, and the PR quotes the executed-test
  counts for both targets from the `quiet-run` log (not just the exit code).
- `scripts/check-drift.sh` without the flag passes and prints the not-run block.
- Closeout (ADR-0005 D16), appending the device gate below.

## Device gate (Jon)

The dossier now depends on the width it's given (decision 5), so on the iPad, on Places:

1. In portrait, tap a row: the dossier opens as a sheet, with Close and Edit on screen. Close it.
2. Rotate to landscape and tap a row: the dossier floats over the right of the map, as before.
3. With it open, rotate back to portrait: the same place is still open, now as the sheet.
4. In the open dossier, tap anywhere along the **Add to list…** row, not just its words: the menu opens.
