# Effort — A list is one list on every device

Status: Ready
Summary: Two `placeLists` rows for the same page (canonical URL) merge into the oldest, with their entries, wherever labels already converge. The Lists screen and the chat helper show one list per page, even before the merge has run.

## Why

On 2026-12-08, during M7 S1b's device pass, ChatGPT reported "two identical Infatuation lists" and two list
memberships for each restaurant on them. The data agrees. "The Best Restaurants In Greenpoint" exists twice in
Production, with the same `pageURL` and 20 entries each. One was created 2026-12-02 and the other 2026-12-06,
re-imported 2026-12-07.

`PlaceListOperations.importList` already matches an existing list by `PlaceListPageIdentity.canonical` and picks the
oldest, so one device never creates a second. The second came from a device that didn't have the first yet. That
is jon-platform `persistence-and-sync.md` law 3. Logical uniqueness needs a code-level upsert, which lists have, and
also a dedup-on-read rule and a cleanup pass, which they don't. Labels and facets already have both
(`PlaceLabelOperations.converge`).

## Decisions

1. **The key is the household plus the canonical page URL** (`PlaceListPageIdentity.canonical(pageURL)`).
   **The survivor** is the first by `PlaceList.order`: `createdAt`, then `id.uuidString`. That order is total, so
   every device picks the same one.
2. **`PlaceListOperations.converge(householdID:now:in:)`** merges each group into its survivor, in one
   transaction:
   - The survivor's `title`, `publisher`, `pageURL` and `shortName` stay. A `shortName` the survivor lacks takes
     the first loser's, in order. `importedAt` takes the latest in the group.
   - **Entries are repointed before any list is deleted** (law 3). Take a loser entry for a place the survivor
     has no entry for: it moves to the survivor (`listID`, `updatedAt`).
   - Take a loser entry for a place the survivor already has: the survivor's entry stays. Each of its nil fields
     (`rank`, `detailsAsListed`, `addressAsListed`, `blurb`, `ratingAsListed`) takes the loser's value, and
     `firstSeenOn` takes the earlier date. `leftOn` stays nil if either entry is current.
   - Then the losers are deleted, and `ON DELETE CASCADE` takes their leftover entries. A comment at the delete
     says so, per law 3. `placeListEntries` is the only table that references a list (checked 2026-12-08).
3. **It runs where labels converge:** right after `PlaceLabelOperations.converge`, in the launch bootstrap and in
   `reconcileHouseholdAndSync` in `BrightLightsApp.swift`. `importList` runs it before matching too, so an import
   never lands on a loser. Read paths never write (law 3's last bullet).
4. **Reads show one list per page before the merge runs.** Duplicates arrive by sync and stay until the next launch
   or reconcile, so reads dedupe too: a list whose key matches an earlier list in `PlaceList.order` is skipped,
   and its entries count toward the survivor, one per place. This applies to:
   - the Lists screen (`ListsView` and its model);
   - the helper's `list_lists`, which drives its score and `of` count;
   - `find_places`' list filter and the list memberships each place returns, which become one per list per place;
   - the places map's "On a list" filter and list badges.

   Keep one shared function, in `BrightLightsSchema`, that maps lists to survivors. The writer and every reader
   use it.

**Not in this effort:** finding which device made the 2026-12-06 copy, and any change to how imports fetch.

## Dispatch — one PR

Branch `effort/list-convergence`.

### The work

1. The survivor function and `converge`, per D1–D2, in `BrightLightsSchema`.
2. Wiring per D3.
3. The readers per D4.

### Tests

Seed duplicates, per law 3. In `BrightLightsSchema`, with invented lists and places:

- Two lists with the same canonical URL (one with a trailing slash or tracking query) and different `createdAt`
  converge to the older one. Its title stays, and its missing `shortName` is filled from the loser.
- Entries for disjoint places move to the survivor. For a shared place, the survivor's entry keeps its values,
  takes the loser's values for its nil fields, and takes the earlier `firstSeenOn`. No loser entry or list is left.
- With equal `createdAt`, the lower `id.uuidString` survives, whichever order the rows are inserted in.
- Converge is idempotent, and two households' lists for the same URL never merge.
- `importList` onto a page with two copies converges first and updates the survivor.

In `BrightLightsMCP`, against a snapshot written by `BrightLightsChatSnapshot.write` from a store seeded with two
copies: `list_lists` returns one list with the right score, and `find_places` filtered by that list returns each
place once, with one membership.

### Done when

- `scripts/check-drift.sh` passes and CI is green.
- Closeout (ADR-0005 D16), with a device gate:
  1. Install the build on the mini with `scripts/install-bright-lights`, and TestFlight on the iPad.
  2. Open the app on each. Lists shows one "The Best Restaurants In Greenpoint" with 20 places, on both.
  3. In ChatGPT, "What lists do we follow?" names it once.
