# Effort — Labels for a whole list

**Status:** Ready · **Summary:** Importing a list labels its places in one go. Each review row shows its
Neighborhood from NYC's map, a switch **Add neighborhoods** (on by default) accepts them all, and a **Labels for
every place** row adds labels Jon chooses to every place he imports. **Label places…** on a list does the same for a
list already imported. The list remembers nothing, and a Neighborhood a place already has is never replaced. No
schema change.

**Implements:** [ADR-0013](../../decisions/0013-facets-and-labels.md) Amendment 2. Branch `effort/list-labels`.
**Builds on:** `ListImportModel` / `ListImportReviewView`, `PlaceListOperations.importList`, `PlaceLabelOperations`,
`LabelPickerModel`, `NYCNeighborhoods` and `LabelSuggestions.neighborhood(name:vocabulary:)`, and `ListsView`.

## The work

### A — One bulk write, in `BrightLightsSchema` (tested)

`NYCNeighborhoods` lives in `BrightLightsPlaces`, which `BrightLightsSchema` can't import, and `importList` is in the
schema module. So the write takes the lookup as a function, `neighborhoodName: (Double, Double) -> String?`, and
`BrightLightsPlaces` passes `NYCNeighborhoods.name(at:longitude:)`. Tests pass a fixed lookup.

1. **`PlaceListLabeling`**, a value Jon builds in a sheet or the review: `addNeighborhoods: Bool` and
   `labelIDs: [UUID]` (existing labels, after the picker has created any new one).
2. **`PlaceLabelOperations.applyBulk(_:to placeIDs:, householdID:, neighborhoodName:, authorID:, now:, ids:, in db:)`**, in the
   caller's transaction:
   - **Neighborhoods:** for each place with no label in the Neighborhood facet (through `survivorIDs`, as
     `PlaceLabelSuggestionOperations.context` reads it), call `neighborhoodName` with its coordinates. No name
     (outside NYC, a park, an airport) means skip. A name matching a Neighborhood label (normalized) assigns that
     label. A name with no label creates it in the Neighborhood facet with `createLabel`, once per name per call,
     then assigns it. Assigning uses plain `assign`, never `replacingFacet`, because the place had none.
   - **Chosen labels:** each assigned to each place with `assign`, which already skips an existing assignment. A
     chosen label in the Neighborhood facet follows the same rule: skip a place that has a Neighborhood.
   - Returns a summary: places that got a Neighborhood, by name; places skipped because they already had one;
     places with no map name; how many places got each chosen label.
3. **`PlaceListLabeling.preview(places:assignments:vocabulary:neighborhoodName:)`**, pure: the same breakdown before writing, so
   both screens can show "Greenpoint 22 · Williamsburg 3 · New: Long Island City 1 · 2 already have one · 1 none".
   The write and the preview share one function that decides each place's Neighborhood, so they can't disagree.

### B — In the import review

4. **Each row shows its Neighborhood** under the address, from the matched place's coordinates: the name, "New:
   Name" when there's no such label yet, or nothing. For a saved place that already has a Neighborhood, show that
   one, in secondary text.
5. **A Labels section** before **Review entries** (after **List** on a first import, after the "Updating …"
   section on an update):
   - **Add neighborhoods**, a `Toggle`, on by default, with the preview's breakdown under it as its caption.
   - **Labels for every place**, a row reading "None" or the chosen labels' names. A tap opens the label picker in
     a choosing mode (item 7). Removing one is a tap on it in the picker, as today.
6. **Import writes the labels in the same transaction as the list.** `ListImportModel.importButtonTapped` passes
   the labeling and the lookup to `PlaceListOperations.importList`, which calls `applyBulk` with the place IDs it resolved. On an
   update, those are the new entries' places only, never the ones that update without review. Skipped rows get
   nothing.

### C — The picker can choose without a place

7. `LabelPickerModel` gets a second mode: choosing labels into a set instead of toggling a place's assignments.
   Model it as an enum the model is created with (`.place(UUID)` or `.choosing`), not a flag. In choosing mode,
   a tap adds or removes the label from the set the sheet hands back. **Create "…"…** still creates the label
   (that's a write Jon asked for) and adds it to the set. Neighborhood labels can be chosen here, one at most, like
   the place picker.

### D — On a list already imported

8. **Label places…** (`tag`) in a list's context menu in `ListsView`, after **Add list photos**, and in the list
   detail's toolbar. It opens a sheet with the same Labels section as B5, over every place whose entry hasn't left
   the list, and **Apply** writes it with `applyBulk` in one transaction. Then the sheet shows the summary from A2
   and **Done**. Add the sheet as a `ListsModel.Destination` case.

## Tests

- The preview and the write agree on fixtures: a place in one NYC neighborhood, one across a boundary, one with a
  Neighborhood already (skipped, not replaced), one outside NYC (none), and a map name with no label (created once
  even when three places need it).
- Chosen labels: added alongside existing labels, an existing assignment untouched, a chosen Neighborhood skips a
  place that has one.
- Import: with the switch on, new places and saved places without a Neighborhood get one, in the same transaction
  as the entries. With it off, none do. On an update, only the new entries' places are labeled.
- The picker's choosing mode adds, removes and creates without touching any place.
- Fixtures use invented place names; coordinates may be any NYC point.

## Not in this effort

- Labels stored on a list, or applied by a later update on their own (Amendment 2, item 3).
- Multi-select on Places.
- Model suggestions in bulk. The labeling pass in Settings covers them.

## Done when

- The tests above pass, the build is green through `quiet-run`, and SwiftLint is clean.
- No simulator driving and no screenshots: the device gate below is Jon's.

## Device gate (Jon)

On TestFlight on the iPad:
1. Open the Greenpoint list and choose **Label places…**. The breakdown names Greenpoint for most places, and maybe
   a neighbor or two. **Apply**, then open three places: each has its Neighborhood.
2. Import a new list. Rows show Neighborhoods, the switch is on, and choose a loose label such as "cheap eats" for
   every place. After the import, the places carry both, and the iPhone shows the same within a minute or two.
3. Give one place a different Neighborhood by hand, then run **Label places…** on its list again. It keeps yours.
