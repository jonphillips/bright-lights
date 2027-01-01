# Done Log — completed dispatches

History, newest first. The PR that completes a dispatch adds its entry naming its branch
(jon-platform ADR-0005 D5). No dispatch reads this file.

## 2027-01-01 — Device passes pruned (`plan/smaller-ui-test-classes`)

- **Result:** 23 gates were owed, over the 20 that requires a prune. 20 remain. No feel gate is 21 days old yet: places-dossier and
  near-me lapse on 2027-01-05, settings-panes on 01-06, and when-to-come-next, several-lists and one-review on 01-09.
- **Replaced:** M14, by M15 S1 to S4, which redrew the trip and All Visits. Its one step that still holds, a pin's bar on the iPhone, moved there.
- **Merged:** M15 S1 to S4 into one line, since they need the same build and devices. phone-tabs-and-search into the two M15 lines, by screen.
- **Changed because the app did:** places-dossier loses its filter-framing step, which M15 S5 covers. booked-and-list-names counts booked nights.
- **Setup steps done:** a `cktool` export on 2027-01-01 shows `attendsAt` and `publisherIcon`, with their companion fields, in Production. Build 266 (7800e4f) is on
  TestFlight, and the mini has 1ef2b11. One step replaces them: a build with M15.
- **Verification:** Docs only, nothing to build. No gate was marked passed.

## 2026-12-31 — Booked nights are lit: Places (`m15/s5-booked-nights-are-lit-places`)

- **Result:** Places gets one row of chips, a Filter form, a single-column list beside the map, and the map frames once a picked label's assignments arrive.
- **Verification:** scripts/verify was green on e7977de: app unit tests, all 32 tests in PlacesAndListsUITests, package tests, lint, drift, and the macOS and iOS builds. 44a19f7 then changed only testShowMyLocationSitsBelowTheMapSearchField and its launch-argument setup; that test passed on its own and scripts/check-drift.sh passed again. The full class wasn't rerun. The off-map framing test failed with the fix off, and the location test failed on the old layout (button minY 86, search field maxY 127).
- **Waits:** polls not counted for Sonnet; 112 requests, 13.8M input
- **Owed:** M15 S5's device gate, in [device-passes.md](device-passes.md).

## 2026-12-31 — Booked nights are lit: All Visits and Possible Bookings (`m15/s3-booked-nights-are-lit-all-visits`)

- **Result:** All Visits shows each stay as its own card, with one row of equal-height days listing everything scheduled, booked evenings lit and a count of booked nights. Possible Bookings is three groups, Open now, Opening and Closing, each row led by a date tile with one control; Show everything and Passed are in the toolbar menu. WhatsOnScreen moved to its own file. No schema change.
- **Verification:** Ran against ec5032d (pushed to origin/m15/s3-booked-nights-are-lit-all-visits). Passed: scripts/app-tests StaysUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Waits:** no Codex transcript for this branch
- **Owed:** M15 S3, M15 S4's device gate, in [device-passes.md](device-passes.md).

## 2026-12-31 — Booked nights are lit: the look and the trip (`m15/s1-booked-nights-are-lit-the-look-a`)

- **Result:** Night blue is the accent, orange is gone, and the sidebar is grouped. The trip has a night-sky card whose day tiles are lit on booked nights and pick the day, a list left of the map with times in a column, and night blue pins that name their weekday.
- **Verification:** Ran against 3d1a82b (pushed to origin/m15/s1-booked-nights-are-lit-the-look-a). Passed: scripts/app-tests --all; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Waits:** no Codex transcript for this branch
- **Owed:** M15 S1, M15 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-31 — Taps that answer at once (`effort/quick-taps`)

- **Result:** Start narrowed queries empty, reuse booking and artist projections, index artist plays, and refresh Places sharing when households change.
- **Verification:** Ran against 099aa99 (pushed to origin/effort/quick-taps). Passed: scripts/app-tests StaysUITests PlacesAndListsUITests CaptureAndResponsivenessUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/app-tests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. The three requested UI classes passed through scripts/app-tests. Both final git grep checks returned no matches. No device pass is owed.
- **Waits:** 14 polls (0 short), 1.5M of 8.2M input

## 2026-12-31 — Device passes pruned (`plan/quick-taps`)

- **Result:** 22 gates were owed, over the 20 that requires a prune. 20 remain. No feel gate is 21 days old yet: the oldest,
  places-dossier and near-me, landed 2026-12-15 and lapse 2027-01-05. Two pairs became one line each, since both halves are on the same screens and
  need the same build: booked-and-list-names S1 and S2, and lists-gallery S1 and S2. No step was dropped. The setup steps now
  name the two fields to deploy, and the mini and TestFlight builds as they are.
- **Verification:** Docs only, nothing to build. Nothing was marked passed.

## 2026-12-30 — The Lists page, redesigned (`effort/lists-gallery-s2`)

- **Result:** Added synced publisher icons to list cards and list pages, with bounded site-icon capture and reuse across a host.
- **Verification:** Ran against 9a05bf4 (pushed to origin/effort/lists-gallery-s2). Passed: scripts/app-tests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Package tests, lint, drift checks and app tests passed. Pre-review findings addressed and verification rerun.
- **Waits:** 5 polls (0 short), 0.4M of 3.1M input
- **Owed:** lists-gallery S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-30 — The Lists page, redesigned (`effort/lists-gallery`)

- **Result:** S1: unified list and lens cards with joined 3:2 mosaics, aligned titles and scores, and grouped accessibility labels.
- **Verification:** Ran against f0c71c1 (pushed to origin/effort/lists-gallery). Passed: scripts/verify; scripts/app-tests PlacesAndListsUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Waits:** 21 polls (0 short), 1.7M of 6.5M input
- **Owed:** lists-gallery's device gate, in [device-passes.md](device-passes.md).

## 2026-12-30 — Which night we’re going (`effort/booked-and-list-names-s2`)

- **Result:** Runs can remember the night we booked or went, and chat can find shows by title or performer.
- **Verification:** Ran against e0ed382 (pushed to origin/effort/booked-and-list-names-s2). Passed: scripts/app-tests StaysUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/StaysUITests/testBookingARunPlacesItOnTheSelectedDay. Failed: none. scripts/verify passed: 91 simulator tests, package checks, lint and builds. One existing known issue.
- **Waits:** 21 polls (0 short), 2.9M of 13.6M input
- **Owed:** booked-and-list-names S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-30 — What's booked, and our names on lists (`effort/booked-and-list-names-s1`)

- **Result:** Renamed and reordered the visit screens, counted calendar and table bookings in stay summaries, and showed place names with editable list ratings and iPad column titles.
- **Verification:** Ran against 49b2dce (pushed to origin/effort/booked-and-list-names-s1). Passed: scripts/app-tests --all; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Waits:** 82 polls (1 short), 13.0M of 33.1M input
- **Owed:** booked-and-list-names S1's device gate, in [device-passes.md](device-passes.md).

## 2026-12-30 — Device passes: crowd-lists, and part of lists (`plan/booked-and-list-names`)

- **Passed by Jon, on the iPad:** **crowd-lists**. The r/FoodNYC thread is in Lists with 139 places, its mention counts, dishes and map.
- **Partly passed:** **lists**. Michelin holds both pages (71 restaurants), and Same place as… joined its Arthur to ours. Wendy's
  phone, the Eater, Infatuation and Times steps are still owed. The ★ step couldn't be done, because the keyboard has no ★, so
  it moves to booked-and-list-names' gate.
- **Found:** a list row keeps the printed name after a join, a long list title runs over the map, and Coming up leaves out what's
  booked on the calendar. All three are in [booked-and-list-names](efforts/archive/booked-and-list-names.md).

## 2026-12-29 — A show with no stated time says so (`effort/time-not-stated-s1`)

- **Result:** Date-only shows stay visible through their New York day and show that the time is not stated. Known times survive incomplete captures, and matching capture twins merge.
- **Verification:** Ran against e6feb0a (pushed to origin/effort/time-not-stated-s1). Passed: scripts/app-tests StaysUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Package tests, lint, iOS and macOS builds, and the StaysUITests simulator suite passed.
- **Waits:** 11 polls (0 short), 1.1M of 6.9M input

## 2026-12-29 — Sources keep their shows (`effort/sources-keep-their-shows-s2`)

- **Result:** Kings Theatre reads ATG calendar cards and event page times, preserving listing identities, reactions and run dates. Calendar parsing and URL aliases retain complete checks and confirmed rows.
- **Verification:** Ran against e51c0a3 (pushed to origin/effort/sources-keep-their-shows-s2). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; swift test --package-path BrightLightsLibrary --filter ATGLiveProbeTests; swift test --package-path BrightLightsLibrary --filter ATGExtractionTests|EventPageCheckingTests. Failed: none. The opt-in ATG live probe passed. One existing known issue remains in the package suite.
- **Waits:** 18 polls (0 short), 1.9M of 10.4M input

## 2026-12-29 — Sources keep their shows: reconciliation and Brooklyn Steel (`effort/sources-keep-their-shows-s1`)

- **Result:** Preserve decisions and listing identity across feed and browser captures, guard mass missing marks, and read Brooklyn Steel’s full feed. Improve Union Hall scrolling and check reports.
- **Verification:** Ran against b172806 (pushed to origin/effort/sources-keep-their-shows-s1). Passed: swift test --package-path BrightLightsLibrary --skip-update --filter equivalentPercentEscapesMatch|encodedFragmentSeparatorsRemainDistinct|differentURLFragmentsDoNotJoin|sameEventFragmentMatchesDespiteStrippedStableKey; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Package regression tests and report fixture passed; one existing known issue in schema tests.
- **Waits:** 14 polls (0 short), 1.6M of 10.5M input

## 2026-12-29 — Device passes pruned (`plan/sources-keep-their-shows`)

- **Result:** 23 gates were owed, over the 20 that requires a prune. 19 remain. No feel gate is 21 days old yet:
  places-dossier and near-me lapse on 2027-01-05, settings-panes on 01-06, and when-to-come-next, several-lists and
  one-review on 01-09.
- **Merged:** looking-counts, rounds-dont-wait and union-hall into **capture-sitting**; trip-map-labels into **M14**;
  coming-up-once into **try-for-a-table**.
- **Changed because the app did:** try-for-a-table expected a second Coming up row for a later stay. Since #251 a
  restaurant shows once, so the step now expects the second calendar event alone.
- **Passed from the record, by the architect:** union-hall's mini half. The 2026-12-29 check found 78 shows with no pages
  left over and no failure, and the snapshot has Union Hall shows into April.
- **Covered by a test:** coming-up-once's Not this time step, by `testNotThisTimeInComingUpOffersTryAfterAll`.
- **Setup steps done:** **schema-deploy**: `scripts/testflight` exports Production and stops unless it holds every field in
  `cloudkit-expected-fields.txt`, and builds 235 to 253 shipped with try-for-a-table's fields in that file.
  **mcp-helper**: installed on the mini 2026-12-28, after the refresh tools merged, so no chat gate waits for it.

## 2026-12-29 — My New York calendar (`effort/coming-up-and-my-calendar-s2`)

- **Result:** Read a second device-local calendar for stay plans and offers, keeping trips and home commitments on the shared calendar.
- **Verification:** Ran against 6c5e0d9 (pushed to origin/effort/coming-up-and-my-calendar-s2). Passed: scripts/app-tests SettingsUITests StaysUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Waits:** 10 polls (0 short), 0.8M of 3.4M input
- **Owed:** coming-up-and-my-calendar S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-28 — Coming up says each restaurant once (`effort/coming-up-and-my-calendar`)

- **Result:** Coming up shows one waiting opening per restaurant, visible table answers and calendar editing with matching marks. Release times advance the rows.
- **Verification:** Ran against 9d9a185 (pushed to origin/effort/coming-up-and-my-calendar). Passed: scripts/app-tests StaysUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Waits:** 11 polls (0 short), 0.9M of 5.2M input
- **Owed:** coming-up-and-my-calendar's device gate, in [device-passes.md](device-passes.md).

## 2026-12-28 — Rounds don't wait, and deleting a page doesn't crash (`effort/rounds-dont-wait`)

- **Result:** Capture page edits read and write the current list synchronously. Browser reads continue across navigation, coalesce requests, and reuse results for 30 minutes.
- **Verification:** Ran against 66eb999 (pushed to origin/effort/rounds-dont-wait). Passed: scripts/app-tests CaptureAndResponsivenessUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Waits:** 16 polls (0 short), 1.6M of 8.5M input
- **Owed:** rounds-dont-wait's device gate, in [device-passes.md](device-passes.md).

## 2026-12-27 — Merges keep everything on your other devices (`effort/merges-reach-other-devices`)

- **Result:** Added replay tests for source and household merges, checking surviving parents and references on the receiving database. Corrected suggested stays to depart on the last day of all-day events.
- **Verification:** Ran against cbc46a9 (pushed to origin/effort/merges-reach-other-devices). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Waits:** 5 polls (0 short), 0.2M of 1.2M input

## 2026-12-26 — Kinds, facts and sources put right (`effort/kinds-facts-and-sources`)

- **Result:** Added a Settings review for places saved as Other. Synced facts retain their sourced values, and duplicate sources preserve start pages, capture pages and flags.
- **Verification:** Ran against 2339911 (pushed to origin/effort/kinds-facts-and-sources). Passed: scripts/app-tests SettingsUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Repository verification passed, including package tests, lint, app builds and Settings UI tests.
- **Waits:** 13 polls (0 short), 1.4M of 9.5M input
- **Owed:** kinds-facts-and-sources's device gate, in [device-passes.md](device-passes.md).

## 2026-12-26 — Sources read right (`effort/sources-read-right`)

- **Result:** Late shows and event text now read correctly while preserving listing keys. Syncing launches defer registry writes until after the first fetch.
- **Verification:** Ran against 7c91909 (pushed to origin/effort/sources-read-right). Passed: scripts/app-tests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. scripts/verify passed, including app unit tests and platform builds. Regression tests cover the source and launch cases.
- **Waits:** 9 polls (0 short), 0.6M of 3.2M input

## 2026-12-25 — Merges and saves keep everything (`effort/places-keep-everything`)

- **Result:** Merged facts with their sources, preserved list and saved-place identity, saved booking edits against current facts, and moved household lenses.
- **Verification:** Ran against fb06909 (pushed to origin/effort/places-keep-everything). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Full scripts/verify passed. Schema tests include one existing known issue. Pre-review findings addressed.
- **Waits:** 7 polls (0 short), 0.6M of 4.0M input

## 2026-12-25 — The trip tells the truth (`effort/trip-tells-the-truth`)

- **Result:** Fixed eight trip regressions in booking badges, moved-stay alerts, recaps, Went shows, calendar matching, runs, stay cards and moving unvisited places.
- **Verification:** Ran against 449a2fc (pushed to origin/effort/trip-tells-the-truth). Passed: scripts/app-tests StaysUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Package tests and seeded iPad simulator UI checks passed.
- **Waits:** 10 polls (0 short), 1.1M of 6.9M input

## 2026-12-24 — Chat imports and refreshes land right (`effort/chat-imports-land-right`)

- **Result:** Five bugs from docs/bugs.md: a chat import keeps the Apple Maps kind and honors Been on a place we already have; a refresh set skips places that no longer match and names them; declining hours declines those hours only; Accept counts a declined line turned back on.
- **Verification:** Ran against f89045d (pushed to origin/effort/chat-imports-land-right). Passed: scripts/app-tests PlacesAndListsUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Waits:** no Codex transcript for this branch

## 2026-12-24 — One bar on the iPhone, a search box in Places, and visit rows you can tap (`effort/phone-tabs-and-search`)

- **Result:** The iPhone uses four primary tabs and a More stack, Places searches all saved household places, and visit rows separate pin selection from details.
- **Verification:** Ran against e12d71d (pushed to origin/effort/phone-tabs-and-search). Passed: scripts/app-tests --all; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,name=iPad Pro 13-inch (M5) -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/StaysUITests/testVisitPlaceRowHasSeparateDetailsAndPinTargets -only-testing:BrightLightsUITest. Failed: none. 115 UI tests passed; package tests, builds, lint and drift checks passed. Both visit target tests reached the info tap on main and failed pin selection.
- **Waits:** 27 polls (0 short), 3.5M of 21.8M input
- **Owed:** phone-tabs-and-search, one PR's device gate, in [device-passes.md](device-passes.md).

## 2026-12-24 — Jon passes calendar, share-extension and capture-pages (`plan/phone-tabs-and-search`)

- **Result:** All three passed on Jon's devices, and their lines are gone. The calendar pass came after Jon turned Booking reminders on; with them off, a rule and a pin had put nothing on the calendar, as designed. refresh-from-chat's two lines become one that keeps both slices' steps. 22 owed lines to 18. What Jon found in the same sitting is the `phone-tabs-and-search` brief.

## 2026-12-24 — Refresh from chat · S2, What was looked for (`effort/refresh-from-chat-s2`)

- **Result:** Record lookup dates per field, keep unanswered fields due, and show notes and empty findings separately in review.
- **Verification:** Ran against 0a44540 (pushed to origin/effort/refresh-from-chat-s2). Passed: scripts/app-tests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Repository gate passed, including package tests, lint, simulator tests and app builds. Device checks remain owed.
- **Waits:** 12 polls (0 short), 1.4M of 11.3M input
- **Owed:** refresh-from-chat, S2 only, one PR's device gate, in [device-passes.md](device-passes.md).

## 2026-12-23 — Refresh from chat · S1, right the first time (`effort/refresh-from-chat-s1`)

- **Result:** Staging now reports unknown keys directly from its JSON schema, and an open review retains its source text so accepting a replaced file always creates an undo receipt. Dismissing a file another device already claimed is treated as success.
- **Verification:** Ran against cd33327 (NOT pushed: origin/effort/refresh-from-chat-s1 is at eafd23b). Passed: scripts/verify; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** refresh-from-chat, S1 only, one PR's device gate, in [device-passes.md](device-passes.md).

## 2026-12-23 — A map opens on its places (`effort/map-opens-on-its-places`)

- **Result:** List and trip maps fit their places to the visible map size and retain user-controlled framing.
- **Verification:** Ran against 26e576f (pushed to origin/effort/map-opens-on-its-places). Passed: scripts/verify; scripts/app-tests PlacesAndListsUITests StaysUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. The list opening test was red on main per the architect; the isolated two-pin trip opening test passed on main.

## 2026-12-23 — Try for a table · S2, openings, Got it, Not this time (`effort/try-for-a-table-s2`)

- **Result:** Every upcoming stay now shows when booking opens for each restaurant being tried for: in Coming up, in the stay's plan, and as one calendar event for the first night. Got it records the night and Not this time skips the stay; both can be undone. No schema change; S1's Production deploy is still owed.
- **Verification:** Ran against 5d752c0 (pushed to origin/effort/try-for-a-table-s2). Passed: scripts/verify; scripts/app-tests StaysUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. The new UI test, testGotItFromTheStaysPlanShowsBookedOnThatDay, ran and passed in StaysUITests.
- **Owed:** try-for-a-table, S2 only, one PR's device gate, in [device-passes.md](device-passes.md).

## 2026-12-23 — Try for a table · S1, the switch (`effort/try-for-a-table-s1`)

- **Result:** A food or drink place can be marked Try for a table from its detail or row menu, filtered to in Places, and put first in the refresh queue while it has no booking rule. Adds `places.triesForTableSince`, the synced `tableOutcomes` table and `TableOperations` for S2; the Production schema deploy is owed.
- **Verification:** Ran against ee2bba5 (pushed to origin/effort/try-for-a-table-s1). Passed: scripts/verify; scripts/app-tests --all; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** try-for-a-table S1's device gate, in [device-passes.md](device-passes.md).

## 2026-12-22 — Two found bugs fixed, and the tab says which visit it shows (`effort/found-bugs-and-visit-title`)

- **Result:** A day chip scrolls its day to the top, including a short last day below the fold. find_places takes several_lists. The trip tab reads Current visit or Next visit. M14 lost its chip-scroll steps; several-lists stays whole because its map check found the list-map-first-frame bug, recorded in bugs.md.
- **Verification:** Ran against 66b7ba4 (pushed to origin/effort/found-bugs-and-visit-title). Passed: scripts/verify; scripts/app-tests PlacesAndListsUITests StaysUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/StaysUITests/testTripMapDayChipScrollsToADayBelowTheFold. Failed: none. The chip test and the several-lists tool test failed before their fixes. Pre-review findings are answered in the PR.

## 2026-12-22 — The calendar sitting absorbs its pickers and reservations (`plan/found-bugs-and-visit-title`)

- **Result:** Architect prune, 22 owed lines to 20. The calendar line drops the claims #224 covered with tests ((a)–(c)'s one-device halves, (e)–(g)), drops (d), which describes the Put-on-day offer ADR-0019 Amendment 2 replaced with Log visit, and drops (h), which `found-bugs-and-visit-title` D4 tests under its right setting (Read from). calendar-pickers and calendar-reservations fold into it, since they need the same real calendars in the same sitting.

## 2026-12-22 — Stays, calendar and capture steps move from device passes to tests (`effort/gates-to-tests`)

- **Result:** Shortened six sittings whose listed claims are all covered. when-to-come-next: NextStayWindowsTests, StayCalendarSuggestionsTests, StaysUITests. artist-plays: StaysUITests, ArtistPlaysTests. one-review: CaptureAndResponsivenessUITests, ReviewProjectionTests. looking-counts: CaptureAndResponsivenessUITests. calendar-pickers: SettingsUITests. calendar-reservations: StaysUITests, StayCalendarProjectionTests, StayGlanceTests. calendar and M14 keep their lines: two calendar claims describe behaviour the app no longer has, a trip day chip doesn't scroll to a day below the fold, and M14's two-line cap needs app code to assert (findings in the PR).
- **Verification:** Ran against 6790e18 (pushed to origin/effort/gates-to-tests). Passed: scripts/verify; scripts/app-tests CaptureAndResponsivenessUITests SettingsUITests StaysUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; scripts/app-tests StaysUITests CaptureAndResponsivenessUITests. Failed: none.

## 2026-12-22 — Places, lists and chat steps move from device passes to tests (`effort/gates-to-tests`)

- **Result:** Shortened five sittings whose listed claims are all covered. chat-sitting: PlaceStagingOperationsTests, ChatReviewRequestTests, PlaceRefreshReviewModelTests. crowd-lists: StagedPlaceMatchingTests, IncomingPlacesTests, PlaceFilterTests, SchemaTests. lists: SchemaTests, ListPageModelTests, ListPageTests, ListsModelTests, PlaceMergeTests. places-dossier: PlacesAndListsUITests, NameOrderProjectionTests, CaptureAndResponsivenessUITests. getting-home: GettingHomeTests, StaysUITests, PlacesAndListsUITests. several-lists and the-apartment keep their lines; several-lists (d) is a finding in the PR.
- **Verification:** Ran against 224feac (pushed to origin/effort/gates-to-tests). Passed: scripts/verify; scripts/app-tests CaptureAndResponsivenessUITests PlacesAndListsUITests StaysUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; scripts/app-tests CaptureAndResponsivenessUITests. Failed: none. The package suite reports one known issue. One earlier CaptureAndResponsivenessUITests run failed when the app did not launch in the simulator; the rerun passed.

## 2026-12-21 — Getting home (`effort/getting-home`)

- **Result:** Added public venue locations and Apple Maps walking and transit estimates for trip listings and places.
- **Verification:** Ran against 5e37df7 (pushed to origin/effort/getting-home). Passed: scripts/app-tests StaysUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,name=iPad Pro 13-inch (M5) -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/StaysUITests/testGettingHomeWithAndWithoutApartment. Failed: none.
- **Owed:** getting-home's device gate, in [device-passes.md](device-passes.md).

## 2026-12-21 — The trip's pins say their day and their name (`effort/trip-map-labels`)

- **Result:** Trip map pins show place names and New York weekdays, and day chips show matching colors.
- **Verification:** Ran against b6dd011 (pushed to origin/effort/trip-map-labels). Passed: scripts/verify; scripts/app-tests StaysUITests; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3 -only-testing:BrightLightsTests -only-testing:Bright; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. The trip-map UI test and package weekday projection tests passed.
- **Owed:** trip-map-labels's device gate, in [device-passes.md](device-passes.md).

## 2026-12-21 — Verify in tiers (`effort/verify-in-tiers`)

- **Result:** Split slice verification from the full nightly app tests and iOS Release build; companion to jon-platform #369.
- **Verification:** Ran against 355a5f4 (pushed to origin/effort/verify-in-tiers). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; scripts/release-build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; scripts/app-tests --all; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3. Failed: none. Both Bash fixture runs passed; scripts/verify --full and scripts/verify passed; ran --required passed.

## 2026-12-21 — A reservation is one row, and it can log the visit (`effort/calendar-reservations`)

- **Result:** Calendar reservations fold into pinned places and booked listings; saved places can log a visit, and unknown venues can be added. Matching uses ordered name, address, and coordinate tiers, including the architect-approved reverse venue match.
- **Verification:** Ran against 9b529b4 (pushed to origin/effort/calendar-reservations). Passed: env BRIGHT_LIGHTS_RUN_APP_TESTS=1 scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild test-without-building -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; swift test --package-path BrightLightsLibrary --filter StayCalendarProjectionTests. Failed: none. Verification line 2 passed, including the full app and UI tests, iOS Release and macOS builds; the library suite reports one existing known issue.
- **Owed:** calendar-reservations's device gate, in [device-passes.md](device-passes.md).

## 2026-12-20 — The calendar pickers list the calendars (`effort/calendar-pickers`)

- **Result:** Calendar pickers present their sorted choices and show the selected name after launch; invented calendar UI tests cover both pickers.
- **Verification:** Ran against a61990b (pushed to origin/effort/calendar-pickers). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild test-without-building -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,name=iPad Pro 13-inch (M5) -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/SettingsUITests/testBookingCalendarPickerListsWritableCalendars -only-testing:BrightLightsUITe. Failed: none. Verification lines 1 and 2 passed; both picker UI tests reproduced empty sheets before the fix and passed afterward.
- **Owed:** calendar-pickers's device gate, in [device-passes.md](device-passes.md).

## 2026-12-20 — Faster UI tests (`effort/faster-ui-tests`)

- **Result:** Split 36 UI tests into four area classes with shared fixtures, shortened the crash regression to two trips per path, and run app tests on three simulator workers.
- **Verification:** Ran against e392fbe (pushed to origin/effort/faster-ui-tests). Passed: xcodebuild test-without-building -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled NO -only-testing:BrightLightsUITests/SettingsUITests/testLeavingNewAndLi; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild test-without-building -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled YES -parallel-testing-worker-count 3; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Line 2 passed twice at the pushed head in 11m 31s and 11m 33s; the standalone crash-loop test passed. No device gate.

## 2026-12-20 — The apartment (`effort/the-apartment`)

- **Result:** Households can choose a synced apartment, see its house marker on Places and trip maps, and filter nearby places by distance.
- **Verification:** Ran against 56b9c53 (pushed to origin/effort/the-apartment). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild test-without-building -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Full app run: 50 app tests and 36 UI tests passed; the Development schema proposal validated.
- **Schema:** the architect imported the six `households` apartment fields into CloudKit Development on 2026-12-20, from a fresh export plus the six. Development matched the proposal apart from CloudKit's field order, and Production was unchanged. Jon deployed them to Production the same day, and a Production export then matched Development.
- **Owed:** the-apartment's device gate, in [device-passes.md](device-passes.md).

## 2026-12-20 — Looking counts (`effort/looking-counts`)

- **Result:** Mark due manual sources checked when leaving them in a round, offer single-page Capture beside MultiCapture, and preserve artist-only listings and empty-capture warnings.
- **Verification:** Ran against 444cece (pushed to origin/effort/looking-counts). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild test-without-building -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Full verification line 2 passed, including 34 UI tests and the iOS Release and macOS builds; one package suite reports a known issue.
- **Owed:** looking-counts's device gate, in [device-passes.md](device-passes.md).

## 2026-12-20 — Device passes pruned (`plan/device-pass-prune`)

- **Result:** 21 gates were owed, over the 20 that requires a prune (jon-platform agent-collaboration.md § Keeping
  the list short). 16 remain. No feel gate was 21 days old (the oldest, places-dossier, landed 2026-12-15), so none
  lapsed, and no merged slice replaced an owed gate's surface.
- **Merged, no step dropped:** M10 S3 into **chat-sitting**; M10 S4, M11 S2 and M11 S3 into **calendar**; M13 S1
  and background-matching into **crowd-lists**; app-tests-run into **places-dossier**.
- **Setup steps done:** **deploy**: a `cktool` export of both environments on 2026-12-20 shows
  placeListEntries.mentions, placeLists.coverage, placeListEntries.pageURL and artistPlays in Production.
  **artist-plays setup**: Vinyl Fever wrote `artist-plays.json` on 2026-12-20, and that night's check report reads
  "Vinyl Fever: 16 artists matched, from Dec 20".
- **Held:** a TestFlight build from current main, since build 202 (2fad581) predates M14 and app-tests-run.
- **Marks moved:** each `(risk)` or `(feel)` now follows the bold label, the form agent-collaboration.md documents.
  Inside the bold, `check-handoff`'s lapse check never saw a Bright Lights feel gate. Its clock reads this PR's date, so
  lapse each feel gate by its landing date instead: places-dossier and near-me 12-15, settings-panes 12-16,
  when-to-come-next, several-lists and one-review 12-19, M14 12-19, app-tests-run's steps 12-20.

## 2026-12-20 — The app tests run (`effort/app-tests-run`)

- **Result:** The verification script runs both app test targets on a clean iPad simulator when requested; dossier layout, isolated UI-test databases, and test driving make the previously red cases pass.
- **Verification:** Ran against pushed code commit `92110bf`: `BRIGHT_LIGHTS_RUN_APP_TESTS=1 scripts/check-drift.sh` passed twice, each with 50 BrightLightsTests and 34 BrightLightsUITests; `scripts/check-drift.sh` passed and printed the compiled-and-linked, not-run notice. The focused eight UI tests passed.
- **Owed:** app-tests-run's device gate, in [device-passes.md](device-passes.md).

## 2026-12-20 — M14 S4: Stays is the season (`m14/s4-stays-is-the-season`)

- **Result:** Stays cards summarize each stay and show prioritized anchors and option counts in compact day boxes.
- **Verification:** Ran against 61cbe46 (pushed to origin/m14/s4-stays-is-the-season). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -derivedDataPath /private/tmp/bright-lights-s4-ui -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testStays; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. scripts/check-drift.sh passed; the new Stays summary and day-options UI test passed on the iPad simulator. Pre-review findings were fixed and verification reran.
- **Owed:** M14 S4's device gate, in [device-passes.md](device-passes.md).

## 2026-12-19 — M14 · S3: Coming up is the to-do (`m14/s3-coming-up-is-the-to-do`)

- **Result:** Coming up keeps deadlines and weekly browsing, and links upcoming stays to their trips with option counts.
- **Verification:** Ran against 5bfc608 (pushed to origin/m14/s3-coming-up-is-the-to-do). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testComingUpOpensNextTrip -only-testing:BrightLightsUITests; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. scripts/check-drift.sh passed; all three affected iPad navigation tests passed.
- **Owed:** M14 S3's device gate, in [device-passes.md](device-passes.md).

## 2026-12-19 — M14 · S2: The trip’s map (`m14/s2-the-trip-s-map`)

- **Result:** The stay plan has a day-colored map, linked map and list selection, and an iPhone map toggle. Calendar matches share their planned place pin.
- **Verification:** Ran against 26a2776 (pushed to origin/m14/s2-the-trip-s-map). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testTripMapDayChipScrollsTheList test; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. scripts/check-drift.sh passed, including library and MCP tests, lint, iOS test and Release builds, and the Mac build; the new iPad simulator UI test passed.
- **Owed:** M14 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-19 — M14 · S1: The trip is the plan (`m14/s1-the-trip-is-the-plan-a`)

- **Result:** While we’re here and Stays open the same stay plan, with picked options by day, running shows, and the tentative extra day.
- **Verification:** Ran against 5c49a85 (pushed to origin/m14/s1-the-trip-is-the-plan-a). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testWhileHereShowsAndOpensNextStay. Failed: none. The iPad navigation test and projection cases passed.
- **Owed:** M14 S1's device gate, in [device-passes.md](device-passes.md).

## 2026-12-19 — Device passes pruned, M14 planned (`plan/trip-season`)

- **Result:** 29 gates were owed, over the 20 that requires a prune (jon-platform agent-collaboration.md § Keeping
  the list short). 19 remain.
- **Passed:** next-stay, from Jon's screenshots on 2026-12-19: the header read "Jan 3–8? · Starts in 15 days" and
  the days' calendar events matched that stay's boxes on Stays. M14 S1 replaces that header's link.
  stays-at-a-glance on the iPad, from the same screenshots: the boxes held real events, and the tennis camp and Vail
  trips showed between stays. M14 S4's gate carries its iPhone half.
- **Lapsed:** M3 S3, a feel gate owed since 2026-11-24. Daily use covers it, and Jon reports suggestions that look
  wrong.
- **Merged, no step dropped:** list-ratings, list-text-and-link, list-pages and List cleanup into **lists**;
  names-and-the-dossier into **places-dossier**; M11 S1 into **M10 S4**; M12 S1 and M12 S2 into
  **when-to-come-next**; mini-reads-calendar into **union-hall**.

## 2026-12-19 — While we're here shows the next stay (`effort/next-stay-a`)

- **Result:** Between stays, While we're here shows the next stay's days, calendar events, and arrival countdown with links to its plan. The current stay also shows calendar events on every displayed day.
- **Verification:** Ran against bcbc2dc (pushed to origin/effort/next-stay-a). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testWhileHereShowsAndOpensNextStay test; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build. Failed: none. The focused iPad navigation test passed. The library suite reports one known issue.
- **Owed:** next-stay's device gate, in [device-passes.md](device-passes.md).

## 2026-12-19 — One review, and a round that walks (`effort/one-review`)

- **Result:** Events to Review now screens all sources together in stay sections, and Capture walks each due source once with Next. The iPad source panel sits alongside the browser so the summary remains actionable in portrait.
- **Verification:** Ran against 29e9683 (pushed to origin/effort/one-review). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled NO -only-testing:BrightLightsTests test; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled NO -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testCaptureReviewAllOpensOneSc. Failed: none. 50 app unit tests and four focused iPad UI tests passed. The library suite reports one known issue. Existing handoff-document warnings remain.
- **Owed:** one-review's device gate, in [device-passes.md](device-passes.md).

## 2026-12-19 — On several lists (`effort/several-lists`)

- **Result:** Added the ranked tally of places on multiple current lists, its gallery and detail views, and the chat position.
- **Verification:** Ran against b8072ce (pushed to origin/effort/several-lists). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -skipMacroValidation -parallel-testing-enabled NO -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testSeveralListsIsFirstAndNamesEachMembership -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testOneGalleryTapOpensOnlyTheSelectedList test. Failed: none. Two focused iPad navigation UI tests passed. BrightLightsLibrary passed with one known issue, and all 16 BrightLightsMCP tests passed.
- **Owed:** several-lists's device gate, in [device-passes.md](device-passes.md).

## 2026-12-19 — Device passes pruned (`plan/one-review`)

- **Result:** 29 gates were owed, over the 20 that requires a prune (jon-platform agent-collaboration.md § Keeping
  the list short). Every gate is marked risk or feel. No feel gate is 21 days old yet, so none lapsed.
- **Retired:** every-source and stays-in-view, both feel gates on Capture's list and Events to Review's per-source
  screens, which [one-review](efforts/archive/one-review.md) redesigns. Its gate covers the same surfaces. one-install and
  mcp-helper became one **install** setup step.
- **Moved to setup:** the CloudKit deploys and installs that opened M13 S1, list-pages, background-matching and
  artist-plays. The checks that read a file or the mini's check output (get_vocabulary, artist-plays.json, the
  matched count) are the architect's.

## 2026-12-18 — Artists Jon plays, on a listing (`effort/artist-plays`)

- **Result:** The Mac matches Vinyl Fever’s artist export to upcoming listings and syncs the matched keys. Screening, details, ordering, prompts, and check reports use the evidence.
- **Verification:** Ran against 39108fd (pushed to origin/effort/artist-plays). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=9B71339E-7504-418E-918D-7E70412CA9FD -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled NO -only-testing:BrightLightsTests/ArtistPlaysCheckerTests -only-testing:BrightLightsTests/Che. Failed: none.
- **Owed:** artist-plays's device gate, in [device-passes.md](device-passes.md).

## 2026-12-17 — The Stays screen at a glance (`effort/stays-at-a-glance`)

- **Result:** Upcoming and current stays show day boxes drawn from the stay plan, with multi-day trips between stays shown in date order. Calendar reads extend through the last stay.
- **Verification:** Ran against 4495269 (pushed to origin/effort/stays-at-a-glance). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; swift test --package-path BrightLightsLibrary --filter StayGlanceTests|AwayTripsTests|StayWindowsTests. Failed: none. The full scripts/check-drift.sh gate passed. The existing SchemaTests known issue and vendored SQLiteData deprecation warnings remain.
- **Owed:** stays-at-a-glance's device gate, in [device-passes.md](device-passes.md).

## 2026-12-17 — Every source in Capture (`effort/every-source`)

- **Result:** Capture now groups all active sources by checking state and shows the mini heartbeat. Capture and Settings share source status and upcoming listing facts, including counts for the current or next stay.
- **Verification:** Ran against 8672bac (pushed to origin/effort/every-source). Passed: git commit -m Make Capture UI rows identifiable and test pane scrolling; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled NO -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testCaptureAndSettingsDescribe; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Two targeted iPad simulator UI tests passed. The library suite reports one existing known issue.
- **Owed:** every-source's device gate, in [device-passes.md](device-passes.md).

## 2026-12-17 — Stay windows in screening (`effort/stays-in-view`)

- **Result:** Events to Review, Capture and source screening now show the stay ribbon. Listing tags and Coming up share New York stay windows and titles.
- **Verification:** Ran against bce12c1 (pushed to origin/effort/stays-in-view). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; swift test --package-path BrightLightsLibrary --filter StayWindowsTests. Failed: none. The schema suite reports one existing known issue. The drift gate reported an existing documentation-length warning.
- **Owed:** stays-in-view's device gate, in [device-passes.md](device-passes.md).

## 2026-12-16 — The app says the mini reads Union Hall, then Settings in panes (`effort/mini-reads-calendar`)

- **Result:** Calendar captures now report when the Mac follows event links, and Settings opens in grouped panes with live checker status and the last pass.
- **Verification:** Ran against 59df26a (pushed to origin/effort/mini-reads-calendar). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -xctestrun /Users/jon/Library/Developer/Xcode/DerivedData/BrightLights-csgnknbcquizodfifdivgeyvclhk/Build/Products/BrightLights_iphonesimulator27.2-arm64-x86_64.xctestrun -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -parallel-testing-enabled NO -only-testing; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. The iPad simulator passed the checker-state and Settings navigation tests. The package suite reported its existing unknown-standing known issue.
- **Owed:** mini-reads-calendar, then effort settings-panes's device gate, in [device-passes.md](device-passes.md).

## 2026-12-16 — Union Hall's whole calendar (`effort/union-hall-calendar`)

- **Result:** Union Hall now scrolls its rendered calendar and reads up to 30 Eventbrite detail pages per pass. Canonical listing rows retain their reactions across the route change.
- **Verification:** Ran against ff2ad10 (pushed to origin/effort/union-hall-calendar). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; swift test --package-path BrightLightsLibrary --filter EventPageCheckingTests. Failed: none. Live Mac check reached 64 cards through April 18 and read 30 detail pages. The schema suite reports one existing known issue.
- **Owed:** union-hall-calendar's device gate, in [device-passes.md](device-passes.md).

## 2026-12-15 — Names and the dossier (`effort/names-and-the-dossier`)

- **Result:** Displayed names now follow natural filing order, and place dossiers show their labels, Known for, and list write-ups before notes and hours.
- **Verification:** Ran against 4894302 (pushed to origin/effort/names-and-the-dossier). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -derivedDataPath .build/DerivedData -destination generic/platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -derivedDataPath .build/DerivedData -destination generic/platform=iOS Simulator -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile build; swiftlint lint --strict; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -parallel-testing-enabled NO -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testFiled. Failed: none. The iPad landscape test testFiledPlaceNamesAndDossierOrder captured both screenshots and verified dossier scrolling. The library reports one existing known issue.
- **Owed:** names-and-the-dossier's device gate, in [device-passes.md](device-passes.md).

## 2026-12-15 — Near me (`effort/near-me`)

- **Result:** Added iOS when-in-use location to Places, a blue dot and a transient radius filter with distance sorting and map framing. Location remains on the device.
- **Verification:** Ran against cd57269 (pushed to origin/effort/near-me). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=9B71339E-7504-418E-918D-7E70412CA9FD -parallel-testing-enabled NO -only-testing:BrightLightsTests/DeviceLocationModelTests -only-testing:BrightLightsTests/LocationClientMappingTests -onlyUsePackage; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. 18 location model and mapping tests passed on iPhone 18 Pro. The platform assigns visual screenshots to Jon.
- **Owed:** near-me's device gate, in [device-passes.md](device-passes.md).

## 2026-12-15 — List cleanup (`effort/list-cleanup`)

- **Result:** Added atomic place merging, manual list membership and entry editing, and shared entry coalescing.
- **Verification:** Ran against 91c4f53 (pushed to origin/effort/list-cleanup). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO build; swift test --package-path BrightLightsLibrary; swiftlint lint --quiet. Failed: none. Package tests passed with one existing known issue. iOS simulator build and SwiftLint passed.
- **Owed:** list-cleanup, then effort near-me's device gate, in [device-passes.md](device-passes.md).

## 2026-12-15 — A list on several pages (`effort/list-pages`)

- **Result:** Capture can add a page to a published list. Entries retain their source page, and updates retire only entries from the page being read.
- **Verification:** Ran against 02be492 (NOT pushed: no upstream branch). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Full drift check passed. BrightLightsLibrary reports one existing known issue. Verification ran against the local branch.
- **Owed:** list-pages's device gate, in [device-passes.md](device-passes.md).

## 2026-12-15 — The place's dossier over the map (`effort/places-dossier`)

- **Result:** Places, lists and lenses share a map with a floating dossier or a compact sheet. Filters frame the visible pins and place rows show every list badge.
- **Verification:** The architect reran at the merged head: scripts/check-drift.sh passed (strict SwiftLint, BrightLightsLibrary and BrightLightsMCP tests, iOS test and Release builds, macOS build), and 30 headless app tests passed on the iPad Pro 13-inch simulator. The schema suite reports one existing known issue.
- **Owed:** places-dossier's device gate, in [device-passes.md](device-passes.md).

## 2026-12-15 — Complete list text and source links (`effort/list-text-and-link`)

- **Result:** Structured lists now read and validate full commentary. Ranked imports reread gaps and ask before importing incomplete results, and list headers open their source pages.
- **Verification:** Ran against 5d80e28 (pushed to origin/effort/list-text-and-link). Passed: swift build --package-path /Users/jon/code/bright-lights/BrightLightsMCP -c release --product brightlights-mcp; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. BrightLightsLibrary and BrightLightsMCP tests passed, with one known library issue. Drift and report checks passed.
- **Owed:** list-text-and-link's device gate, in [device-passes.md](device-passes.md).

## 2026-12-15 — List rating corrections and icon ratings (`effort/list-ratings`)

- **Result:** Added list-row rating editing, preserved stored ratings when re-import finds none, and named and counted icon images for both model readers.
- **Verification:** Ran against c1f3188 (pushed to origin/effort/list-ratings). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** list-ratings's device gate, in [device-passes.md](device-passes.md).

## 2026-12-14 — Chat sets match in the background (`effort/background-matching`)

- **Result:** Chat sets begin matching as soon as they reach the inbox, with per-place progress cached on-device and review rows updated as results arrive. Crowd restages reuse saved list places, and crowd instructions request neighborhoods for better Maps searches.
- **Verification:** Ran against 00da456 (NOT pushed: no upstream branch). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. 269 BrightLightsLibrary tests and 15 BrightLightsMCP tests passed; SwiftLint clean; app test bundle, iOS Release, and macOS builds succeeded. The library test run reports one existing known issue for unknown place-standing fallback.
- **Owed:** background-matching's device gate, in [device-passes.md](device-passes.md).

## 2026-12-14 — One install for the Mac app and its chat helper (`effort/one-install`)

- **Result:** The Mac installer now installs the app first and then its chat helper, with dry-run and help guidance plus a clear recovery message if helper installation fails. Version mismatch errors and setup docs point to the combined installer.
- **Verification:** Ran against b046067 (NOT pushed: no upstream branch). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -configuration Release -destination platform=macOS -derivedDataPath /Users/jon/code/bright-lights/.build/InstallDerivedData -clonedSourcePackagesDirPath /Users/jon/code/bright-lights/.build/InstallSourcePackages -onlyUsePackageVersionsF; swift build --package-path /Users/jon/code/bright-lights/BrightLightsMCP -c release --product brightlights-mcp; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. SwiftLint passed; package tests passed (153 tests had one known issue); app test bundle, iOS Release, and macOS builds passed.
- **Owed:** one-install's device gate, in [device-passes.md](device-passes.md).

## 2026-12-14 — M13 · S1: Crowd lists (`m13/s1-crowd-lists`)

- **Result:** Added crowd lists end to end: BL-PLACES v1 validates discussion counts, quotes, dishes, and coverage; review imports matched places and their list in one write; lists merge count floors, retain entries on restaging, and show crowd counts and dishes. Added migration v20 for the two synced fields and updated the chat helper reads.
- **Verification:** Ran against 22b87fd (pushed to origin/m13/s1-crowd-lists). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. The full check-drift gate passed: 153 schema tests (one existing known issue), remaining library suites, 15 MCP tests, strict SwiftLint, report fixture, iOS test bundle, iOS Release, and macOS builds.
- **Owed:** M13 S1's device gate, in [device-passes.md](device-passes.md).

## 2026-12-14 — The calendar rules weeks out (`m12/s2-the-calendar-rules-weeks-out`)

- **Result:** Added HomeCommitments to turn busy, non-recurring home events into New York blocked days; New York events, Bright Lights booking events, and events matching canonical listings or places are ignored. Next-stay candidates now exclude blocked weeks, and the Stays section lists the distinct weeks with their blocking event or explains when the calendar was not read.
- **Verification:** Ran against 3dba41e (pushed to origin/m12/s2-the-calendar-rules-weeks-out). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swiftlint lint --strict; swift test --package-path BrightLightsLibrary. Failed: none. scripts/check-drift.sh passed strict SwiftLint, BrightLightsLibrary and BrightLightsMCP tests, check-report, the iOS test bundle, iOS Release and macOS builds. Re-ran BrightLightsLibrary tests, strict SwiftLint and iOS test bundle after the final fixture edit. Existing duplicate sqlite-data package identity warning and known issue in the 152-test suite.
- **Owed:** M12 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-13 — M12 S1 · Candidate weeks (`m12/s1-candidate-weeks`)

- **Result:** Added pure NextStayWindows scoring with New York date windows, listing and seasonal place weights, reasons, non-overlapping picks, and stretch suggestions. The Stays screen now shows candidate weeks, links to every counted item, and opens a tentative stay draft; no calendar filtering or schema change was added.
- **Verification:** Ran against fa6ee4a (pushed to origin/m12/s1-candidate-weeks). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. BrightLightsLibrary: 528 tests passed, including 11 NextStayWindows cases. Strict SwiftLint clean; iOS app test bundle built. SwiftPM reported its existing duplicate sqlite-data identity warning and one known issue in the 152-test suite.
- **Owed:** M12 S1's device gate, in [device-passes.md](device-passes.md).

## 2026-12-12 — Device passes: the triage applied (`plan/m12-when-to-come-next`)

- **Why:** 48 gates owed, over jon-platform's 20 that hold new work back (`agent-collaboration.md` § Device gates). Applied
  the [2026-12-12 triage](https://github.com/jonphillips/jon-platform/blob/main/docs/reviews/2026-12-12-device-pass-triage.md)
  in the plan PR that queues M12. 10 gates remain.
- **Passed, on the files (architect):** device-pass-fixes: `check-report --days 1` and `--days 8` over 7 nights show
  Gotham (116 listings), Union Hall (12) and The Greene Space (4) reading, no robots.txt notes, no source failing,
  dropping or empty, and no UCB checks. M9 S2: the reports carry the hours counts every night since 2026-12-08. M2 S1:
  the cutover held (sitting 1's step 1.4 passed on 2026-12-10, and Production has run since); its identity check is in
  with-Wendy. Build 161 (8efccea) reached TestFlight through `testflight`'s schema gate, so `sources.capturePages` is
  in Production.
- **Folded:** the sync steps of M2 S2, M3 S2, M4 S2, M4 S5, M4 S6, M5 S3, M6 S2a, M6 S3, M8 S2, M9 S1 and M10 S1
  into **with-Wendy**; the chat halves of M7 S2, M7 S3, M7 S4, M9 S3, M10 S2 and list-convergence into
  **chat-sitting**, with the inbox checks the architect's. M3 S3 keeps only its two-week reading; share-extension
  only the sync after a share; M10 S3 only Undo keeping a hand edit; capture-pages only Brooklyn Steel gone.
- **Replaced by device-pass-round-4:** M4 S3, M4 S4, M5 S4, M6 S2b, M6 S2c, M6 S2d, M6 S4, Device-pass round 2,
  device-pass-round-3, and the map-search effort line.
- **Lapsed (feel; daily use covers them, and Jon reports what looks wrong):** device-pass-round-4, responsiveness,
  hours-by-rule, place-surfaces, labels-settings, places-and-capture-polish, multicapture, capture-list-button, M8 S3,
  stay-recap, and the non-sync steps of every folded gate.
- **Run sheet:** the six sittings of 2026-12-08 gave way to a short run order for the 10.

## 2026-12-12 — A stay recap (`effort/stay-recap`)

- **Result:** Added a query-only StayRecap for shows, place visits, new neighborhoods and cuisines, list progress, regulars, and interested shows that got away. Ended stays show the recap above Didn’t get to, current stays show completed days so far, and stay rows show the headline.
- **Verification:** Ran against 344ef50 (NOT pushed: no upstream branch). Passed: swift test --package-path BrightLightsLibrary --filter StayCalendar; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. SwiftLint clean; BrightLightsLibrary, BrightLightsMCP and app checks passed; iOS test bundle, iOS Release and macOS builds succeeded.
- **Owed:** stay-recap's device gate, in [device-passes.md](device-passes.md).

## 2026-12-11 — M11 · S3: Stays from the calendar (`m11/s3-stays-from-the-calendar`)

- **Result:** Added deterministic flight and multi-day calendar suggestions to Stays. Accepted arrivals, departures, and spans pass StayRules and save as ordinary stays; dismissed offers share the existing device-local dismissal store.
- **Verification:** Ran against d6e67a7 (pushed to origin/m11/s3-stays-from-the-calendar). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. scripts/check-drift.sh passed strict SwiftLint (0 violations), BrightLightsLibrary and BrightLightsMCP tests, the check-report fixture, the iOS app test bundle, the iOS Release build, and the macOS build. SwiftPM emitted its existing duplicate sqlite-data identity warning; the 152-test suite reported one known issue.
- **Owed:** M11 S3's device gate, in [device-passes.md](device-passes.md).

## 2026-12-11 — M11 · S2 — The calendar on a stay's days (`m11/s2-the-calendar-on-a-stay-s-days`)

- **Result:** Added a device-local read-calendar choice and projected calendar events onto stay days and While we're here. Unique listing and place matches now offer ordinary app actions, while dismissals and calendar events remain device-local. Booking reminders list only writable calendars, and calendar colors come from CalendarKit.
- **Package:** [jon-platform #302](https://github.com/jonphillips/jon-platform/pull/302), on `m11/s2-the-calendar-on-a-stay-s-days`, merged before Bright Lights adopted its calendar metadata.
- **Verification:** Ran against 8fb978c (pushed to origin/m11/s2-the-calendar-on-a-stay-s-days). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=9B71339E-7504-418E-918D-7E70412CA9FD -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsTests/BookingReminderCalendarChoicesTests test. Failed: none. The drift check passed strict SwiftLint (0 violations), library and MCP tests, the check-report fixture, the iOS test-bundle and Release builds, and the macOS build; the focused writable-calendar test passed. The 152-test suite reported one known issue, and SwiftPM emitted its existing duplicate sqlite-data identity warning.
- **Owed:** M11 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-11 — M11 · S1 — CalendarKit, and Book-it on it (`m11/s1-calendarkit-and-book-it-on-it`)

- **Result:** Moved Book-it event reconciliation onto CalendarKit, preserving the device-local identifier map so existing events update in place. Booking events carry the Added by Bright Lights marker and both alerts; the app now consumes CalendarKit from jon-platform main.
- **Verification:** Ran against 6542db2 (pushed to origin/m11/s1-calendarkit-and-book-it-on-it). Passed: scripts/check-drift.sh (BrightLightsLibrary 496 tests across its suites, BrightLightsMCP 15 tests, SwiftLint 0 violations, iOS test build, iOS Release build, macOS build and check-report fixture). One 152-test suite reported a known issue; SwiftPM also reported a duplicate sqlite-data package identity warning and existing sqlite-data deprecation warnings. Failed: none.
- **Owed:** M11 S1's device gate, in [device-passes.md](device-passes.md).

## 2026-12-11 — MultiCapture (`effort/multicapture`)

- **Result:** MultiCapture now names the multi-page step, and source settings own page management with current-page and validated URL additions. A gear opens settings for the active source; long-press offers one-page capture.
- **Verification:** Ran against 3dde6fa (pushed to origin/effort/multicapture). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. The typed-URL unit suite and iPad UI coverage passed, including URL add/reject, current-page addition, the MultiCapture step, empty-page Capture, and existing rename/delete. Full check-drift passed: strict SwiftLint, library and MCP tests, report fixture, iOS test-bundle build, iOS Release, and macOS builds.
- **Owed:** multicapture's device gate, in [device-passes.md](device-passes.md).

## 2026-12-11 — Capture pages (`effort/capture-pages`)

- **Result:** Stores ordered capture pages per source, walks them sequentially for capture and review, and filters listings for venues already read by the mini.
- **Verification:** Ran against 8d370c9 (pushed to origin/effort/capture-pages). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=8D8E89D5-D730-43DB-A3E7-BF9A583E0BE8 -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testCapturePagesInSourceSettingsCanBeRenamedAndDeleted test; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. The source settings UI test passed on iPad Simulator; the Development schema proposal passed cktool validation and awaits Jon’s import.
- **Owed:** capture-pages's device gate, in [device-passes.md](device-passes.md).

## 2026-12-11 — Places and Capture polish (`effort/places-and-capture-polish`)

- **Result:** Separated place planning actions from information links, added neighborhood and alphabetical list filters, surfaced ready-to-review sources, and moved source setup into Settings.
- **Verification:** Ran against d36f876 (pushed to origin/effort/places-and-capture-polish). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=108EE3FD-06DD-405D-889D-4E2F03C2B359 -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testPlaceFiltersClearNarrowingChoicesAndKeepKindAndStanding; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile -configuration Release build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=108EE3FD-06DD-405D-889D-4E2F03C2B359 -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testCaptureCurrentSourceActionsOpenSettings test. Failed: none. The seven focused iPad simulator UI tests passed; 234 BrightLightsLibrary tests and 42 BrightLightsMCP tests passed.
- **Owed:** places-and-capture-polish's device gate, in [device-passes.md](device-passes.md).

## 2026-12-11 — Labels settings (`effort/labels-settings`)

- **Result:** Settings → Labels now has destination-specific prompts, a persistent Loose section with Add loose label, editable label detail pages, and working facet edit controls. The responsiveness fixture now uses the seeded facets.
- **Verification:** Ran against d28289b (NOT pushed: no upstream branch). Passed: swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=6AA56476-0FDA-4A61-A76B-C0697F27D0BC -skipMacroValidation -derivedDataPath ./.build/DerivedData -clonedSourcePackagesDirPath ./.build/SourcePackages -only-testing:BrightLightsUITests/NavigationAndR. Failed: none. 480 BrightLightsLibrary tests passed; the iPhone 17 Labels settings UI test passed; app and UI test targets built; SwiftLint found 0 violations.
- **Owed:** labels-settings's device gate, in [device-passes.md](device-passes.md).

## 2026-12-10 — Place surfaces (`effort/place-surfaces`)

- **Result:** Unified the Places filter chips, made place cards fit their content and carry standing, visit, stay, maps, and website actions, and added a shared action row plus always-visible inline note editing to place detail. Constrained the picture header to a fixed height and added chip-title and UI coverage.
- **Verification:** Ran against 0b5f24f (NOT pushed: no upstream branch). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=108EE3FD-06DD-405D-889D-4E2F03C2B359 -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testListMapCardOpensPlaceAndStaysOpen -only-testing:BrightLightsUITests/NavigationAndReviewUITests/; swiftlint lint --strict; swift test --package-path BrightLightsLibrary; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=108EE3FD-06DD-405D-889D-4E2F03C2B359 -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testPlaceFiltersClearNarrowingChoicesAndKeepKindAndStanding -only-testing:BrightLightsUITests/Navig. Failed: none. The focused iPad UI tests (card actions, note persistence, and Clear) passed; BrightLightsLibrary tests passed; SwiftLint found zero violations. The full 11-test UI suite had five failures: simulator automation/launch errors, a lens fixture lookup, and one picture-row assertion. The TestFlight iPad/iPhone device pass remains owed.
- **Owed:** place-surfaces's device gate, in [device-passes.md](device-passes.md).

## 2026-12-10 — Device passes: run sheet 1.1–2.16 (`plan/place-surfaces`)

- **Result:** Jon reported sitting 1 and steps 2.1–2.16 of the run sheet passing on the iPad. Four gates cleared and
  left `device-passes.md`: install-mac-app (1.2), M3 S1 (2.3), list-ratings-text (2.11, 2.14, 2.16) and Labels for a
  whole list (2.15, 2.16). The other gates those steps serve still name steps from 2.17 on.
- **1.4 (M2 S1):** a stay added on the iPad reached the mini within a minute without **Check now**.

## 2026-12-10 — Hours by rule (`effort/hours-by-rule`)

- **Result:** Replaced day-by-day text entry with grouped weekday rules, meal and time controls, duplication, validation, and locale-aware hour captions while keeping WeeklyHours storage unchanged.
- **Verification:** Bright Lights check-drift passed: 223 library tests, 15 MCP tests, strict SwiftLint, iOS test and Release builds, and macOS build.
- **Owed:** hours-by-rule's device gate, in [device-passes.md](device-passes.md).

## 2026-12-10 — Responsiveness (`effort/responsiveness`)

- **Result:** Measured both seeded DEBUG workloads with the Places map behind the detail, then reduced the repeated fetch and projection work shown in the trace. The Places screen now observes label assignments only for selected filter labels, and only while a label filter is active; the filter sheet loads assignment counts while it is open. Picture edits now write synchronously and keep an optimistic row order; the crash regression passed ten consecutive runs.
- **Verification:** Ran against aa05384 (pushed to origin/effort/responsiveness). Passed: ./scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=108EE3FD-06DD-405D-889D-4E2F03C2B359 -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testResponsivenessAssignsFiveLabelsWithMapBehindDetail test; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=108EE3FD-06DD-405D-889D-4E2F03C2B359 -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testResponsivenessEditsPicturesWithMapBehindDetail -test-iterations 10 test; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=108EE3FD-06DD-405D-889D-4E2F03C2B359 build. Failed: none. A′ first label interval: 425.45 ms before, 343.46 ms after; main-thread samples in the span: 422 before, 327 after. PlaceVocabulary.make samples fell 53→1, PlaceCheckSheet.init 24→10, and PlacesView projection getter 38→17. Body-change counts for labels (before→after): AppContainer 3→3, PlacesView/map 9→10, PlaceDetailView 16→17, labels section 22→18, pictures section 4→3; picture workload counts were AppContainer 3, PlacesView/map 5, PlaceDetailView 6, labels 7, pictures 5 in both captures. Final per-step timings: labels 234/311/18/334/20 ms; pictures cover/move/remove 9/1/1 ms. The instrument exported only the first repeated label interval; per-step timings use the workload DEBUG monotonic timer. Pre-fix ten-run baseline: zero crashes; four earlier diagnostic reports recorded prior intermittent failures.
- **Post-review label trace:** the first assignment interval fell from 343.46 ms / 327 main-thread samples to 8.53 ms / 4 samples; the next four were 1.58, 1.54, 0.41, and 1.64 ms. Before narrowing, `AGDispatchEquatable` / `Array.==` accounted for 153 samples, `Place.__derived_struct_equals` 129, `Meals` equality 93, and `Meals.rawValue` 89. After narrowing, the four captured samples were in the label toggle and date dependency lookup stack; no `Place` equality or map marker diff frame appeared. The simulator did not emit `Self._logChanges()` body-change messages, so post-fix `PlacesView` and map body counts could not be measured; the prior measured label-workload counts were 10 each.
- **Owed:** responsiveness's device gate, in [device-passes.md](device-passes.md).

## 2026-12-10 — Device-pass round 4 (`effort/device-pass-round-4`)

- **Result:** Fixed list and lens gallery routing, deferred route changes until sheets and cards dismiss, and stabilized handoffs from list and map cards.
- **Verification:** Ran against 6d57f81 (NOT pushed: no upstream branch). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild test -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testOpeningAListMembershipWaitsForPlaceDetailToDismiss. Failed: none. The focused iPad UI coverage passed, including gallery selection, membership dismissal, and map/card handoffs. The drift check passed with SwiftLint clean, package tests, the check-report fixture, and iOS/macOS builds.
- **Owed:** device-pass-round-4's device gate, in [device-passes.md](device-passes.md).

## 2026-12-09 — M8 · S3 — Any shelf, and Fix (`m8/s3-any-shelf-and-fix`)

- **Result:** Added custom lens base and shelf query editing, scoped counts, and repair for deleted or unreadable query values.
- **Verification:** Ran against 7990d25 (pushed to origin/m8/s3-any-shelf-and-fix). Passed: swiftlint lint --strict; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; swift test --package-path BrightLightsLibrary. Failed: none. 458 BrightLightsLibrary tests passed across 48 suites; the 139-test suite reported one known issue, confirmed pre-existing by review. iOS Simulator and macOS builds passed; strict SwiftLint found zero violations.
- **Owed:** M8 S3's device gate, in [device-passes.md](device-passes.md).

## 2026-12-09 — M8 · S2 — Lenses on the Lists screen (`m8/s2-lenses-on-the-lists-screen`)

- **Result:** Added household-synced place lenses, query evaluation and suggestions, gallery cards, lens creation and editing, shelves, and map browsing. Repointed saved label/list queries during merges and recorded v18 fields for CloudKit review.
- **Verification:** Ran against 672e10f (pushed to origin/m8/s2-lenses-on-the-lists-screen). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build-for-testing; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -skipMacroValidation CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS -skipMacroValidation CODE_SIGNING_ALLOWED=NO build; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. BrightLightsLibrary: 440 tests passed across package targets; the runner reported one known issue. SwiftLint: 0 violations. iOS and macOS builds and the iOS test bundle passed.
- **Owed:** M8 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-09 — Device-pass round 3 (`effort/device-pass-round-3`)

- **Result:** Saved Places pins now open and reopen their cards. Listings keep a separate event page URL and expose the event page, ticket, or venue calendar link; the review screen is titled Events to Review.
- **Verification:** Ran against c8a4a0e. Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=108EE3FD-06DD-405D-889D-4E2F03C2B359 test; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. The BrightLightsLibrary package suite passed (all 433 tests across package suites); the full BrightLights iPad simulator suite passed (2 UI tests); strict SwiftLint passed.
- **Owed:** device-pass-round-3's device gate, in [device-passes.md](device-passes.md).

## 2026-12-08 — M8 · S1: One place query (`m8/s1-one-place-query`)

- **Result:** Added the versioned PlaceQuery, resolution and counts; moved Places and find_places filtering onto it.
- **Verification:** Ran against 729e9df (pushed to origin/m8/s1-one-place-query). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; swift test --package-path BrightLightsLibrary --filter PlaceQueryTests. Failed: none.

## 2026-12-08 — Device passes as a run sheet (`plan/device-pass-run-sheet`)

- **Result:** `device-passes.md` gains a run sheet: the 37 gates as six sittings (the builds, the iPad alone, the
  iPad with ChatGPT, the iPhone, Wendy, later), each step naming the gates it serves. Three lines left the gates.
  M5 S1 passed on Jon's iPad run of 2026-12-05, and it had no other part. The rating a list prints said it finishes
  with list-ratings-text's gate, Times' 100 check included. M5 S2d's simulator timing of the Times' import is
  superseded by M5 S3 and list-ratings-text, which run the same import on the iPad and report its time. M4 S3 and
  device-pass-fixes keep only their unpassed parts: Device-pass round 2 replaced the Add place design both described.
- **Verification:** the Production and Development schemas, exported with `cktool` on 2026-12-08, match field for
  field, so the gates' "deploy to Production" steps are done. `jon-todo`'s count reads 37.

## 2026-12-08 — Chat planning reads (`m7/s4-the-chat-plans`)

- **Result:** Added stay, listing and walking-time reads to Bright Lights chat, sharing the app visibility rule and resolving map searches through injected clients.
- **Verification:** Ran against 2d05a06 (NOT pushed: no upstream branch). Passed: ./scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. scripts/check-drift.sh passed, including SwiftLint, library and MCP tests, app tests, and macOS and iOS builds. The existing library suite reported one known issue.
- **Owed:** M7 S4's device gate, in [device-passes.md](device-passes.md).

## 2026-12-08 — A list is one list on every device (`effort/list-convergence`)

- **Result:** Duplicate lists for the same household and canonical page now converge to the oldest list, with entries and missing metadata preserved. Lists, scores, place memberships, filters, and map badges collapse synced duplicates before cleanup runs.
- **Verification:** Ran against 188f4d8 (pushed to origin/effort/list-convergence). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Test runs passed: BrightLightsLibrary 133 tests (10 suites), BrightLightsMCP 10 tests, and app targets 184 + 41 + 48 tests. SwiftLint, macOS/iOS builds, test bundle, and check-drift passed.
- **Owed:** list-convergence's device gate, in [device-passes.md](device-passes.md).

## 2026-12-08 — Bright Lights adopts the shared Mac installer (`effort/effort-install-mac-app-dispatch`)

- **Result:** Bright Lights now uses the shared config-driven installer through scripts/install-bright-lights. The shared implementation merged from jon-platform branch `effort/effort-install-mac-app-dispatch` in [PR #286](https://github.com/jonphillips/jon-platform/pull/286); this branch carries Bright Lights’ config, live-only AppKit SIGTERM handler, SSH setup note, and regression test.
- **Verification:** Ran against c58a933 (pushed to origin/effort/effort-install-mac-app-dispatch). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. scripts/check-drift.sh passed, including strict SwiftLint, both package test suites, the check-report fixture, iOS test-bundle compilation, and iOS and macOS app builds. The live-context policy assertion compiled in the existing iOS-hosted test bundle.
- **Owed:** `install-mac-app`'s device gate, in [device-passes.md](device-passes.md).

## 2026-12-08 — M7 S1b: The helper reads a snapshot (`m7/s1b-the-helper-reads-a-snapshot`)

- **Result:** The Mac app writes an atomic SQLite snapshot without picture rows, and the chat helper reads Production and Development snapshots with clear missing and stale status.
- **Verification:** Ran against 4b90d7c (NOT pushed: no upstream branch). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -configuration Release -destination platform=macOS -derivedDataPath /Users/jon/code/bright-lights/.build/InstallDerivedData -clonedSourcePackagesDirPath /Users/jon/code/bright-lights/.build/InstallSourcePackages -onlyUsePackageVersionsF; scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; swift test --filter BookingRuleEditorModelTests. Failed: none. check-drift passed: SwiftLint, library and MCP suites, check-report fixture, iOS app test build and build, and macOS build.
- **Device gate:** passed on Jon's device report of 2026-12-08, built from `daa5343`. Settings → Chat access showed a
  fresh snapshot. In ChatGPT on the iPad, the labels, Williamsburg and NYT list reads matched the app. A place marked
  tried left the Williamsburg answer within a minute. So S4 goes ahead as planned. ChatGPT also flagged a duplicated
  Infatuation Greenpoint list ([list-convergence](efforts/archive/list-convergence.md)) and Greenpoint places with no
  Neighborhood label (lists imported on 2026-12-02, before ADR-0013 Amendment 2; Lists → Label places… fixes them).

## 2026-12-08 — M10 · S4: When booking opens, on a calendar (`m10/s4-when-booking-opens-on-a-calendar`)

- **Result:** Coming up now computes reservation openings from each pinned place rule, and Settings can reconcile device-local booking events on a calendar Jon chooses. A hand editor supports every booking rule kind.
- **Verification:** Ran against b3ce861 (pushed to origin/m10/s4-when-booking-opens-on-a-calendar). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. The complete repo gate passed on the pushed commit: SwiftLint, 173 BrightLightsLibrary tests, 9 BrightLightsMCP tests, the app test bundle, and iOS/macOS builds.
- **Owed:** M10 S4's device gate, in [device-passes.md](device-passes.md).

## 2026-12-08 — The changes review (`m10/s3-the-changes-review`)

- **Result:** Moved refresh diff, review, receipt, and undo behavior into testable package code. Fixed per-place line identity, hours wording, paste routing, and undo accounting, with regression coverage for the S3 brief.
- **Verification:** Ran against b7b3070 (pushed to origin/m10/s3-the-changes-review). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** M10 S3's device gate, in [device-passes.md](device-passes.md).

## 2026-12-08 — M10 S2: The refresh tools (`m10/s2-the-refresh-tools`)

- **Result:** Added the ordered refresh queue and validated BL-REFRESH contract, then exposed read and staging MCP tools with source details and a worked example.
- **Verification:** Ran against db7e507 (pushed to origin/m10/s2-the-refresh-tools). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. check-report fixture passed; the iOS test bundle compiled, and the iOS and macOS app builds passed through check-drift.sh.
- **Owed:** M10 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-07 — M10 · S1 — What we know about a place (`m10/s1-what-we-know-about-a-place`)

- **Result:** Adds sourced, removable place facts, booking windows, summaries, and the v16 synced schema migration. The app adopts merged BookingWindowKit #277; the TestFlight device pass remains owed to Jon.
- **Verification:** Ran against 0bcaf1d (pushed to origin/m10/s1-what-we-know-about-a-place). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator build; swiftlint lint --strict; swift test --package-path BrightLightsLibrary. Failed: none. BrightLightsLibrary: 355 tests across five target suites passed; one suite reports a known issue. Strict SwiftLint: 0 violations. iOS Simulator build passed. The existing SwiftPM sqlite-data identity warning remains.
- **Owed:** M10 S1's device gate, in [device-passes.md](device-passes.md).

## 2026-12-07 — M7 · S3 — From Chat, on the devices (`m7/s3-from-chat-on-the-devices`)

- **Result:** Added iCloud Drive inbox observation, the From Chat and paste review flows, and one-transaction place, label, and picture import.
- **Verification:** Ran against 9a216ef (pushed to origin/m7/s3-from-chat-on-the-devices). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** M7 S3's device gate, in [device-passes.md](device-passes.md).

## 2026-12-07 — Places from the share sheet (`effort/share-extension`)

- **Result:** Added BrightLightsShare for Apple Maps, vCard, and web-page shares. It resolves duplicates and saves reviewed places through existing place and sync paths without a schema change.
- **Verification:** Ran against 8b0de18 (pushed to origin/effort/share-extension). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; swift test --package-path /Users/jon/code/jon-platform-pr276/packages/WebExtractorKit; swift test --package-path /Users/jon/code/jon-platform-pr276/packages/MapPlacesKit; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -derivedDataPath /tmp/rv276/dd -skipMacroValidation CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS -derivedDataPath /tmp/rv276/dd -skipMacroValidation CODE_SIGNING_ALLOWED=NO build. Failed: none. Full check-drift passed: BrightLightsLibrary and BrightLightsMCP tests, strict SwiftLint, report fixture, iOS test-bundle and iOS builds, and macOS build. One existing SQLiteData dependency-identity warning remains.
- **Owed:** share-extension's device gate, in [device-passes.md](device-passes.md).

## 2026-12-07 — Ratings from the page's text, and what the structured data already carries (`effort/list-ratings-text`)

- **Result:** Added optional text ratings for unrated structured place lists, preserved ItemList entities, addresses and coordinates for matching, and added import summaries.
- **Verification:** Ran against 2ee190c (pushed to origin/effort/list-ratings-text). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator CODE_SIGNING_ALLOWED=NO build; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** list-ratings-text's device gate, in [device-passes.md](device-passes.md).

## 2026-12-07 — M9 · S3: What's open (`m9/s3-what-s-open`)

- **Result:** Added open-day filtering to Places and list details, and exposed weekly hours and open_on filtering in find_places.
- **Verification:** Ran against 1b7ce67 (pushed to origin/m9/s3-what-s-open). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. SwiftLint reported zero violations; both package test suites passed; iOS test build, iOS build, and macOS build passed.
- **Owed:** M9 S3's device gate, in [device-passes.md](device-passes.md).

## 2026-12-07 — The Mac reads structured place hours (`m9/s2-the-mac-reads-hours`)

- **Result:** The Mac now reads structured opening hours after source checks, honors host robots rules and the 25-place daily cap, and preserves hand edits. The report summarizes attempted, found, not-found, and robots-blocked hours reads by night.
- **Verification:** Ran against d726f08 (pushed to origin/m9/s2-the-mac-reads-hours). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. The check-report fixture passed.
- **Owed:** M9 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-06 — M9 S1: Hours on a place (`m9/s1-hours-on-a-place`)

- **Result:** Added shared opening-hours support, migration v15, PlaceHours persistence, the weekly editor, detail display, and card and row summaries.
- **Verification:** Ran against c2df1f8 (pushed to origin/m9/s1-hours-on-a-place). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. scripts/check-drift.sh passed, including the check-report fixture, app test bundle compilation, and iOS/macOS builds. 307 BrightLightsLibrary tests and 8 BrightLightsMCP tests passed; the library suite reports 1 existing known issue for an unknown place-standing raw value.
- **Owed:** M9 S1's device gate, in [device-passes.md](device-passes.md).

## 2026-12-06 — The rating a list prints (`effort/the-rating-a-list-prints`)

- **Result:** Published list ratings now survive import and re-import, appear with list entries and place badges, and remain visible in the import review with its extraction source.
- **Verification:** Ran against 70bfd1f (pushed to origin/effort/the-rating-a-list-prints). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS -skipMacroValidation CODE_SIGNING_ALLOWED=NO build; swiftlint lint --strict --config .swiftlint.yml; swift test --package-path BrightLightsLibrary. Failed: none. 297 library tests passed, including the expected issue-reporting case; iOS app build passed; SwiftLint clean.
- **Owed:** effort's device gate, in [device-passes.md](device-passes.md).

## 2026-12-06 — Labels for a whole list (`effort/labels-for-a-whole-list`)

- **Result:** Added bulk Neighborhood and chosen-label writes for list import, update review, and saved lists, with a preview that shares the write decision.
- **Verification:** Ran against 7e3f481 (pushed to origin/effort/labels-for-a-whole-list). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS -skipMacroValidation CODE_SIGNING_ALLOWED=NO build; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. The BrightLightsLibrary suite passed; the iOS app built successfully; strict SwiftLint reported zero violations.
- **Owed:** effort's device gate, in [device-passes.md](device-passes.md).

## 2026-12-06 — The list button in Capture (`effort/the-list-button-in-capture`)

- **Result:** Capture now offers contextual list actions; the experimental list report is removed, and commented-out robots.txt directives are ignored. The shared WebExtractorKit width-resize fix landed first in jon-platform PR #261.
- **Verification:** Ran against 7afb9f8 (pushed to origin/effort/the-list-button-in-capture). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -skipMacroValidation CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- test; swift test --package-path BrightLightsLibrary; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swiftlint lint --strict. Failed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -skipMacroValidation CODE_SIGNING_ALLOWED=NO test (exit 65). The package suites and 22 app unit tests passed. The navigation UI test passed with an ad hoc signed simulator build; the unsigned run failed at app-group database bootstrap because code signing was disabled. No visual simulator inspection was done per Jon’s direction.
- **Owed:** effort's device gate, in [device-passes.md](device-passes.md).

## 2026-12-06 — The store moves into an app group (`effort/app-group-store`)

- **Result:** Moves the SQLite store, sidecars and sync metadatabase into the per-configuration app group before opening it; adopts CloudSyncKit suspension handling and expiring bootstrap protection.
- **Verification:** Ran against 3c150c1 (pushed to origin/effort/app-group-store). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** app-group-store's device gate, in [device-passes.md](device-passes.md).

## 2026-12-06 — Search on the map (`effort/search-on-the-map`)

- **Result:** Added on-map search for household places and Apple Maps, with saved-place deduplication and selection that opens the existing pin card or Add place pill.
- **Verification:** Ran against 11ecccb (pushed to origin/effort/search-on-the-map). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. fallbackQueryPacing passed 50/50 while the full library suite ran in parallel; check-report.sh fixture passed; scripts/check-drift.sh exited 0; CI ci / lint and ci / test passed.
- **Owed:** effort's device gate, in [device-passes.md](device-passes.md).

## 2026-12-05 — Device-pass round 2 fixes (`effort/device-pass-round-2`)

- **Result:** Fixed the navigation path crash on New and Lists, corrected the visited-pin action, and completed the remaining Capture, place, map, stay, errands, and taste fixes.
- **Verification:** Ran against fe97572 (pushed to origin/effort/device-pass-round-2). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -configuration Debug -destination platform=iOS Simulator,id=11F8A1E5-CFF9-4117-8564-D60BDED65BB6 -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsUITests/NavigationAndReviewUITests/testLeavingNewAndListsForSettingsDoesN. Failed: none. C passed on iPad simulator with ten New and ten Lists cycles. D UI automation was not run: the seeded source did not activate from the Capture inspector; Jon verifies the iPad review/save flow on TestFlight.
- **Owed:** effort's device gate, in [device-passes.md](device-passes.md).

## 2026-12-05 — M7 S2: Staging places (`m7/s2-staging-places`)

- **Result:** Added the BL-PLACES v1 decoder and label check, the stage_places inbox tool, and Mac launch setup for the Chat Access inbox.
- **Verification:** Ran against 8091c8c (pushed to origin/m7/s2-staging-places). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** M7 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-12-05 — M7 · S1 — The helper and its reads (`m7/s1-the-helper-and-its-reads`)

- **Result:** Added the read-only Bright Lights chat helper with vocabulary, place and list tools, migration checks, and setup instructions.
- **Verification:** Ran against 1706e88 (pushed to origin/m7/s1-the-helper-and-its-reads). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsMCP; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** M7 S1's device gate, in [device-passes.md](device-passes.md).

## 2026-12-05 — Device-pass fixes (`effort/device-pass-fixes`)

- **Result:** Added the map place action and repaired venue extraction, including Gotham listing chunks and source registry resolutions.
- **Verification:** Ran against b6160a1 (pushed to origin/effort/device-pass-fixes). Passed: scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** effort's device gate, in [device-passes.md](device-passes.md).

## 2026-12-04 — M6 S4 suggested place labels (`m6/s4-suggested-labels`)

- **Result:** Places receive neighborhood, list, and model label suggestions; accepted labels are written explicitly, and Settings provides a coverage count and sequential labeling pass.
- **Verification:** Ran against 08928bb (pushed to origin/m6/s4-suggested-labels). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** M6 S4's device gate, in [device-passes.md](device-passes.md).

## 2026-12-04 — M6 S3: Facets and labels (`m6/s3-facets-and-labels`)

- **Result:** Added the synced facet, label, and assignment schema, deterministic vocabulary operations, and place labeling, filtering, and management screens. Household startup seeds and converges labels; the shared vocabulary read supports filtering and later consumers.
- **Verification:** Ran against 415c869. `scripts/check-drift.sh` passed: SwiftLint (0 violations), 249 BrightLightsLibrary tests (one known issue), check-report fixture, app test bundle compilation, and iOS/macOS builds. Failed: none.
- **Owed:** M6 S3's device gate, in [device-passes.md](device-passes.md).

## 2026-12-03 — M6 · S2b: List photos (`m6/s2b-list-photos`)

- **Result:** List imports now hand off photos for new list entries, and saved lists can fetch their own photos through the Lists and Capture actions. Fetches follow per-run robots rules and writes use addIfNone.
- **Verification:** Ran against b7462d2 (pushed to origin/m6/s2b-list-photos). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination id=03293BEA-F3D2-42A7-9E19-6C7B2CFD5504 -onlyUsePackageVersionsFromResolvedFile -only-testing:BrightLightsTests/BrowserListReadTests test; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; scripts/check-drift.sh. Failed: none.
- **Owed:** M6 S2b's device gate, in [device-passes.md](device-passes.md).

## 2026-12-03 — The list’s words, on a place card (`m6/s2d-the-list-s-words-on-a-place-card`)

- **Result:** Added verbatim list commentary to a shared place card opened from list and Places rows and map pins. The always-shipped list read report now counts photo URLs and groups their hosts.
- **Verification:** Ran against a08acf4 (pushed to origin/m6/s2d-the-list-s-words-on-a-place-card). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** M6 S2d's device gate, in [device-passes.md](device-passes.md).

## 2026-12-03 — M6 · S2c — Ranked website pictures (`m6/s2c-page-images` here and in jon-platform)

- **Package:** `PageImagesKit`, from jon-platform `m6/s2c-page-images` (jon-platform #250).

- **Result:** Adds up to four ranked website photos to a place and lets Jon or Wendy fill remaining slots and choose the cover.
- **Verification:** Ran against aedaa16 (pushed to origin/m6/s2c-page-images). Passed: /Users/jon/code/bright-lights/scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** M6 S2c's device gate, in [device-passes.md](device-passes.md).

## 2026-12-02 — Pictures on places (`m6/s2a-pictures-on-places`)

- **Result:** Adds synced place pictures from websites and Photos, with ordered covers, thumbnails, and removal.
- **Verification:** Ran against fe0b0c6 (pushed to origin/m6/s2a-pictures-on-places). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** M6 S2a's device gate, in [device-passes.md](device-passes.md).

## 2026-12-02 — M6 · S1 — Shared imaging kit (`m6/s1-a-shared-imaging-kit`)

- **Result:** Added ImagingKit as a BrightLightsLibrary path dependency and made it available to BrightLightsPlaces. The package-first jon-platform PR #242 (`m6/s1-imaging-kit`) merged before this companion change.
- **Verification:** Ran against 4eb20c6 (pushed to origin/m6/s1-a-shared-imaging-kit). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. scripts/check-drift.sh passed: SwiftLint reported 0 violations; BrightLightsLibrary reported 215 passing tests with one known issue; the report fixture, iOS test bundle, iOS build, and macOS build passed.

## 2026-12-02 — M5 · S4 — Lists on the map (`m5/s4-lists-on-the-map`)

- **Result:** Added editable, derived list short names, membership projections, list-aware Places filtering, ranked map pins, and value-based list routing.
- **Verification:** Ran against e44a867 (pushed to origin/m5/s4-lists-on-the-map). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** M5 S4's device gate, in [device-passes.md](device-passes.md).

## 2026-12-01 — M5 S3 — Lists (`m5/s3-lists`)

- **Result:** Added synced place lists and entries, a review-first import and re-import flow, and the Lists screens with a shared score. The CloudKit schema diff and Production deployment remain pre-merge steps.
- **Verification:** Ran against 1b105d1 (pushed to origin/m5/s3-lists). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none.
- **Owed:** M5 S3's device gate, in [device-passes.md](device-passes.md).

## 2026-12-01 — M5 · S2d: Reading a list, found (`m5/s2d-reading-a-list-found`)

- **Result:** List matching widens from address to area to name, records the winning search step, and treats placemark-not-found as an empty result. The report shows the step that found each entry.
- **Verification:** Ran against af24cc6 (NOT pushed: no upstream branch). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; swift test --package-path BrightLightsLibrary --filter ListMatchingTests. Failed: none. The full scripts/check-drift.sh run passed; its package suite reported 189 tests with one known issue.
- **Owed:** M5 S2d's device gate, in [device-passes.md](device-passes.md).

## 2026-12-01 — M5 · S2c — Reading a list, unthrottled (`m5/s2c-reading-a-list-unthrottled`)

- **Result:** List matching now makes one point-of-interest search per entry, paces request starts, uses printed addresses to settle near-misses, and preserves inline title text. Added invented fixtures for matching and title behavior.
- **Verification:** Ran against 0257720 (pushed to origin/m5/s2c-reading-a-list-unthrottled). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. 184 BrightLightsLibrary tests passed across six suites; one known issue was reported. The fixture check, app test bundle, and iOS and macOS builds passed.
- **Owed:** M5 S2c's device gate, in [device-passes.md](device-passes.md).

## 2026-12-01 — M5 S2b · Reading a list, tuned (`m5/s2b-reading-a-list-tuned`)

- **Result:** Tuned list reading with frontier-key gating, address-aware paced MapKit matching and retries, overlapping parallel extraction, progress reporting, fragment-aware result retention, and responsive Capture toolbars.
- **Verification:** Ran against c2abcad (pushed to origin/m5/s2b-reading-a-list-tuned). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. 175 package tests passed (one known issue); check-report fixture, iOS test-bundle compilation, and iOS/macOS builds passed; SwiftLint reported 0 violations.
- **Owed:** M5 S2b's device gate, in [device-passes.md](device-passes.md).

## 2026-11-30 — Reading a list (`m5/s2-reading-a-list`)

- **Result:** Added ItemList and model extraction, Apple Maps matching, and a DEBUG-only Capture report; this slice writes no data.
- **Verification:** Ran against cc45479 (pushed to origin/m5/s2-reading-a-list). Passed: ./scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator CODE_SIGNING_ALLOWED=NO build. Failed: none.
- **Owed:** M5 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-11-30 — M5 S1 · Room to read (`m5/s1-room-to-read`)

- **Result:** Capture keeps the Due panel choice across tab changes, defaults it open on regular width once, and closes it on compact width. Sidebar collapse now happens only when a page opens from the empty browser; page-to-page navigation preserves the user’s choice. The WebPage setup exposes no AutoFill-specific switch, and the Times suggestions remain to be observed on Jon’s iPad.
- **Verification:** Ran against 894febd (pushed to origin/m5/s1-room-to-read). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination platform=iOS Simulator,name=iPad Pro 11-inch (M5) -onlyUsePackageVersionsFromResolvedFile test; ./scripts/check-drift.sh; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build-for-testing; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. Seven AppRouter tests passed on the iPad simulator. The package suites, strict lint, app test bundle build, and iOS and macOS builds passed. AutoFill keyboard behavior is a device check.
- **Owed:** M5 S1's device gate, in [device-passes.md](device-passes.md).

## 2026-11-28 — M4 · S6 — Errands from Reminders (`m4/s6-reminders`)

- **Result:** Added Reminders errands to the stay plan, including list setup, due-date and undated placement, completion, quick add, and opening reminders.
- **Verification:** Ran against 6966048 (pushed to origin/m4/s6-reminders). Passed: xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=macOS -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build; xcodebuild -project BrightLights.xcodeproj -scheme BrightLights -destination generic/platform=iOS Simulator -onlyUsePackageVersionsFromResolvedFile build; swift test --package-path BrightLightsLibrary; swiftlint lint --strict. Failed: none. check-drift.sh passed its registry and report fixture checks; BrightLightsLibrary tests reported one known issue while exiting successfully.
- **Owed:** M4 S6's device gate, in [device-passes.md](device-passes.md).

## 2026-11-27 — M4 · S5 — The stay plan (`m4/s5-stay-plan`)

- **Result:** Added the synced stayPlanItems table with one pin per place and stay, the stay plan projection (days with booked listings and pinned places, This stay, On only now, and Didn't get to on an ended stay), Add to stay from place details, Went from a plan item, and Move to next stay. The architect's review fixes keep a move from overwriting pins already in the next stay, make changing a pin's stay move it, and keep a chosen day inside its stay.
- **Verification:** scripts/check-drift.sh passed on the slice head: SwiftLint, package tests, check-report fixture, and iOS Simulator and macOS builds. On the review-fix head, swift test (three new stay plan tests), an unsigned iOS build, check-drift.sh, and CI lint and test passed.
- **Owed:** M4 S5's device gate, in [device-passes.md](device-passes.md).

## 2026-11-26 — M4 S4 — Seasons (`m4/s4-seasons`)

- **Result:** Added Always, yearly and one-time seasons to place details, season-aware place rows and filters, and ending-soon place deadlines in Coming up.
- **Verification:** scripts/check-drift.sh passed: strict SwiftLint, 152 BrightLightsLibrary tests (one known issue), check-report fixture, iOS Simulator build and macOS build.
- **Owed:** M4 S4's device gate, in [device-passes.md](device-passes.md).

## 2026-11-25 — M4 · S3 — The map and its filters (`m4/s3-map-filters`)

- **Result:** Joined the places check sheet and map with device-local filters backed by a tested pure projection. Added Apple Maps place exploration and capture, dropped pins, and responsive list/map layouts.
- **Verification:** scripts/check-drift.sh passed: SwiftLint (0 violations), BrightLightsLibrary tests (147 tests; one known issue), check-report fixture, iOS Simulator and macOS builds; git diff --check passed.
- **Owed:** M4 S3's device gate, in [device-passes.md](device-passes.md).

## 2026-11-25 — M4 S2 — Places and the check sheet (`m4/s2-places`)

- **Result:** Added household-synced places and visits, capture from biased Apple Maps search, the standing-based check sheet, editable place details, and visit logging.
- **Verification:** scripts/check-drift.sh passed: SwiftLint (0 violations), BrightLightsLibrary tests (140 tests), check-report fixture, and iOS Simulator and macOS builds.
- **Owed:** M4 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-11-25 — M4 · S1 — Shared map places kit companion (`m4/s1-map-places-kit`)

- **Result:** Added the BrightLightsPlaces product and its Apple Maps category to PlaceKind mapping, including the other fallback. The Bright Lights branch m4/s1-map-places-kit follows jon-platform branch m4/s1-map-places-kit and merged PR #170.
- **Verification:** scripts/check-drift.sh passed: SwiftLint with 0 violations, 133 package tests, check-report fixture, iOS Simulator build, and macOS build.

## 2026-11-24 — Source health (`effort/source-health`)

- **Result:** Fixed model extraction dates and truncation handling, stopped caching empty results, added the Eventbrite organizer adapter, made UCB manual, and surfaced empty sources and bot challenges.
- **Verification:** scripts/check-drift.sh passed: SwiftLint, 131 package tests, check-report fixture, iOS Simulator build, and macOS build.
- **Owed:** source-health's device gate, in [device-passes.md](device-passes.md).

## 2026-11-24 — M3 · S3 — The model suggests (`m3/s3-model-suggests`)

- **Result:** Added per-screen frontier suggestions with a local cache, stored each first verdict beside the decision, and added 30-day agreement counts in Settings.
- **Verification:** scripts/check-drift.sh passed: 127 package tests, SwiftLint, check-report fixture, iOS Simulator build, and macOS build.
- **Owed:** M3 S3's device gate, in [device-passes.md](device-passes.md).

## 2026-11-24 — Taste notes (`m3/s2-taste-notes`)

- **Result:** Added shared household taste notes with author-based editing, listing prefill, and entry points from New and Settings.
- **Verification:** scripts/check-drift.sh passed: SwiftLint had 0 violations, 115 package tests passed, the check-report fixture passed, and the iOS simulator and macOS builds succeeded.
- **Owed:** M3 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-11-24 — Counts sort a screen (`m3/s1-counts-sort`)

- **Result:** New and capture review sort listings by the household taste counts and show the evidence behind each matched score.
- **Verification:** scripts/check-drift.sh passed: SwiftLint had 0 violations, 113 package tests passed, the check-report fixture passed, and the iOS simulator and macOS builds succeeded.
- **Owed:** M3 S1's device gate, in [device-passes.md](device-passes.md).

## 2026-11-22 — Invited Wendy through household sharing (`m2/s2-inviting-wendy`)

- **Result:** Added CloudKit household sharing, participant acceptance, per-person attribution and sync health. Private household convergence preserves and re-keys taste records and people; participants do not seed the registry.
- **Verification:** scripts/check-drift.sh passed: SwiftLint, 103 BrightLightsLibrary tests, check-report fixture, iOS build and macOS build.
- **Owed:** M2 S2's device gate, in [device-passes.md](device-passes.md).

## 2026-11-21 — Production and TestFlight (`m2/s1-production-testflight`)

- **Result:** Release builds sync to Production with a separate store, registry writes are gated by version, checker passes sync before and after checking, and the TestFlight release configuration is ready. Jon runs the Production cutover after merge.
- **Verification:** scripts/check-drift.sh passed (99 package tests, SwiftLint, check-report fixture, iOS and macOS builds); signed macOS Debug and Release builds and entitlement checks passed; git diff --check passed.
- **Owed:** M2 S1's device gate, in [device-passes.md](device-passes.md).

## 2026-11-21 — Nightly check report (`codex/check-report`)

- **Result:** Added reconcile counts, per-source check records, coordinated iCloud report storage, and the check-report summary command.
- **Verification:** scripts/check-drift.sh passed: SwiftLint, 95 package tests, the report fixture test, and the iOS and macOS builds. Signed macOS build and codesign entitlement checks passed for CloudDocuments and the Bright Lights ubiquity container.
- **Owed:** check-report's device gate, in [device-passes.md](device-passes.md).

## 2026-11-20 — Screening and the taste record (`effort/screening`)

- **Result:** Added source grouped screening, persistent taste records, and picked versus unscreened projections. Listings now prune 30 days after ending regardless of reaction.
- **Verification:** scripts/check-drift.sh passed: SwiftLint, 91 package tests, iOS Simulator build, and macOS build.
- **Owed:** screening's device gate, in [device-passes.md](device-passes.md).
- **Device gate:** passed on Jon's device report of 2026-11-21, built from `a5feee0` on iPad, iPhone and the checking Mac. The Development schema was imported first (below).
- **Build fix:** the architect added `a5feee0` during the pass. The build-stamp pre-action now creates `DERIVED_FILE_DIR` before writing, so a Mac build into an empty build folder no longer fails at "Write build stamp metadata".
- **Schema:** the architect imported `tasteRecords` into CloudKit Development on 2026-11-20. The live export matched the proposal's base beforehand. Afterwards Development matched the proposal apart from CloudKit's field order, and Production was unchanged.

## 2026-11-20 — Install Bright Lights on the Mac (`codex/mac-installer`)

- **Result:** Added a per-build Git stamp, launch-time login-item restoration, and a verified rollback installer for the checking Mac.
- **Verification:** scripts/check-drift.sh passed: SwiftLint, 85 package tests, and iOS/macOS builds. A signed macOS build also passed build-stamp, codesign, and Development CloudKit entitlement checks.
- **Owed:** mac-installer's device gate, in [device-passes.md](device-passes.md).
- **Device gate:** install and login passed on Jon's device report of 2026-11-20. `scripts/install-bright-lights` installed into `/Applications`. After logging out and back in, the running process was `/Applications/BrightLights.app/Contents/MacOS/BrightLights`, not the Xcode build, so re-registering the login item at launch is enough. The first nightly run from the installed copy passed on Jon's device report of 2026-11-21: Settings on the checking Mac showed **Last household check** from that night.

## 2026-11-20 — Fixing a source from the app (`effort/source-fixes`)

- **Result:** Added app-owned start pages and source flags, with registry reconciliation that preserves both fixes and clears a start page when the registry catches up. Prepared and validated the CloudKit Development proposal for the three synced fields.
- **Verification:** check-drift.sh passed: SwiftLint, 81 package tests, and iOS Simulator and macOS builds.
- **Owed:** source-fixes's device gate, in [device-passes.md](device-passes.md).
- **Device gate:** passed on Jon's device report of 2026-11-20, built from `aafe067`. The Development schema was imported first (below). On iPad, Jon set a source's start page from Capture, flagged sources with notes, and saw the flags on iPhone after sync.
- **Schema:** the architect imported the three `sources` fields into CloudKit Development on 2026-11-20, from a fresh export plus the six new fields. Development matched the proposal afterwards, and Production was unchanged.

## 2026-11-20 — Capture tab (`effort/capture-tab`)

- **Result:** Replaced the Rounds and Browser screens with a Capture tab that keeps one browser page, presents due sources in an inspector and home list, advances with Next, and routes source and ticket actions into Capture.
- **Verification:** scripts/check-drift.sh passed: SwiftLint, BrightLightsLibrary tests (78 tests), and iOS/macOS builds.

## 2026-11-19 — Rounds and browser capture (`m1/s5-rounds-browser-capture`)

- **Result:** Added Rounds with due-source groups and a persistent in-app browser. Browser captures use the shared extraction and listing reconciliation path, record browser provenance, and cache page extraction for the app session.
- **Verification:** check-drift passed: SwiftLint, 75 package tests, and iOS and macOS builds.
- **Owed:** M1 S5's device gate, in [device-passes.md](device-passes.md).
- **Device gate:** passed on Jon's device report of 2026-11-21, run on the Capture tab ([capture-tab](efforts/archive/capture-tab.md)) as Jon held it on 2026-11-20: a full round with **Next** on iPad, DoNYC capturing only on **Capture**, **Tickets** and **Open in browser** landing in Capture, and the iPhone sheet and sync.

## 2026-11-19 — Stays and What’s on (`m1/s4-stays-and-whats-on`)

- **Result:** Added New York stay validation, the pure WhatsOnProjection, adaptive navigation for While we’re here, Coming up and Stays, listing details, and shared reactions. S4 adds no schema columns or migrations.
- **Verification:** scripts/check-drift.sh passed strict SwiftLint, 65 package tests, and iOS and macOS builds.
- **Owed:** M1 S4's device gate, in [device-passes.md](device-passes.md).
- **Device gate:** passed on Jon's device report of 2026-11-21: a tentative stay, reactions and a note on iPad, synced to iPhone with the Booked filter, and the extra day gone once the departure was booked.

## 2026-11-19 — Mac source checker (`m1/s3-mac-checker`)

- **Result:** Added polite scheduled source checks on the Mac, change-only listing upserts, check outcomes, model-call rationing, and CloudKit convergence for seeded Household and Source records. Confirmed Irving Plaza is a single-page source and removed the incorrect Mercury East adapter assignment.
- **Verification:** scripts/check-drift.sh passed all 46 package tests, strict lint, and iOS and macOS builds, including final review fixes for typed checker keys, key removal, and Mercury Lounge pagination. Two live Check all passes covered all 29 automated sources; the second wrote 0 rows. After a fresh-store sync and restart, SQLiteData reported 1 Household, 44 Sources, 867 Listings, 912 server-known records, 0 unsynced records, and 0 pending zone changes.
- **Owed:** M1 S3's device gate, in [device-passes.md](device-passes.md).
- **Device gate:** passed on Jon's device report of 2026-11-20. The Mac holds the checking role, and most of the eligible automated sources ran and wrote listings, which show on the Mac and the iPad. A few sources failed; that follow-up is in [open-questions.md](open-questions.md).

## 2026-11-18 — Bright Lights app scaffold, shared schema, and seeded sources (`codex/m1-s2-app-scaffold-schema-seeded-sources`)

- **Result:** Added the multiplatform app shell, Development CloudKit wiring behind a local opt-in, the household/source/listing/stay/reaction schema, registry reconciliation, and read-only Sources screens. Seed reconciliation preserves check history and converges offline duplicate rows.
- **Verification:** check-drift.sh passed: registry parity, SwiftLint, 18 package tests, and iOS Simulator plus macOS builds.
- **Owed:** M1 S2's device gate, in [device-passes.md](device-passes.md).
- **Device gate:** passed on Jon's device report of 2026-11-19. The Mac and the iPad, installed from Xcode with sync on, each list the sources with no duplicates, and Bowery Ballroom shows the same ID and Household ID on both. The Mac build signs with `com.apple.developer.aps-environment` (checked with `codesign`). The first signed run created the `iCloud.com.jonphillips.BrightLights` container, which unblocked `cktool export-schema` for M1 S3.

## 2026-11-18 — Extraction engine (`m1-s1-extraction-engine`)

- **Result:** Added the BrightLightsExtraction package with JSON-LD, Mercury East, AEG/AXS and Caveat adapters, model fallback, stable page hashing, copied fixtures, and package drift controls.
- **Verification:** scripts/check-drift.sh passed SwiftLint and ten deterministic tests. A live run returned three The Stand listings; titles, rooms, start times and event URLs matched the fixture, and two The Stand West rows were excluded with a warning. A prior run emitted date-only performance starts; those are now rejected with a count warning.

## 2026-11-18 — Event source survey (`codex/source-survey`)

- **Result:** Surveyed all 47 registry sources, documented core source methods and limits, and added bounded fixtures for all 15 automated core routes. Recorded the registry count mismatch and the access/permission limits.
- **Verification:** JSON parses; registry/source counts are 24 core plus 23 other; all 15 automated core routes have fixtures under 100 KB. No build or tests run (research-only dispatch).
