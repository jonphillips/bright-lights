# Effort — The app tests run

**Status:** Ready · **Summary:** `BRIGHT_LIGHTS_RUN_APP_TESTS=1 scripts/check-drift.sh` removes the app from the
iPad simulator and runs `BrightLightsTests` and `BrightLightsUITests` there, and without the flag the script says
plainly that they were compiled and not run. No app code, no schema change.

**Implements:** [verification.md](../verification.md) line 2, after Yes Chef's `YESCHEF_RUN_APP_TESTS`.
Branch `effort/app-tests-run`.
**Model:** `scripts/check-drift.sh` only.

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

## Tests

None in Swift. The script is the change.

## Done when

- `BRIGHT_LIGHTS_RUN_APP_TESTS=1 scripts/check-drift.sh` passes twice in a row, and the PR quotes the executed-test
  counts for both targets from the `quiet-run` log (not just the exit code).
- `scripts/check-drift.sh` without the flag passes and prints the not-run block.
- Closeout (ADR-0005 D16). No device gate.
