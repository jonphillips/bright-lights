# Effort — A list on several pages

**Status:** Dispatched · **Summary:** Capture gets **Add page to list…**, which reads the current page into a
published list Jon picks. Each entry records its page in a new synced column, `placeListEntries.pageURL`. Any of a
list's pages offers **Update list**, and re-importing a page retires only that page's entries. Michelin's two-page
starred guide becomes one list of 71.

**Implements:** [ADR-0011 Amendment 4](../../decisions/0011-place-lists.md#amendment-4--a-list-on-several-pages-2026-12-15).
**Model:** `PlaceListOperations.importList` / `reconcileEntries` / `makeEntry` / `converge` and
`PlaceListPageIdentity` (`PlaceList.swift`), `CaptureListAction`, `ListImportModel.prepareReimport` / `leftEntries` /
`importButtonTapped`, `ListReadPurpose` and `ListImportPayload` (`BrightLights/BrowserModel.swift`),
`captureListButton` (`BrightLights/CaptureScreen.swift`), `ListImportReviewView`.

## Why

A list's page URL is its identity (ADR-0011 D1), so Michelin's `…/all-starred/page/2` imports as a second list with
its own score. Re-importing it into the first list would be worse: `reconcileEntries` marks every entry the reading
lacks as left, so page 2 would retire all of page 1.

## The work

1. **Schema.** Migration "Add list entry pages v21" adds `pageURL TEXT` (nullable) to `placeListEntries`, and
   `PlaceListEntry` gains `pageURL: String?` (init default `nil`). Add `placeListEntries pageURL` and its
   `sqlitedata_icloud_userModificationTime_pageURL` to `cloudkit-expected-fields.txt`. Nil means the list's own page.
   A stored value is always canonical (`PlaceListPageIdentity.canonical`).
2. **Which page an entry is on.** Add `PlaceListPages` in `PlaceList.swift`:
   - `page(of entry: PlaceListEntry, in list: PlaceList) -> String` gives `entry.pageURL ?? canonical(list.pageURL)`.
   - `list(for pageURL: String, lists: [PlaceList], entries: [PlaceListEntry]) -> PlaceList?` canonicalizes the URL,
     then returns the oldest list (`PlaceList.order`) whose own page matches. Failing that, it returns the oldest list
     with an entry whose `pageURL` matches, counting left entries too.
3. **`importList` finds the list by any of its pages.** It gains `addingTo targetListID: PlaceList.ID? = nil`. It
   resolves the list in this order: `PlaceListPages.list(for:)`, then the target list (which must exist in the
   household and have no `coverage`), then a new list. Adding to a list never changes its title, publisher or
   `pageURL`.
4. **Reconcile one page.** In `reconcileEntries`, let `page` be the canonical URL being read.
   - `makeEntry` writes `pageURL` as nil when `page` equals the list's own canonical page, else `page`. A crowd
     import always writes nil.
   - The left pass only considers rows where `PlaceListPages.page(of: row, in: list) == page`. Everything else about
     it is unchanged.
   - An existing entry on another page that the reading contains is updated and moves to `page`. It isn't duplicated,
     since entry IDs are `(listID, placeID)`.
5. **Convergence keeps the page.** In `converge`, a coalesced entry takes `current.pageURL ?? entry.pageURL`, and a
   moved entry keeps its own.
6. **Capture.**
   - `CaptureListAction.action(for:among:)` takes the entries as well and uses `PlaceListPages.list(for:)`. A page
     that belongs to a list gets `.update(list)`, as now.
   - On a page that's no list's, when any published list (`coverage == nil`) exists, the **Import list** button
     becomes a menu with **Import as new list** and **Add page to list…**. With no published list, it stays a button.
   - **Add page to list…** shows a picker of the published lists, by title. Choosing one starts a read with a new
     `ListReadPurpose.addPage(PlaceList.ID)`. It's the import path, and `ListImportPayload` carries the target ID.
7. **Review.** `prepareReimport` takes an optional target list. It uses the target when the page matches no list,
   and otherwise finds the list with `PlaceListPages.list(for:)`. The review's header reads "Adding a page to
   <title>" in place of the title and publisher fields. `leftEntries` lists only entries on this page (item 4's
   rule), so the review never warns that another page's entries will leave. `importButtonTapped` passes the target to
   `importList`.

## Tests (package)

- Migration: `pageURL` exists and is nullable, and existing rows read nil.
- `PlaceListPages.list(for:)` finds a list by its own page, by an entry's page (a left one too), ignores query and
  trailing slash, and returns nil for an unknown page.
- Invented "Lantern Guide" fixture, page A with 3 places and page B with 2:
  - Importing A, then B with `addingTo: A`, gives one list of 5. B's entries store B's canonical URL, and A's store
    nil.
  - Re-importing A with the same 3 marks none left. Re-importing A without one marks only that one left.
  - Re-importing B (no target) updates the same list.
  - A place that moves from A to B: re-import B with it, then A without it. It's on B and not left.
  - An `addingTo` a crowd list, or a list in another household, makes a new list instead.
  - A crowd re-import still never marks left, and writes nil pages.
- `converge` keeps a loser's page on a moved entry.
- `CaptureListAction`: page B of a list gives `.update`.
- `ListImportModel`: with a target, `leftEntries` lists only the target page's missing entries, and the import lands
  in the target list.

## Not in this effort

- **Merge into…** for two lists that already exist (Amendment 4 rejects it).
- Listing a list's pages in its header. **Open page** still opens the first page, which links to the rest.
- Detecting "page 2" from the URL or the page's links.

## Done when

`scripts/check-drift.sh` passes, and `pageURL` is in `cloudkit-expected-fields.txt`. Then closeout (ADR-0005 D16),
appending the device gate below.

## Device gate (Jon)

First deploy `placeListEntries.pageURL` to Production. Then TestFlight, iPad:

1. If Michelin's page 2 is its own list, delete it on the Lists screen.
2. Capture → `…/all-starred/page/2` → **Import list** menu → **Add page to list…** → Michelin. The review reads
   "Adding a page to …" and lists page 2's restaurants. Nothing is listed as leaving. Import.
3. Lists → Michelin holds every restaurant from both pages (71 today), and the score counts all of them.
4. Capture → page 2 again. The button reads **Update list**. Update: nothing leaves.
5. Capture → page 1 → **Update list**. Nothing leaves, and no page-2 restaurant moves to *Formerly on the list*.
