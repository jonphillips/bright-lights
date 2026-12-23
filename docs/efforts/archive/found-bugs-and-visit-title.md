# Effort — Two found bugs fixed, and the tab says which visit it shows

**Status:** Ready · **Summary:** `gates-to-tests` found two app defects (#223, #224): a day chip doesn't scroll the
trip list to a day below the fold, and `find_places` can't return untried places on several lists in tally order.
Both get fixed with the test that failed. The tests the same PRs couldn't write get written, so M14 and several-lists
shrink. And the "While we're here" tab is titled **Current visit** during a stay and **Next visit** otherwise. One
dispatch.

**Implements:** jon-platform `docs/agent-collaboration.md` § Conventions, "A found bug has one home" (jon-platform
#382), and § Device gates, "A step a test can prove leaves the gate". Branch per `start-dispatch`.
**Origin:** the findings in #223 and #224, which nothing tracked until a status sweep on 2026-12-22. The title is
Jon's, the same day: "The While We Are Here menu tab title should either be Next Visit when our location is not in
New York City, or Current Visit when our location is in New York City." Asked whether "in New York" means the phone's
location or the stay's dates, he chose the dates: the title then always matches what the tab shows.

## Decisions pinned in this plan

1. **The chip scrolls its day to the top.** On the landscape iPad, tapping any day chip in the trip plan
   (`BrightLights/StayPlanView.swift:548`) scrolls that day's header to the top of the list, including a day below
   the fold, as well as framing its pins. #224's reproduction is the test: a stay whose second day has ten options,
   tap the last day's chip, and assert the last day's header is hittable at the top of the list. It goes in
   `BrightLightsUITests/StaysUITests.swift` with an invented seed. Find the cause and fix it there. Don't
   paper over it with a delay.
2. **`find_places` takes `several_lists: true`.** It keeps only places on two or more of our lists and orders them by
   their `several_lists` position (most lists first, the same order as Lists → On several lists), not by name, and
   the 40-place cap applies after that order. With `not_yet: true` it returns the untried ones in that order. The
   tool's description names the filter, and the server instructions' line on several lists says to use it. Test in
   `BrightLightsMCP/Tests/BrightLightsMCPTests/`: 41 invented places on several lists, the top one alphabetically
   last, so it comes back first, and `not_yet` drops a tried one. The existing "first 40 of 41" assertion
   (`BrightLightsMCPTests.swift:154`) stays true for the unfiltered call.
3. **The tab's title follows what it shows.** One pure property, `WhatsOnProjection.WhileHere.title`:
   `"Current visit"` for `.here`, `"Next visit"` for `.next` and `.noStay`. The sidebar row, the tab bar item, and
   each navigation title (`AppContainer.swift:256`, `StayPlanView.swift:299`, the `.here` group's title in
   `WhatsOnProjection.swift:110`) read that property from the same projection the screen builds. Nothing else
   computes it. It changes at New York midnight on a stay's arrival and departure days, as `.here` does today. The
   `AppSection.whileHere` case keeps its name and its `moon.stars` symbol. Tests: a schema test for each of the three
   cases in `WhatsOnProjectionTests.swift`, and the UI tests' `selectSidebar("While we're here")` calls follow their
   seed (a seeded current stay → "Current visit").
4. **Write the tests #223 and #224 couldn't.**
   - **several-lists (b), (c):** extend the several-lists UI seed with a tried place on several lists. Not yet
     leaves only the untried places, and the map's pins are the same set (assert through the map's pin
     accessibility identifiers, as `StaysUITests` does for the trip map).
   - **calendar (h):** Settings → Errands and calendar → **Read from** off → the stay plan shows one setup line and
     its other rows remain (`SettingsView.swift:670`). The calendar line no longer asks for it (this plan rewrote it).
5. **Gate text changes only as pinned, and only when covered.** When D1's test passes, replace **M14**'s line with
   the text below. When D4's two several-lists tests and D2's test pass, replace **several-lists**'s line with the
   text below. A test that fails against `main` before the fix is expected for D1 and D2. Any other failing test is a
   bug: `closeout --bug` (until jon-platform's `bugs-have-a-home` lands, write the line in `docs/bugs.md` under
   `## Open` by hand, in that brief's D1 shape), and that line stays whole. Then, in every remaining line of `docs/device-passes.md`,
   replace "While we’re here" (either apostrophe) with "Next visit" in M14 and trip-map-labels, "Current visit" in
   getting-home, and "the visit tab" elsewhere.

   **M14:** `- **M14:** (feel) TestFlight, iPad then iPhone, between stays, with a few places pinned to days of the next stay. Next visit → the map beside the days. Stays → each upcoming card's day boxes show at most two lines and an options count. On iPhone → Next visit shows the same days → the map button → tap a pin → the bar names it → tap the bar → its detail opens → Stays’ boxes wrap and the summary fits. Tell the architect whether the options read right under what’s fixed, whether the map earns the space, whether anything you used Coming up’s stay groups for is missing, and whether you can read the next months’ shape at a glance. (Replaces M14 S1, S2, S3 and S4.) ([M14](milestones/archive/M14-the-trip-and-the-season.md))`

   **several-lists:** `- **several-lists:** (feel) TestFlight, iPad → Lists → On several lists → tell the architect whether the order looks right, and whether a place you know is on two lists is missing (it may be two places that need Same place as…). After the next mini install, ask the chat "which places on several of our lists haven't we tried?" → it names the same places as the app, in the same order. ([brief](efforts/archive/several-lists.md))`

## Done when

- D1's UI test fails on `main` and passes on the branch; the PR says what the cause was.
- D2's MCP test passes; the tool schema and instructions name `several_lists`.
- D3's three schema cases pass; the sidebar on iPad and the tab bar on iPhone read the title. No string literal
  "While we're here" remains in `BrightLights/` or `BrightLightsLibrary/Sources/`.
- D4's tests pass, each cited in the PR body with `file:line`.
- `docs/device-passes.md` matches D5 exactly; `docs/PRODUCT.md`'s first section names the tab by its two titles.
- `scripts/verify` passed, and `ran --required` passes (closeout runs it).

## Device pass

None new. Every step here passes or fails on one device with local data, so tests carry it. The chat step stays in
several-lists because only a real model round trip proves it.

## Out of scope

- The M14 (e) two-line cap on Stays' day boxes, still uncovered.
- Renaming `AppSection.whileHere` or other code identifiers.
- Using the device's location. Jon chose the stay's dates (Origin).

## Dispatch ledger

- [x] Dispatch 1 — chip scroll, `find_places` several lists, the visit title, and the missing tests
