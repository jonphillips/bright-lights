# Effort — Merges and saves keep everything

Status: Ready
Summary: Seven bugs where combining or saving places loses something or makes a second copy: a merge that drops the copy's facts or leaves two Neighborhoods, a list merge the next update undoes, two imports that duplicate a place we have, a booking editor that erases a refresh, and a household merge that deletes lenses. No schema change.

Takes `docs/bugs.md` **merge-drops-facts**, **two-neighborhoods**, **list-merge-undone**, **list-page-duplicate**,
**chat-pick-duplicate**, **booking-editor-stale** and **household-merge-lenses**. The failing tests are in the
[2026-12-24 bug hunt](../../reviews/2026-12-24-bug-hunt.md): `HuntMergeTests`, `HuntPlacesTests`, `BookingEditorStaleHuntTests`
and `mergingTwoPrivateHouseholdsKeepsLenses`. Move each into the suite for its type and see it fail first.

**Implements:** [ADR-0007 Amendment 1](../../decisions/0007-places-and-the-check-sheet.md) D3, D5 and D6. One dispatch, one PR.
Every fixture is invented.

- [ ] Dispatch 1 — D1 to D6

## Decisions

1. **merge-drops-facts.** `PlaceOperations.merge` fills facts one at a time, in one function on `PlaceFacts` in place of
   the copy-the-whole-dossier rule. The kept place's value wins; where it has none, it takes the copy's:
   - **a value moves with its source:** status, price, booking link, website, known for, dishes (the whole list) and menu;
   - **the booking rule and Walk-in only are one fact.** A kept place with either keeps it, and takes neither from the copy;
   - **ratings** join by site, ignoring case, the kept one winning;
   - **declined** joins on field and value;
   - **looked-up dates and `refreshedAt`** take the later of the two, since both places are the same restaurant.
2. **two-neighborhoods.** `moveLabels` leaves the copy's Neighborhood behind when the kept place has one. The facet is the
   one whose `seedKey` is `.neighborhood`. Every other facet still combines.
3. **list-merge-undone.** When two entries on one list join and only one is still on the list (`leftOn` is nil), what the
   list prints now comes from that one: name, rank, rating, details, address, blurb and page. The other fills its gaps. When
   both are on it, or neither is, the kept place's entry wins as today. The rule lives in `PlaceListEntry.coalesced`, so
   list convergence follows it too. The first-seen date, `leftOn` and mentions join as they do now.
4. **list-page-duplicate and chat-pick-duplicate.** `ListImportModel` has one way to tell that a match is a place we
   have: `savedPlace(for:among:)`, by Apple Maps identity, then ID, then name and spot. `prepareReimport` and `resolve` use it
   in place of their own versions. When `resolve` finds one, the row's match becomes `mapPlace(saved)`, as
   `applyBackgroundMatches` already does. The chat import then finds the place by its ID, and `PlaceStagingOperations`
   doesn't change.
5. **booking-editor-stale.** `BookingRuleEditorModel.save` reads the place again inside its write and changes only the
   booking rule, Walk-in only, and the booking link with its source. It writes the link only if it was edited, so an
   untouched one keeps its quote and page. Look up the time zone before the write opens. If the place is gone, say so and
   keep the sheet open.
6. **household-merge-lenses.** `Household.repoint` moves `PlaceLens` rows; shelves follow by `lensID`. It runs before labels
   converge, so a lens's label IDs are still rewritten.

## Tests

The hunt's six tests for these labels, plus:

- Merge: each fact in Decision 1 with only the copy holding it, and with both; a kept Walk-in only place doesn't take the
  copy's rule; a kept place with no Neighborhood takes the copy's.
- `coalesced`: one current and one left, in both argument orders; both current; both left.
- Chat import: a match picked by hand that is ours by name and spot, with no Apple Maps identity, adds no second place, and
  Been marks ours tried.
- Editor: saving a rule leaves an untouched link's source and quote alone; editing the link replaces them.
- **Household merge misses no table:** read the tables that have a `householdID` column from the database, and compare them
  with the ones the merge moves, plus `artistPlays`, which the Mac rebuilds from its file. A new table then fails the test
  until someone decides.

**Known limit, not a bug to fix here:** a list that prints one restaurant twice, under two names, still gets its second
place back on the next update. Remembering both names needs a synced column.

**Out of scope:** what the *other* devices lose when a merge syncs. jon-platform's `sync-updates-first` fixes that.

**Done when:** the tests pass, `scripts/verify` is green, and closeout (ADR-0005 D16).

**Device pass:** none.
