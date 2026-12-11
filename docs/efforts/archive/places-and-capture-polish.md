# Effort — Places and Capture polish

**Status:** Ready · **Summary:** Jon's 2026-12-11 dogfood list: the place action row splits into a planning row and
an information row, Clear gets a red outline, the List filter sorts alphabetically, Neighborhood becomes its own
filter chip with likely neighborhoods first, Capture shows which sources have events ready to review, Settings
replaces Sources in the sidebar and tab bar (Sources moves inside it), and Capture's `…` menu works and reaches the
source's settings. No schema change.

**Implements:** [ADR-0007](../../decisions/0007-places-and-the-check-sheet.md), [ADR-0013](../../decisions/0013-facets-and-labels.md),
[ADR-0005](../../decisions/0005-rounds-and-browser-capture.md); jon-platform `ui-and-platforms.md` § Controls.
Branch `effort/places-and-capture-polish`.

## What Jon saw (2026-12-11)

- **Place detail (Dar Labjha):** "Separate information from planning. Maps and Website on a second row. And the
  visit row: the Interest/Evaluate pulldown, then add to plan, then log visit."
- **Places filters:** "Clear button has a subtle red outline." "List filter: list alphabetically."
- **"Neighborhood should not be buried in labels.** It's fundamental and should be its own button. There are so
  many… a smarter order of places I'm likely to be, then More listed alphabetically."
- **Capture:** "Even more obvious which ones, once visited, can be processed into events."
- **"Invert Settings and Sources.** Settings on the sidebar/tab bar, Sources a row within Settings. From Capture,
  easy to get to that source's settings. The more button on the Capture toolbar is not tappable."

## The work

### A — The place action row becomes two rows

`PlaceActionRow` (`PlaceCard.swift`), used by both the card and the detail, so both change.

**Decisions pinned:**
- **Row 1, planning:** the standing menu (unchanged), then **Add to stay**, then **Log visit**. Same icon-over-caption
  buttons as today. The label stays "Add to stay" (it's what the stay plan calls it everywhere).
- **Row 2, information:** **Maps** and **Website** (Website only when the place has one), leading-aligned, as small
  inline `Label`s (icon beside text, `.caption`, `.secondary` foreground, `.borderless`), so they read as links,
  not actions. 8 pt between the rows.
- `PlaceActionRow` stays one component with the same parameters; only its body changes.

### B — Clear has a red outline

**Decision pinned:** the Places filter bar's **Clear** chip keeps its look and adds
`Capsule().strokeBorder(Color.red.opacity(0.5), lineWidth: 1)`. Its text and icon don't change color.

### C — The List filter is alphabetical

**Decision pinned:** the List menu keeps **Any place** and **On any list** at the top. The lists below the divider
sort by the title the menu shows (`PlaceListShortName.value(for:)`), `localizedStandardCompare`. `PlaceList.order`
doesn't change: other screens use it.

### D — Neighborhood is its own chip

**Decisions pinned:**
- **A Neighborhood menu chip** (`PlaceFilterMenuLabel`, symbol `mappin.and.ellipse`) sits after the List chip and
  before Labels. Its title is "Neighborhood" with none chosen, otherwise the chosen label's **short name**: the part
  before the first "-" (so "SoHo-Little Italy-Hudson Square" reads "SoHo"). Two or more chosen (possible from an
  older stored filter) reads "N neighborhoods".
- **The menu:** **Any**, a divider, the **likely** neighborhoods in the pinned order below, then a **More** submenu
  with every other neighborhood, alphabetical (`localizedStandardCompare`). Items show the full label name with a
  checkmark on the chosen one. Only labels of the facet with `seedKey == .neighborhood` that at least one active place
  carries are listed. If the household has no such labels, the chip is hidden.
- **The pinned order**, a static list in `BrightLightsPlaces` beside a pure ordering function that's unit-tested:
  Greenpoint, Williamsburg, East Williamsburg, Bushwick, East Village, West Village, Greenwich Village, Lower East
  Side, Chinatown, SoHo, Midtown. An entry matches a label whose normalized name (`PlaceLabel.normalized`) equals it,
  or starts with it followed by "-" or a space ("Midtown" matches "Midtown-Times Square" and "Midtown
  South-Flatiron-Union Square"; "Williamsburg" doesn't match "East Williamsburg"). Several matches for one entry sort
  alphabetically. An entry with no matching label is skipped. A label appears once, at its first match.
- **Single select, no new state.** The chip is a view onto the neighborhood labels inside the existing
  `labelFilterRaw`: choosing one removes every neighborhood-facet ID from the set and adds the chosen one; **Any**
  removes them all. Filtering semantics don't change.
- **The Labels chip and sheet leave Neighborhood out:** the Labels count counts only non-neighborhood IDs, and
  `PlaceLabelFilterSheetContent` doesn't list the Neighborhood facet. **Clear** clears both, as today.

### E — Capture shows what's ready to review

`RoundsList` (the "Sources due" inspector, and its sheet on iPhone).

**Decisions pinned:**
- **A "Ready to review" section first**, holding every active source with new listings waiting (the same per-source
  count as `NewProjection`'s groups, which the Review step's badge uses). It leaves Due / Not reading automatically /
  Up to date for as long as it has listings to review, so a source shows once.
- **Each row** ends with an accent capsule, "N to review", and **tapping the row opens its review** (the same
  `ScreenList` route the Review step opens, via `openScreen`), not the source's page. The swipe to mark checked stays.
- `RoundsList` gets what it needs as parameters or by fetching, as it already fetches sources; it doesn't reach into
  `CaptureScreen`'s state.

### F — Settings in the sidebar, Sources inside it

**Decisions pinned:**
- **`AppScreen.sources` becomes `.settings`**, "Settings", `gear`, in the same slot of `sidebarOrder` and `tabOrder`.
  A stored selection of `"sources"` restores to `.settings`.
- **Settings' first section is Sources:** one `NavigationLink` row, "Sources", trailing "N flagged" in `.secondary`
  when any are, pushing `SourcesView`. `SourcesView` loses its Settings toolbar button and sheet.
- `SettingsView` works as a tab root (no Done button or `dismiss` it relied on as a sheet). Nothing else presents it.

### G — Capture's `…` menu works and reaches the source's settings

**Decisions pinned:**
- **The Source actions menu** gains, first, **"*Source name* settings"** (`gear`) for `model.currentRoundsSource`,
  which presents that source's `SourceDetailView` in a sheet (`NavigationStack`, Done to close).
- **Find why the menu won't open.** The likely cause: the `Menu` is empty whenever there's no current source and no
  candidate for the page (or on iPad, where the compact-only Done item is absent), and an empty `Menu` doesn't open.
  Confirm it in the UI test below. Once fixed: with a current source the menu always has the settings item; with no
  current source and no candidates, the menu isn't shown at all rather than shown dead. If the UI test can't
  reproduce a dead button, diagnose in the simulator, at most 10 steps, and say what you found in the PR.

## Tests

- Unit tests for D's ordering function: the pinned order, prefix matching ("Midtown" takes both Midtowns,
  "Williamsburg" doesn't take "East Williamsburg"), skipped entries, More sorted, no duplicates.
- Unit test for D's selection function (choosing replaces neighborhood IDs and keeps other labels; Any removes only
  neighborhood IDs).
- UI test: Places → Neighborhood → choose the fixture's neighborhood → only its places show; the Labels chip doesn't
  count it; Clear restores all.
- UI test: Places → List menu → its lists read in alphabetical order.
- UI test: the sidebar or tab bar has Settings, not Sources; Settings → Sources → the sources list shows.
- UI test: Capture with a source open → Source actions → "*name* settings" → its detail shows.
- UI test, if the fixture can seed a source with new listings: Capture → Sources due → "Ready to review" lists it
  with its count, and tapping it opens the review. If seeding is more than a small change, this check goes to the
  device gate.
- Every fixture is invented: the repo is public.

## Device pass

The completing PR adds this gate to `device-passes.md`:

`- **places-and-capture-polish:** TestFlight, iPad then iPhone. Open a place with a website → the planning row reads
standing, Add to stay, Log visit, and Maps and Website sit on a quieter second row (card and detail). Places →
Neighborhood → Greenpoint first, More alphabetical; choose one → the map narrows and Labels doesn't count it; Clear
has a faint red outline and clears it. List menu is alphabetical. Settings is in the sidebar/tab bar → Sources opens
inside it. Capture → … opens → the source's settings. After capturing a source with new events → Sources due shows
it under Ready to review with its count, and tapping opens the review. Tell the architect what still looks off.`

## Done when

- A through G are in, and the tests above pass.
- The build is green through `quiet-run`, and SwiftLint is clean.
- closeout (ADR-0005 D16).
