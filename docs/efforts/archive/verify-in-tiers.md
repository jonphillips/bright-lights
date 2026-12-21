# Effort — Verify in tiers: `scripts/verify` runs what the slice touched

**Status:** Ready · **Summary:** A new `scripts/verify` replaces verification lines 1 and 2. A slice compiles
everything and runs the app unit tests plus only the UI-test classes its diff touches. `scripts/verify --full` runs
the whole UI-test target and the iOS Release build too, for jon-platform's nightly run on the mini. No app code
changes.

**Implements:** jon-platform [`docs/efforts/archive/verify-in-tiers.md`](https://github.com/jonphillips/jon-platform/blob/main/docs/efforts/archive/verify-in-tiers.md)
D1 and D5, and jon-platform `docs/ios/drift-control.md` § An app's `scripts/verify`. Branch `effort/verify-in-tiers`.
One PR. Queued after [calendar-reservations](calendar-reservations.md).
**Model:** `scripts/check-drift.sh`, new `scripts/verify` and `scripts/app-tests`, and
[`docs/verification.md`](../../verification.md).

## Why

Jon, 2026-12-20: the test suite "is really slowing our turns down." Line 2 took 16 minutes at #215's head, and
every slice ran it at least twice. The UI-test classes ran on three clones: Settings for 349 seconds, Places and
Lists for 324, Capture and Responsiveness for 225, and Stays for 60. The iOS Release build took 3.5 minutes and
the macOS build 1. A slice that touches one screen now runs that screen's class, and the night runs the rest.

## Decisions pinned in this plan

1. **`scripts/check-drift.sh` is the compile-everything tier.** It keeps what it runs today, minus two things:
   the `BRIGHT_LIGHTS_RUN_APP_TESTS` block and the iOS Release build. It still regenerates the project, checks
   the registry and the installer's dry run, runs SwiftLint, both packages' `swift test` and the `check-report`
   fixture, runs `build-for-testing` (with the source-count guards) and builds for macOS, then runs
   `check-handoff`. Its last line names what passed, as now.
2. **`scripts/app-tests` runs the app's tests on the iPad simulator.** `scripts/app-tests` with no arguments runs
   `BrightLightsTests` only. `scripts/app-tests <Class>…` adds those `BrightLightsUITests` classes, using
   `-only-testing`. `scripts/app-tests --all` runs both targets whole. Each run first removes the app from the
   simulator, then runs `xcodebuild test` on three parallel clones of `iPad Pro 13-inch (M5)`, as line 2 does
   today. It refuses a class with no `BrightLightsUITests/<Class>.swift`, naming the class.
3. **`scripts/release-build`** runs the iOS Release build that `check-drift.sh` drops.
4. **`scripts/verify` follows the drift-control contract.** `scripts/verify --list [<base>]` prints one command
   per line, exactly as `quiet-run` records it. Its default base is the merge base with `origin/main`, and it
   counts tracked and untracked working-tree changes. `scripts/verify [<base>]` runs the list through `quiet-run`
   in order and stops at the first failure. The list:
   - always `scripts/check-drift.sh`;
   - when anything under `BrightLights/`, `BrightLightsTests/`, `BrightLightsUITests/` or `project.yml` changed,
     one `scripts/app-tests` line. Its arguments are the UI-test classes whose files changed, sorted and
     space-separated, or `--all` when `BrightLightsUITestCase.swift` or `project.yml` changed. With no UI-test
     file changed, it has no arguments.

   `scripts/verify --full [--list]` ignores the diff and prints or runs `scripts/check-drift.sh`,
   `scripts/app-tests --all` and `scripts/release-build`.
5. **`docs/verification.md` describes the tiers.** "The commands" becomes: run `scripts/verify` before ready, and
   `ran --required` checks the record (closeout runs it). While iterating, run the brief's own UI test alone.
   Name `scripts/verify --full`, which jon-platform's nightly run uses on `main`. Remove "A UI test the brief
   names is not line 2…": the night now catches a screen the brief never mentions, and a brief that changes a
   screen pins a test in that screen's class (jon-platform D5). Add that rule to the gotchas, and say that a
   change to `BrightLightsUITestCase.swift` runs every class. Keep the other gotchas. The PR body and the
   DONE-LOG entry name what ran, from `ran`.

## Tests

`scripts/tests/verify.sh`, bash 3.2-safe like the other scripts. In a fixture git repo with an `origin/main`,
`scripts/verify --list` prints:

- only `scripts/check-drift.sh` for a docs-only change;
- that plus `scripts/app-tests` for a change in `BrightLights/` alone;
- that plus `scripts/app-tests SettingsUITests StaysUITests` when those two classes' files changed, one of them
  untracked;
- `scripts/app-tests --all` when `BrightLightsUITestCase.swift` changed, and again when `project.yml` changed;
- the three `--full` commands for `--full --list`, whatever the diff.

`scripts/app-tests NoSuchUITests` exits nonzero and names the class, without starting `xcodebuild`.

## Done when

`scripts/tests/verify.sh` passes under both bashes. `scripts/verify --full` passes on the branch, which runs
everything today's line 2 runs plus the Release build. `scripts/verify` passes, and `ran --required` lists each
of its commands as passed. Closeout (ADR-0005 D16) owes no device gate.
