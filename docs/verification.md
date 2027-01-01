# Verification

What every Bright Lights dispatch runs before it hands off, and what the architect reruns at the PR head. The house
rules for running it are jon-platform's and aren't restated here: noisy commands go through `quiet-run`, builds and
tests run elevated from the first attempt, a red check is the executor's to fix and rerun (`AGENTS.md`
§ Token discipline; `agent-collaboration.md` § Codex, "Red means fix it"), and no agent
drives or screenshots a simulator ("A runtime check is either a UI test or Jon's").

## The commands

Run `scripts/verify` before ready. It runs `scripts/check-drift.sh` to regenerate the project, check registry and
installer, run SwiftLint, package tests and the check-report fixture, compile test targets, and build for macOS.
App changes run unit tests and each new or edited UI test, compared by name across files; unchanged moves are
skipped. Shared base or project changes add each class's first test. `ran --required` checks records; use
`scripts/app-tests Class/testName` runs one test while iterating. `scripts/verify --full` runs all app tests and
the iOS Release build; the nightly uses it on `main`. Executors select tests only, never whole classes. Reviewers
run `scripts/verify`; the nightly is the only full UI-test run. The PR body and DONE-LOG name what ran, from `ran`.

## Bright Lights gotchas

- **Every UI-test launch starts from an empty database.** A UI-test launch argument opens a fresh temporary SQLite
  file, so no row from an earlier test or run can change what a test sees. Before 2026-12-20 the seeds wrote into the
  app's own database: a leftover stay made While we're here read "Starts in 9 days", and 200 responsiveness places
  covered a map pin (#206). `scripts/app-tests` still removes the app first.
- **Every UI test starts in portrait.** `setUp` pins `.portrait`; a test that needs landscape sets it and
  restores portrait in a `defer`. Before 2026-12-20 nothing pinned it, and eight tests that only passed in landscape
  sat red on `main` unnoticed (#206).
- **UI tests run in parallel, one class per area.** `scripts/app-tests` runs the app tests on three clones of the iPad
  simulator, one class at a time per clone. A new UI test goes in the class for the screen it opens first
  (`StaysUITests`, `PlacesAndListsUITests`, `SettingsUITests` or `CaptureAndResponsivenessUITests`) and
  uses the helpers in `BrightLightsUITestCase`. No test may rely on another having run.
- **The Xcode project is generated from `project.yml` and never committed;** only
  `project.xcworkspace/xcshareddata/swiftpm/Package.resolved` is tracked (jon-platform `docs/ios/drift-control.md`).
  `check-drift.sh` regenerates it. A new `.swift` file is invisible to its target until the project regenerates.
- **A brief that changes a screen pins a UI test in that screen’s class.** Changing `BrightLightsUITestCase.swift` runs every class.
- **Every fixture is invented:** the repo is public.
