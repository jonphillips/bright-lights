# Effort — List cleanup: merge two places, and put a place on a list by hand

**Status:** Dispatched · **Summary:** **Same place as…** merges a duplicate place into the one we keep: its list
entries (with their stars and blurbs), visits, labels, pictures and stay-plan picks move over, and the copy is
deleted, all in one write. **Add to list…** puts a place on a published list with what the list says about it, and
**Edit Entry…** (which replaces Edit Rating…) edits any entry. No schema change.

**Implements:** [ADR-0007 Amendment 1](../../decisions/0007-places-and-the-check-sheet.md#amendment-1--two-places-that-are-one-proposed-2026-12-15);
[ADR-0011 Amendment 5](../../decisions/0011-place-lists.md#amendment-5--putting-a-place-on-a-list-by-hand-proposed-2026-12-15).
Branch `effort/list-cleanup`.
**Model:** `PlaceOperations` (`BrightLightsSchema/Place.swift`): `deletePlace` is the list of place-keyed tables.
`PlaceListOperations` (`converge`, `setRating`) and `PlaceListSurvivors.entriesBySurvivor` (`PlaceList.swift`).
`PlaceDetailView` and its `editForm`, `membershipEntry` (`BrightLights/PlacesView.swift`). The list rows'
`.contextMenu` and the `.editRating` destination (`BrightLights/ListsView.swift`). `MapPlacePicker`.

## Why

Jon's Michelin import left two places for one restaurant, with the stars on the copy, and missed The Four Horsemen
entirely. There's no way to join two places, and an entry can only be written by an import.

## The work

### A — One coalescing rule for two entries (refactor first)

`converge` and `entriesBySurvivor` each build a merged `PlaceListEntry` inline with the same rules. Lift them into one
function in `PlaceList.swift`, `PlaceListEntry.coalesced(keeping current: PlaceListEntry, with other: PlaceListEntry,
id:listID:placeID:updatedAt:)`:
- The current entry's non-nil values win, and `other` fills the nils: rank, rating, details, address, blurb, page.
- `nameAsListed` is the current entry's.
- `firstSeenOn` is the earlier of the two.
- `leftOn` is nil if either is nil, else the earlier.
- `mentions` is the larger, and nil when it's zero.

Both call sites use it, and their tests pass unchanged.

### B — `PlaceOperations.merge`

`merge(_ copyID: Place.ID, into keptID: Place.ID, now: Date, in db: Database) throws`. It runs in the caller's
write. It throws if the IDs are equal, either place is missing, or the households differ.

1. **The kept place's fields** (ADR-0007 Amendment 1 D3 and D4):
   - A nil or blank value on the kept place takes the copy's: `address`, `mapItemIdentifier`, `websiteURL`,
     `bookingURL`, `bookingWindow`, `dossier`, `priceLevel`, `businessStatus`, and `hours` as one value (all five
     hours columns come together).
   - `meals` is the union.
   - `note`: the kept one, or the copy's if the kept one is blank. If both are set and differ, the kept note, a blank
     line, then the copy's.
   - `standing`: the copy's when the kept place is `.toTry` and the copy's isn't. Otherwise the kept place's.
   - `when` and the season fields stay the kept place's.
   - `updatedAt = now`.
2. **Visits:** set `placeID` to the kept place's.
3. **Pictures:** set `placeID`. Their `position`s follow the kept place's last, in their old order.
4. **Labels:** for each of the copy's assignments, insert `PlaceLabelAssignment.id(placeID: kept, labelID:)` if it's
   missing, keeping `authorID` and `createdAt`. Then delete the copy's assignment.
5. **List entries:** for each of the copy's entries, if the kept place has an entry on that list, upsert
   `coalesced(keeping: keptEntry, with: copyEntry, …)` under the kept entry's ID. Otherwise insert the copy's entry
   under `PlaceListEntry.id(listID:placeID: kept)` with `placeID` = kept. Delete the copy's entry either way.
6. **Stay-plan items:** the same move-or-join under `StayPlanItem.id(stayID:placeID: kept)`. On a join, the kept
   item's `day` and `meal` win and the copy's fill the nils.
7. **Delete the copy** with `deletePlace`.

Also add `PlaceOperations.mergePreview(_ copyID:, into keptID:, in db:) -> PlaceMergePreview`, a read. It counts the
copy's list entries (with their lists' short names), visits, labels, pictures and stay-plan items, for the
confirmation.

### C — Same place as…

- **Where it is:** in `PlaceDetailView`'s edit form, in the section with **Delete place**, as **Same place as…**
  (`arrow.triangle.merge`). A list row's context menu has it too.
- **The picker** is a sheet listing the household's other places, nearest to this place first. Each row shows the
  name, address, distance ("120 ft", "0.4 mi") and the list badges. A search field filters by name
  (`PlaceNameNormalization`). The distance and the order come from a pure function in the library.
- **The confirmation** is a `confirmationDialog` naming what moves, from the preview, for example "Michelin ★ entry,
  2 labels, 1 picture move to The Four Horsemen. This copy is deleted." It has two actions: **Keep *picked place***
  (the current place merges into it) and **Keep this one** (the picked place merges into the current one), plus
  Cancel.
- **After a merge,** a detail or dossier showing the deleted place closes, and the kept place's detail opens.

### D — Add to list… and Edit Entry…

1. **Library, in `PlaceListOperations`:**
   - `PlaceListEntryFields`: `nameAsListed`, `rank: Int?`, `ratingAsListed`, `detailsAsListed`, `blurb` and
     `pageURL`. Optional strings are trimmed, and blank becomes nil. A blank name throws.
   - `addEntry(_ fields:, placeID:, listID:, now:, in:)` throws for a crowd list (`coverage != nil`) or a list in
     another household. The ID is `PlaceListEntry.id(listID:placeID:)`. An existing entry, current or left, is
     updated with the fields, and its `leftOn` is cleared. A new one gets `firstSeenOn` = today
     (`StayRules.normalized`). `pageURL` is stored canonical, and nil when it's the list's own page.
   - `editEntry(_ entryID:, fields:, now:, in:)` writes the same fields. Remove `setRating`, and move its tests onto
     `editEntry`.
   - `PlaceListPages.pages(of list:, entries:) -> [String]`: the list's own canonical page first, then the distinct
     entry pages, by their earliest `firstSeenOn`.
2. **The form,** `ListEntryEditor`, is a sheet used for both actions. It holds:
   - **Name as listed**, with the footer "As the list prints it. Updating the list finds this entry by this name."
   - **Page**, shown only when `pages` has more than one. Each option reads "Page 1", "Page 2" and so on, with the
     URL's path as a subtitle.
   - **Rank,** a number field.
   - **Rating,** prompt "★, 8.4, 4.5/5".
   - **Details.**
   - **Blurb,** a multi-line field.

   Save is disabled while the name is blank.
3. **The entry points:**
   - **Place detail, Lists section:** shown whenever a published list exists. It ends with **Add to list…**, a menu
     of the published lists that have no current entry for this place. Picking one opens the form, prefilled with the
     place's name.
   - **A list's screen:** the toolbar's menu gains **Add a place…**. Its picker has our places by name with a search
     field, then **Find in Apple Maps…** (`MapPlacePicker`). A new Apple Maps place is added through
     `PlaceOperations.add` as `.toTry(.someday)` with its Apple Maps kind, as an import adds one. Then the form opens.
     Places already current on the list are dimmed and can't be picked. Hidden on a crowd list.
   - **A list's row:** **Edit Rating…** becomes **Edit Entry…** and opens the form with the entry. The `.editRating`
     destination and its alert go.

## Tests (package)

- `coalesced`: each rule in A, and `converge` / `entriesBySurvivor` give the same results as before.
- Use an invented fixture: "Lantern Room" kept (tried, our place; 2 visits; label Wine; no Apple Maps ID) and a copy
  "The Lantern Room" (to try someday; Apple Maps ID; on the invented "Glow Guide" with rating ★★ and a blurb; label
  Wine and label Late; 1 picture; pinned to a stay).
  - After the merge, the kept place has the Apple Maps ID, standing tried/our place, 2 visits, labels Wine and Late
    (one Wine assignment), the picture after its own, the Glow Guide entry with ★★ and the blurb under the kept
    place's derived ID, and the stay pin. The copy and all its rows are gone.
  - Both on Glow Guide: one entry. The kept place's name as listed is kept, and the copy's rating fills a nil.
    Current if either was.
  - Kept to try, copy not for us: not for us. Kept tried, copy to try: tried.
  - Notes: both set, joined with a blank line. Kept blank: the copy's.
  - Same ID, a missing place or another household: throws, and nothing is written.
  - `mergePreview` counts.
- The nearest-first order and distance text for the picker.
- `addEntry`: a new entry is current with today's first-seen. A left entry comes back. A crowd list throws. A blank
  name throws. The list's own page is stored nil, and another page canonical. Then a re-import of that page that reads
  the same name keeps it, and one that doesn't marks it left.
- `editEntry`: blanks clear and the name is required.
- `PlaceListPages.pages`: the order.

UI test: a seeded invented list and two places → Same place as… → Keep → one place remains, on the list. Then Add
to list… on a place → fill the form → the row is on the list with its rating.

## Not in this effort

- Finding duplicates automatically (ADR-0007 Amendment 1, rejected).
- Undoing a merge.
- Why the Michelin reading missed The Four Horsemen. If Jon's next re-import of page 2 misses it again, that's a
  reading bug for a separate brief, and he'll see it in the review as leaving.

## Done when

The tests above pass, the build is green through `quiet-run`, and SwiftLint is clean. Then closeout (ADR-0005 D16),
appending the device gate below.

## Device gate (Jon)

TestFlight, iPad:

1. Open the duplicate restaurant's copy (the one on Michelin) → Edit → **Same place as…** → pick the original
   (it's near the top) → the dialog names the Michelin entry → **Keep** the original. Only the original remains,
   with the stars and blurb in its Lists section and its own visits and standing.
2. Lists → Michelin → **Add a place…** → The Four Horsemen (from our places, or Find in Apple Maps) → Page 2 →
   rating ★, paste the blurb → Save. It's on the list, and the score counts it.
3. Capture → Michelin page 2 → **Update list**. The original is updated, not added again. Tell the architect if
   The Four Horsemen is listed as leaving.
4. On Wendy's phone, the merged place shows once.
