# Effort — A list's full text, and its page one tap from its header

**Status:** Ready · **Summary:** Importing a list that carries schema.org structured data also reads each entry's
commentary from the page itself, so Eater entries get their text and Infatuation's stops being cut at about 150
characters. A model reads the commentary; code keeps only what appears word for word on the page. A list's header
shows where it came from, and tapping that opens the page. Re-importing the existing lists fills them in. No schema
change.

**Implements:** [ADR-0011](../decisions/0011-place-lists.md) (place lists) and
[ADR-0004](../decisions/0004-one-extraction-engine.md) (deterministic first, the model last). **Model:**
`ListRatingsTextExtractor`, which already reads ratings from page text on the same structured path.

## Why

What the mini's snapshot held on 2026-12-14:

| List | Entries | With text | Longest |
| --- | --- | --- | --- |
| Eater: the 38, Greenpoint, Williamsburg | 77 | 0 | none |
| Infatuation: Williamsburg, Greenpoint | 40 | 40 | 150 characters |
| NYT 100 (model path), Michelin (model path) | 69 | 68 | 873 characters |

`ListExtraction.extract` takes the structured path whenever the page has a schema.org `ItemList`
(`itemList(in:)`). That path fills `blurb` only from each item's JSON-LD `description`. Eater's items carry none,
and Infatuation's is a teaser of about 150 characters. The full commentary is in the page text, which the model path
already reads verbatim for pages without structured data.

## The work

1. **Read commentary from the page text on the structured path.** Extend `ListRatingsTextExtractor` into one text
   reader that returns, per entry as printed, the rating (as today) and the commentary. The commentary is every
   paragraph of the entry's own write-up, verbatim and in order, joined with a blank line, under the same instructions
   the model path's system prompt gives for `blurb`. Use the same chunks, overlap, and four-way concurrency it uses now.
   - Run it whenever the structured entries lack ratings (as today) **or** any entry's blurb is missing or shorter
     than 300 characters. One pass serves both; don't run two.
   - Merge into the structured entries by normalized name (`PlaceNameNormalization`), as the ratings merge does. The
     structured data stays the source for names, ranks, and addresses.
2. **Code checks every paragraph against the page.** After the model answers, keep a commentary paragraph only if it
   appears in the page text after collapsing whitespace and normalizing quotes and dashes. Drop any paragraph that
   doesn't, and count the drops. A page whose drops are more than a tenth of all returned paragraphs gets the warning
   "Some list text didn't match the page and was left out."
3. **Which text wins:** the checked page text when it has any for that entry, else the JSON-LD `description`. The
   commentary never goes into `details`, and `details` never goes into the commentary.
4. **Re-import fills the existing lists.** `PlaceList.importList` already replaces a non-crowd entry's blurb with the
   incoming one (`makeEntry`), so no migration is needed. Confirm in a test that re-importing a list whose entries
   have a 150-character blurb stores the full text. The review screen already shows the blurb on non-chat rows, so
   Jon sees the full text before he imports.
5. **The list's page, from its header.** In `PlaceListDetailView`'s header section, add a first line for every list
   that has a parseable `pageURL`: the publisher (else the URL's host without `www.`), then `·`, then the URL's host,
   then an `arrow.up.right` symbol, styled as a link. Tapping it calls `router.capture(url)`, as the gallery card's
   **Open page** does, so a re-import starts from there. A crowd list's existing "Read by chat from …" line stays
   under it.

## Tests (package)

- Fixture pages, invented as every fixture in this public repo is:
  - an Eater-shaped page: JSON-LD items with no `description`, and three paragraphs of commentary per entry in the
    page text;
  - an Infatuation-shaped page: a 150-character `description` and a 900-character write-up.
- With a stubbed model:
  - both fixtures store the full commentary;
  - a returned paragraph that isn't on the page is dropped, and enough drops raise the warning;
  - ratings still merge as before;
  - a page whose JSON-LD blurbs are all long makes no text call.
- `importList`: re-importing a list replaces a short blurb with the full one.

## Not in this effort

- The NYT list holds 63 of its 100 ranks. If Jon skipped those rows in review, nothing is wrong. If he didn't, that's
  a separate finding for the model path.
- Showing the text in more places. [`places-dossier`](places-dossier.md) puts each list's text in the dossier.

## Done when

`scripts/check-drift.sh` passes; closeout (ADR-0005 D16), appending the device gate below.

## Device gate (Jon)

On the iPad, open each Eater list and both Infatuation lists. Tap the header link: the page opens in the in-app browser.
Re-import from there, and review: Eater rows show paragraphs of text, and Infatuation rows show the full write-up, not
one line. Import. A place's card or dossier now shows the full text for those lists.
