# Effort — The rating a list prints

**Status:** Ready · **Summary:** A list entry keeps the rating the list prints beside it, such as The Infatuation's
"8.4", in a new column `placeListEntries.ratingAsListed`. Both reading rungs try for it, a re-import updates it, and
it shows wherever the entry does. Synced schema, so Jon merges and deploys it to Production.

**Implements:** [ADR-0011](../../decisions/0011-place-lists.md) Amendment 1. Branch `effort/list-ratings`.
**Builds on:** `ExtractedListEntry` and `ListExtraction` (`BrightLightsExtraction`), `PlaceListImportEntry`,
`PlaceListOperations.importList`, `ListImportReviewView`, `ListsView`'s `PlaceListRow`, and `PlaceCardContent`.

## The schema

**Migration "Add list entry rating v14"**: `ALTER TABLE placeListEntries ADD COLUMN ratingAsListed TEXT`. Nullable,
no default. `PlaceListEntry` gains `ratingAsListed: String?`. Add the field to `cloudkit-expected-fields.txt`. Nothing
else changes.

## The work

### A — Reading it

1. `ExtractedListEntry` gains `rating: String?`, the rating exactly as printed, trimmed. Empty means nil.
2. **The model rung.** Add `rating` (string, required, empty when none) to `ListExtraction.modelSchema()`, and to the
   system prompt: *"Rating is the entry's own printed score or rating, exactly as printed (for example 8.4, ★★,
   4.5/5), never its rank or price. Keep it out of details."*
3. **The `ItemList` rung.** For each element (or its `item`), read `aggregateRating`, else `review.reviewRating`
   (the first, if `review` is an array). Take `ratingValue` as text. When `bestRating` is present and isn't 5 or 10,
   write "value/best". A `ratingValue` that isn't a number or a plain string is ignored.
4. **No other change to the reading ladder.** If The Infatuation's page reads through `ItemList` without a rating,
   Jon's gate shows it, and the architect writes the next step (`open-questions.md` has "`ItemList` wins with thinner
   data"). Don't add a per-site rule.

### B — Keeping it

5. `PlaceListImportEntry` gains `ratingAsListed`, filled from the extracted entry. `reconcileEntries` writes it on new
   and updated entries alike, so an update replaces it, including with nil when the list no longer prints one.

### C — Showing it

6. **The list:** in `PlaceListRow`, the rating follows the name in secondary text ("Lilia · 8.4"), before the details
   line.
7. **A place:** `PlaceListMembership` (in `IncomingPlaces.swift`) gains `rating`, filled by
   `PlaceListMembershipProjection.make`, and `badgeText` appends it: "Infatuation · 8.4", or "NYT 100 · #14 · ★★"
   with both. That one string is what the Places row, the place's Lists section and the card already show.
8. **The import review:** each row shows the rating after the details line, so a missing rating is visible before
   Import.
9. **The review says how the page was read.** Under the review's first section, a caption: "Read from the page's
   structured data" for the `ItemList` rung, or "Read from the page's text" for the model. `ListImportModel` keeps the
   rung it was given. Jon's gate uses it if no ratings appear.

## Tests

- The model rung: an invented page chunk whose model reply has a rating keeps it, and an empty one gives nil.
- The `ItemList` rung, on invented JSON-LD: `aggregateRating` with `ratingValue` 8.4 and `bestRating` 10 gives
  "8.4", `review.reviewRating` with `ratingValue` 3 and `bestRating` 4 gives "3/4", a number value works as a
  string does, and an element with neither gives nil.
- Import: a new entry stores its rating, and a re-import replaces it, then clears it when the list drops it.
- `badgeText` and the list row's string: rank and rating, rating only, rank only, neither.
- Every list, place and page in tests is invented.

## Done when

- The tests pass, the build is green through `quiet-run`, SwiftLint is clean, and `cloudkit-expected-fields.txt`
  has the field.
- No simulator driving. Jon's gate decides whether The Infatuation's page gives ratings.

## Device gate (Jon)

Deploy `placeListEntries.ratingAsListed` to Production, and run `install-mcp-helper` on the mini (the helper refuses
a store with a migration it doesn't know). Then on TestFlight on the iPad:
1. Open the Infatuation Greenpoint guide in Capture and choose **Update list**. The review shows a rating on the
   rows, and after the update the list shows "· 8.4" style ratings.
2. Open one of those places: its Lists section shows the guide's name with the rating.
3. Update the Times' 100: nothing changes, and no row shows a rating.
4. If step 1 shows no ratings, tell the architect what the review's caption says about how the page was read.
