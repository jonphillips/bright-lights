# Effort — Labels settings

**Status:** Ready · **Summary:** Make Settings → Labels do what ADR-0013 D7 promises in a way Jon can find: prompts
that say what they're adding, a way to add a loose label, a visible Edit that does something, and a tap on a label
that opens a page for renaming it, moving it, merging it or deleting it. No schema change.

**Implements:** [ADR-0013](../../decisions/0013-facets-and-labels.md) D7; jon-platform `ui-and-platforms.md` § Controls.
Branch `effort/labels-settings`.

## What Jon saw (2026-12-10, Settings → Labels)

- **"The + button says Label but really it's Facet."** The toolbar `+` is "Add facet", but `LabelsSettingsPrompts`
  titles every name prompt "Label" (create facet, rename facet, create label, rename label).
- **"I don't see an affordance to add a loose label."** The Loose section shows only once a loose label exists, and it
  has no Add button. `LabelsSettingsModel.createLabel(_:facetID: nil)` already works.
- **"Edit, the one option in the more menu, doesn't seem to do anything."** `EditButton` sits in `.secondaryAction`,
  so on iPhone it's alone in a `…` menu. Edit mode only affects the Facets section's `onMove`, and those rows already
  draw a fake `line.3.horizontal` handle, so turning Edit on looks like nothing happened.
- **"Not sure how to edit a label (change Sichuan to Szechuan)."** Rename, Merge into…, Move to… and Delete live only
  in the row's context menu (long-press). Tapping a row does nothing.

## The work

### A — Prompts say what they do

**Decisions pinned:**
- The name prompt's title and confirm button come from the destination, as a pure function beside
  `LabelsSettingsModel` (so it's unit-tested):

  | Destination | Title | Button |
  | --- | --- | --- |
  | `.createFacet` | New facet | Add |
  | `.renameFacet` | Rename facet | Rename |
  | `.createLabel(facetID: id)` | New label in *facet name* | Add |
  | `.createLabel(facetID: nil)` | New loose label | Add |
  | `.renameLabel` | Rename label | Rename |

- The prompt's field is prefilled with the current name for a rename and empty for a new one (as today).
- The delete prompt's title names the thing: "Delete *name*?" for a label, "Delete facet *name*?" for a facet. The
  messages stay ("Leaves N places." / "Its labels become loose.").
- Remove `Destination.mergeLabel` and `.moveLabel`: nothing sets them.

### B — Loose labels can be added

**Decisions pinned:**
- The **Loose** section always shows, after the facet sections, and ends with **Add loose label** (`plus`), the same
  style as each facet's **Add label**. With no loose labels it holds only that button.
- Its footer reads: "Labels outside any facet, such as takeout or date night."

### C — Tapping a label opens its page

**Decisions pinned:**
- **Every label row is a `NavigationLink`** to a new `LabelDetailView` (in `LabelsSettingsView.swift` or its own file),
  pushed in Settings' stack. The row keeps its name and count. The context menu and the swipe-to-delete stay as the
  accelerators (house rule: row actions in the context menu and swipe), and they call the same model methods as the
  page.
- **The page**, titled with the label's name:
  1. **Name:** a `TextField` showing the name, saved on submit and when focus leaves, through `renameLabel`. An empty
     name reverts. A name taken in the same facet raises today's "A label with that name exists" → Merge alert.
  2. **Facet:** a `Picker` (menu style, `chevron.up.chevron.down`) listing the facets in order, then **Loose**, with the
     current one selected. Choosing one calls `moveLabel`. A clash raises the same Merge alert.
  3. **Places (N):** the names of the places carrying it, sorted, read-only. Empty reads "No places yet."
  4. **Merge into…:** a menu of the household's other labels, grouped by facet then Loose. Choosing one merges (the
     existing `mergeLabel`, which also repoints lenses) and pops back to Labels.
  5. **Delete label** (destructive) with the existing confirmation, then pops back to Labels.
- The page uses the existing `LabelsSettingsModel` (pass it in, or make one for the page; don't add a second write
  path). It reads the label live, so if a merge on another device removes it, the page pops back.

### D — Facets and Edit

**Decisions pinned:**
- **Remove the fake `line.3.horizontal` glyph** from facet rows.
- **Tapping a facet row opens the Rename facet prompt** (the edited value is the control). The context menu keeps
  Rename, Delete (non-seeded), and on Mac Move Up / Move Down.
- **Edit leaves the `…` menu:** a visible `EditButton` in the toolbar beside `+` (iOS only, as today). In edit mode the
  Facets section shows the system's reorder handles, and a non-seeded facet shows the system's delete control, routed
  through the existing confirmation (`onDelete` sets `.deleteFacet`; it never deletes directly). Seeded facets show
  "Default" and no delete control (`deleteDisabled`). Label rows don't change in edit mode: they already swipe.
- The Facets section's footer reads: "Facets appear in this order everywhere. Tap Edit to reorder." (The vocabulary's
  facet order drives the label picker, the Labels filter, the place detail and the lens editor.)

## Tests

- Unit test for A's title and button function, every row of the table.
- UI test: Settings → Labels → Add loose label → "takeout" → Add → it shows under Loose.
- UI test: tap the Cuisine label "Sichuan" → change the name to "Szechuan" → back → the row reads Szechuan and its
  count is unchanged.
- UI test: on that page choose Facet → Loose → back → it shows under Loose.
- UI test: `+` → the prompt is titled "New facet".
- Model tests for anything new in `LabelsSettingsModel`. Every fixture is invented: the repo is public.
- **Fix the UI-test fixture first.** `seedResponsivenessUITestData` (`BrightLightsApp.swift`) upserts its own
  "Cuisine" and "Neighborhood" facets with no `seedKey`, beside the vocabulary the app seeds, so the label picker
  and Labels settings show each facet twice (one empty). Hang the fixture labels on the seeded facets (look them up
  by `seedKey`) instead of creating new ones. The app itself can't make the duplicate: `createFacet` returns the
  existing facet for a taken name.

## Device pass

The completing PR adds this gate to `device-passes.md`:

`- **Labels settings:** TestFlight, iPhone. Settings → Labels: + says New facet; add a loose label from the Loose
section; tap a label → rename it, move it to another facet, back → both show; Edit (visible, not in a … menu) shows
reorder handles on Facets. On iPad, confirm the renamed label shows in the Places Labels filter. Tell the architect
what still looks off.`

## Done when

- A, B, C and D are in, and the tests above pass.
- The PR has before and after screenshots of Labels (iPhone) and the new label page.
- The build is green through `quiet-run`, and SwiftLint is clean.
