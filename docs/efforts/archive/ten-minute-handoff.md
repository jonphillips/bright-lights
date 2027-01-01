# Effort — A ten-minute handoff

Status: Ready
Summary: Checking a change before handing it off takes 20 minutes or more, because `scripts/verify` runs every test in any UI-test class the change touched. After this PR it runs only the UI tests the change added or edited, along with the package tests, app unit tests and builds it runs today, so a handoff takes about 10 minutes. `scripts/app-tests` can also run a single test. The full UI suite runs every night on `main`, as it does now. The app doesn't change.

**Implements:** `docs/verification.md` § The commands, "run the brief's own UI test alone".

- [ ] One dispatch, one PR, one commit per item, in this order.

Measured 2027-01-01 on #270: about 100 of a 112-minute session were test runs. Three runs of the whole Places class, 53 minutes, went on one new test that takes 9 seconds. The trade
is that a UI test the change broke without touching it shows up the next morning, not before the merge.

## 1. `app-tests` runs one test

- `scripts/app-tests` takes `Class/testName` as well as `Class`, and passes it on as `-only-testing:BrightLightsUITests/Class/testName`.
- It refuses a name with no matching `func testName(` in `BrightLightsUITests/Class.swift`, as it refuses an unknown class, before it starts `xcodebuild`.
- When every argument is a single test, it leaves out `BrightLightsTests`. With no arguments, a whole class, or `--all`, it runs what it runs today.

## 2. `verify` runs the tests the change touched

- For a change to the app or its tests, `scripts/verify` runs `scripts/app-tests`, which is the unit tests, as today. Then, in place of whole UI-test classes, it runs
  `scripts/app-tests Class/testName …` with every UI test that's new or edited. With none, it skips that command.
- A test is new or edited when its text, from `func test…` to its closing brace, differs from the merge base. Match by name across every file in `BrightLightsUITests`, so a test that only
  moved isn't edited.
- When `BrightLightsUITestCase.swift` or `project.yml` changes, it adds the first test in each UI-test class, not `--all`: enough to show that the app still launches and the helpers still work.
- `verify --list` prints those commands, so `ran --required` needs no change. `verify --full`, the nightly's, doesn't change.

## 3. Docs

`docs/verification.md` says what `verify` runs now, that the nightly is the only full UI run, and that the executor doesn't run a whole class before handoff. The same goes for the reviewer: `scripts/verify`
at most, never extra UI-test classes (it ran them by hand on #263 and #266). Replace the sentences this changes;
the file ends up no longer than it is today.

**Tests,** in `scripts/tests/verify.sh`, with `xcodebuild` and `xcrun` stubbed so no simulator starts: a single test; an unknown test in a known class; a new test; an edited one; a moved,
unedited one; a deleted one; a changed private helper with no edited test; the base class changed.

**Done when:** `scripts/tests/verify.sh` passes, `scripts/verify` is green, and the PR says how long `scripts/verify` takes with one UI test edited (edit one, time it, put it back).

No device pass: nothing in the app changes.

## Out of scope

- **Splitting the two big UI-test classes.** It made a full class quicker to wait for, and nobody waits for one now.
- **Running the tests that failed last time first.** With single-test runs, rerunning the failed one is a single command.
