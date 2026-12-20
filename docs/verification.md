# Verification

What every Bright Lights dispatch runs before it hands off, and what the architect reruns at the PR head. The house
rules for running it are jon-platform's and aren't restated here: noisy commands go through `quiet-run`, builds and
tests run elevated from the first attempt, a failure from an elevated run is pasted and stops the work (`AGENTS.md`
§ Token discipline; `agent-collaboration.md` § The loop, "A brief's verification stanza is lean"), and no agent
drives or screenshots a simulator ("A runtime check is either a UI test or Jon's").

## The commands

Run line 1, plus each later line the diff matches.

1. **Always:** `scripts/check-drift.sh`. It regenerates the Xcode project, checks the bundled source registry and
   the installer's dry run, runs SwiftLint, `swift test` for `BrightLightsLibrary` and `BrightLightsMCP`, and the
   `check-report` fixture, then `build-for-testing` (compiles and links `BrightLightsTests` and
   `BrightLightsUITests`, runs neither) and the iOS Release and macOS builds. `check-handoff` runs last and only
   warns.
2. **A change in `BrightLights/`, `BrightLightsTests/`, `BrightLightsUITests/` or `project.yml`:**
   `BRIGHT_LIGHTS_RUN_APP_TESTS=1 scripts/check-drift.sh` in place of line 1. It removes the app from the iPad
   simulator, then runs both app test targets there. This is the one sanctioned simulator use: tests run and nobody
   looks. While iterating, run the brief's own UI test alone; run line 2 once before marking the PR ready. The
   architect reruns line 2 at the PR head whenever the diff matches it.

The PR body and the DONE-LOG entry name the lines that ran. A UI test the brief names is not line 2: the whole
target runs, because a slice can break a screen its brief never mentions.

## Bright Lights gotchas

- **Every UI-test launch starts from an empty database.** A UI-test launch argument opens a fresh temporary SQLite
  file, so no row from an earlier test or run can change what a test sees. Before 2026-12-20 the seeds wrote into the
  app's own database: a leftover stay made While we're here read "Starts in 9 days", and 200 responsiveness places
  covered a map pin (#206). Line 2 still removes the app first.
- **Every UI test starts in portrait.** `setUp` pins `.portrait`; a test that needs landscape sets it and
  restores portrait in a `defer`. Before 2026-12-20 nothing pinned it, and eight tests that only passed in landscape
  sat red on `main` unnoticed (#206).
- **UI tests run in parallel, one class per area.** Line 2 runs the app tests on three clones of the iPad
  simulator, one class at a time per clone. A new UI test goes in the class for the screen it opens first
  (`StaysUITests`, `PlacesAndListsUITests`, `SettingsUITests` or `CaptureAndResponsivenessUITests`) and
  uses the helpers in `BrightLightsUITestCase`. No test may rely on another having run.

- **The Xcode project is generated from `project.yml` and never committed;** only
  `project.xcworkspace/xcshareddata/swiftpm/Package.resolved` is tracked (jon-platform `docs/ios/drift-control.md`).
  `check-drift.sh` regenerates it. A new `.swift` file is invisible to its target until the project regenerates.
- **Every fixture is invented:** the repo is public.
