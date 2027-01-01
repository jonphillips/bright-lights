# Effort — Risky tests first, and smaller UI-test classes

Status: Ready
Summary: One mistake in one UI test costs a 15 to 20 minute run to find, because `scripts/app-tests` only runs whole classes, and all of an area's tests are in one class. After this PR, `app-tests` runs the risky tests first, the ones that are new, changed or failed last time, and starts the full class only if they pass, so a mistake shows up in a minute or two. It can also run a single test. The two big classes become eight, one per screen, so the Places tests should take 6 to 7 minutes instead of 17. No test changes what it checks, and the app doesn't change.

**Implements:** `docs/verification.md` § The commands, "run the brief's own UI test alone", and § Bright Lights gotchas, "UI tests run in parallel, one class per area".

- [ ] One dispatch, one PR, one commit per item, in this order.

Measured 2026-12-31: `PlacesAndListsUITests` has 32 tests and takes 17 minutes; `StaysUITests` has 32 and takes 16 minutes of test time. Each test takes about 30 seconds,
and each class runs on one simulator clone while the other two sit idle. That night #270's executor ran the whole Places class three times, 53 minutes, to fix one
new test that takes 9 seconds. Running that test alone settled it in under 4. The rule to rerun only what failed was already in two docs, so this PR puts it in the script.

## 1. `app-tests` runs one test

- `scripts/app-tests` takes `Class/testName` as well as `Class`, and passes it on as `-only-testing:BrightLightsUITests/Class/testName`.
- It refuses a name with no matching `func testName(` in `BrightLightsUITests/Class.swift`, as it refuses an unknown class, before it starts `xcodebuild`.
- When every argument is a single test, it leaves out `BrightLightsTests`. With no arguments, with any whole class, or with `--all`, it runs what it runs today.
- `scripts/verify` still passes only whole classes.
- `scripts/tests/verify.sh` covers a single test, an unknown test in a known class, and a class and a single test together. Its `xcodebuild` stub records the
  arguments it gets, and the script stubs `xcrun` too, so no simulator starts.

## 2. Risky tests first

When `app-tests` is given a whole class or `--all`, it first runs the risky tests in those classes on their own, without `BrightLightsTests`. If one fails, it stops there, exits
with that failure, and says the full run didn't start. If they pass, or there are none, it runs what it runs today, those tests included, so `ran --required` still sees a complete run.

- **Failed last time.** Each run that finishes updates a list in the checkout's git directory (`git rev-parse --git-path app-tests-failed`, so it's never committed and each worktree has its
  own): UI tests that failed go on, UI tests that passed come off. Read the results from the run's result bundle, not the log. A run that's killed leaves the list alone. A name that
  no longer exists is dropped.
- **New or changed.** A test whose text, from `func test…` to its closing brace, differs from the merge base with `origin/main`. Match by name across every file in
  `BrightLightsUITests`, so a test that only moved to another class isn't changed. When more than 10 tests are new or changed, leave them out of the first run: the full run is as quick.
- A run given only single tests has no first run.
- `scripts/tests/verify.sh` covers, with the stubs: a new test runs first and its failure stops the full run; a pass goes on to the full run; a failed test runs first next time and comes off
  the list once it passes; a moved, unchanged test isn't risky; eleven changed tests add no first run; no risky tests means one `xcodebuild` call.

## 3. Split the two classes

Each new class is a `final class …: BrightLightsUITestCase` in its own file of the same name. Delete the two old files. Move each test's body unchanged.

| Class | Tests, without the `test` prefix | Test time |
| --- | --- | --- |
| `PlacesUITests` (10) | `PlaceFiltersClearNarrowingChoicesAndKeepKindAndStanding`, `MapGoesToASavedNeighborhoodWhoseOnlyPlaceIsOffTheMap`, `AChipTurnsOffOnlyItsOwnFilter`, `NeighborhoodMenuFiltersPlacesWithoutCountingAsLabels`, `ListFilterSortsAlphabetically`, `ApartmentFilterAndSettings`, `ApartmentFilterAbsentWithoutApartment`, `RefreshReviewNamesThePlaceItLeavesOut`, `PlaceMapPinOpensAndReopensItsCard`, `ShowMyLocationSitsBelowTheMapSearchField` | 4.9 min |
| `PlaceDetailUITests` (8) | `DossierEditOffersStarsByTheWholeListsRatings`, `TryingForTableFromDetailAndFilter`, `PlaceShowsBothTravelTimesFromApartment`, `DossierControlsInPortraitAndSelectionSurvivesRotation`, `FiledPlaceNamesAndDossierOrder`, `MergePlacesAndAddToList`, `DetailNoteSavesAndAppearsOnTheListCard`, `PictureHeaderDoesNotChangeTheNoteRowWidth` | 4.8 min |
| `ListsUITests` (14) | the rest of `PlacesAndListsUITests`, all of which open Lists first | 6.3 min |
| `TripMapUITests` (8) | `VisitPlaceRowHasSeparateDetailsAndPinTargets`, `VisitReservationRowHasSeparateDetailsAndPinTargets`, `TripMapOpensWithItsPlacesInView`, `TripMapDayChipScrollsTheList`, `TripMapDayChipScrollsToADayBelowTheFold`, `ADayTileStillPicksADayAfterTheListHasScrolled`, `ComingBackFromADetailKeepsTheScrolledPlaceAfterADayChip`, `TappingATripMapPinSelectsAndShowsItsRow` | 3.3 min |
| `TripBookingsUITests` (7) | `CancelledBookingIsNamedOnTheTripAndTheStayCard`, `BookingARunPlacesItOnTheSelectedDay`, `MarkBookedBooksTheMatchedListing`, `ReservationFoldsIntoThePinnedRowAndNotThisSplitsIt`, `LoggingAReservationVisitPinsThePlaceAndReadsWent`, `BookedShowWithoutTimeSaysTimeNotStated`, `GotItFromTheStaysPlanShowsBookedOnThatDay` | 3.6 min |
| `TripUITests` (5) | `GettingHomeWithAndWithoutApartment`, `WhileHereShowsAndOpensNextStay`, `LogVisitIsOnTheRowFromTheDayItself`, `ReadFromOffLeavesOneSetupLineAndTheOtherRows`, `WhileHereListsEveryDayWithOptionsLast` | 3.3 min |
| `AllVisitsUITests` (7) | `StaysShowsSummaryAndDayOptions`, `CalendarEventCountsAsBookedWithoutAReaction`, `ADayWithFourThingsNamesThemAllAndIsAsTallAsAnEmptyOne`, `AllVisitsOpensNextTrip`, `MyNewYorkCalendarAppearsBesideSharedEventsOnStay`, `StaysSaysWhenNoWeekStandsOut`, `AddThisStayOpensTheEditorWithTheWeekTentative` | 3.5 min |
| `PossibleBookingsUITests` (5) | `NotThisTimeInPossibleBookingsOffersTryAfterAll`, `AWaitingTryInDeadlinesOffersTheCalendarNotTheAnswers`, `PossibleBookingsListsDeadlinesWithoutStays`, `ArtistPlaysShowOnTheReviewRowAndTheDetail`, `APlaceWhoseBookingIsOpenShowsBookAndItsNameOpensThePlace` | 2.6 min |

- **Helpers.** A private helper that only one new class uses stays private in it. One that two or more use moves to `BrightLightsUITestCase` and stops being private. Don't put
  helpers in a file of their own: `scripts/verify` maps only `*UITests.swift` and the base class to tests, so a change there would run no UI tests.
- **If a test passes alone and fails in the full run,** the three clones are competing for the Mac or the test relies on shared state. Find which before changing it.
  Don't lengthen a wait or skip a test to get past it; if that's the only fix you can see, ask in the PR.

## 4. `docs/verification.md`

- The parallel gotcha names the ten classes and the screen each is for. It says Xcode splits work by class, so a class that passes 5 minutes of test time gets split by screen.
  `ListsUITests` starts above that and is left whole for now.
- § The commands: while iterating, run one test with `scripts/app-tests Class/testName`. A whole-class run tries the risky tests first and stops if
  one fails, so "the full run didn't start" means fix that test, not rerun the class.

**Done when:**

- `git grep -hoE "func test[A-Za-z0-9]+" -- BrightLightsUITests | sort` prints the same list as on `main` (84 names when this was written).
- `git grep -nE "PlacesAndListsUITests|StaysUITests" -- . ':!docs'` prints only the fixture class names in `scripts/tests/verify.sh`, if it still uses them.
- `scripts/tests/verify.sh` passes, and `scripts/verify` is green. It runs every UI-test class, because the base class changes.
- The PR gives the UI tests' wall time from that run, each new class's test time, and how long the first run of risky tests takes.

No device pass: nothing in the app changes.
