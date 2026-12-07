# Effort — Ratings from the page's text

**Status:** Ready · **Summary:** When a list's structured data has its places but no ratings, as on The Infatuation,
one model read of the page's text fills each entry's rating. The structured-data rung also decodes HTML entities
(`Fish &amp; Lobster` becomes "Fish & Lobster"), and a list import or update says what it did when the sheet closes.
No schema change.

**Implements:** [ADR-0011](../decisions/0011-place-lists.md) Amendment 2. Branch `effort/list-ratings-text`.
**Builds on:** `ListExtraction` (its `ItemList` rung, `extractChunks`, `paragraphs`, `chunks`), `ListExtractionResult`,
`ExtractionEngine.decodeEntities`, `ListImportReviewView`, `ListImportModel`, `PlaceListImportResult`, and
`CaptureScreen`'s list-import sheet.

## What Jon's gate found (2026-12-07)

On the iPad, Update list on The Infatuation's Greenpoint guide read through the `ItemList` rung ("Read from the page's
structured data") and stored no ratings. The page's schema.org `ItemList` holds all 20 places, with name, position,
description, image, address and coordinates, but no `aggregateRating` or `review`. The scores ("8.4") are printed in
the page's text and sit in the site's own embedded data. Because `ItemList` returned entries, the model never read the
text. The same structured data writes `Greenpoint Fish &amp; Lobster Co.` with the entity still in it, and the
rung keeps it.

## The work

### A — Ratings the structured data leaves out

1. **When it runs.** In `ListExtraction.extract`, after the `ItemList` rung returns entries, and only when **none** of
   them has a rating, run a ratings read over the page's text. One rating present means the structured data carries
   them, and nothing more runs.
2. **The read.** The same `paragraphs` and `overlappingChunks` as the model rung, sent with a ratings-only request:
   schema `{entries: [{rank: integer|null, name: string, rating: string}]}`, all required, tier
   `.frontierPreferred`, and a system prompt that asks for every entry with a printed rating, using the model rung's
   rating wording: *"Rating is the entry's own printed score or rating, exactly as printed (for example 8.4, ★★,
   4.5/5), never its rank or price."* Entries with no printed rating are left out of the reply. Run the chunks with
   `extractChunks`' concurrency of 4 and report through the same `progress` callback.
3. **Merging it.** For each structured entry, take the rating from the reply entry with the same rank when both have
   one. Otherwise, take it from the reply entry whose name matches after both are entity-decoded, case-folded, with
   diacritics and punctuation removed and whitespace collapsed. When two reply entries claim one structured entry,
   or one reply entry would rate two, leave those entries unrated. A reply entry that matches nothing is dropped.
   Names, ranks, blurbs, addresses and images all still come from the structured data. Only `rating` is filled.
4. **It never fails the read.** If the model isn't available, a chunk throws, or the reply can't be read, keep the
   structured entries unrated and add a warning ("Ratings couldn't be read from the page's text."). Token usage and
   `modelCalls` count the ratings read.
5. **What the result records.** `ListExtractionResult` gains `ratingsFromText: Bool`, true when the read ran and
   rated at least one entry. The review's caption becomes "Read from the page's structured data, ratings from its
   text" when it's true. The two existing captions don't change.

### B — Entities in structured data

6. The `ItemList` rung runs `ExtractionEngine.decodeEntities` on every string it keeps: the entry's name, description
   and image, the list's name and its publisher's name. Do it in the rung, at the seam, so matching, the review, the
   stored `nameAsListed` and the blurb all get the decoded text (jon-platform `docs/ios/semantic-fidelity.md`).
7. **Entries already stored.** A re-import writes `nameAsListed` and the blurb from the new read (ADR-0011 D5), so an
   Update list fixes an existing list. Nothing migrates stored rows.

### C — Saying what happened

8. `PlaceListImportResult` gains the counts the import already knows: entries added, entries updated, entries that
   left, and entries that have a rating after the import.
9. When the review sheet closes after Import or Update, `CaptureScreen` shows a short confirmation over the browser
   for about three seconds, with no button: "Updated The Best Restaurants In Greenpoint · 20 places · 18 rated" for an
   update, or "Imported … · 38 places" for a new list. It leaves out any count that's 0 ("· 2 new", "· 1 left",
   "· 18 rated"). It's dismissed by a tap, and VoiceOver announces it. Cancel shows nothing.

## Tests

- The ratings read, with an invented `ItemList` page and a stubbed `modelClient`:
  - structured entries with no rating get the reply's ratings, by rank, and by name when the reply has no rank;
  - a structured entry with a rating means no model call is made;
  - two reply entries for one structured entry leave it unrated;
  - a model error leaves every entry unrated, with the warning and `ratingsFromText` false.
- The name match: "Café Ño" matches "Cafe No", and `Fish &amp; Lobster Co.` matches "Fish & Lobster Co".
- The `ItemList` rung on invented JSON-LD with `&amp;`, `&#39;` and `&rsquo;` in a name and a description gives the
  decoded text.
- The confirmation string: an update with new, left and rated counts, an update where they're all 0, and a new import.
- Every list, place and page in tests is invented.

## Done when

- The tests pass, the build is green through `quiet-run`, and SwiftLint is clean.
- No simulator driving. Jon's gate decides whether The Infatuation's ratings arrive.

## Device gate (Jon)

On TestFlight on the iPad, with a frontier key:
1. Open The Infatuation's Greenpoint guide in Capture and choose **Update list**. Reading shows progress. The review's
   caption says "ratings from its text".
2. Tap **Update**. A confirmation names the list and how many entries are rated.
3. In Lists, the guide's rows show "· 8.4"-style ratings, and "Greenpoint Fish & Lobster Co." has a plain "&".
   Restaurant Yuu's Lists section reads "Infatuation · #12 · 8.4".
4. Update the Times' 100. No row has a rating, and its confirmation has no rated count.
