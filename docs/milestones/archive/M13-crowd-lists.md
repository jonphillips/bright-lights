# M13 — Crowd lists

*Architect, 2026-12-13; revised 2026-12-14 after Jon's first real use, before dispatch. Arc: from lists that only a
published ranking can become, to a chat reading a discussion, such as a Reddit thread of favorite bites in NYC, and
staging it as a list sorted by how many people recommended each place, with what to order there. The chat reads,
judges and counts what it read; the app validates, merges and orders; a tap imports. Decision:
[ADR-0014 Amendment 4](../../decisions/0014-chat-stages-places.md#amendment-4--a-chat-can-stage-a-crowd-list-proposed-2026-12-13-revised-2026-12-14),
on [ADR-0011](../../decisions/0011-place-lists.md)'s lists. The repo is public, so every fixture uses invented places,
threads and comments.*

## Slice ledger

- [x] **S1** — Crowd lists

One dispatch, after M12.

**Merges:** S1 adds two synced columns, so Jon merges it and deploys them to Production.

**The chat helper.** S1's migration is new to the installed helper, so after S1 is on the mini, Jon runs
`install-mcp-helper` there.

## S1 — Crowd lists

### Goal

ADR-0014 Amendment 4, end to end: a chat stages a `BL-PLACES` set with `source` and per-place `mentions`, `quotes`
and `dishes`, From Chat reviews it as a list, and Import writes a crowd list that shows on the Lists screen sorted
by mentions, with what to order at each place. A set with no permalinks imports. Branch `m13/s1-crowd-lists`.

### Decisions pinned in this plan

1. **Schema.** Migration "Add crowd lists v20" adds `mentions INTEGER` (nullable) to `placeListEntries` and
   `coverage TEXT` (nullable) to `placeLists`; both fields go in `cloudkit-expected-fields.txt`.
   `PlaceListEntry.mentions: Int?`, `PlaceListImportEntry.mentions: Int?`, and `PlaceList.coverage: CrowdCoverage?`,
   where `CrowdCoverage` is a `String`-backed enum, `whole` and `partial`. A published list's rows leave both nil.
2. **The contract** (`BLPlacesContract`, still `BL-PLACES v1`), with messages written for the chat:
   - Top level, optional `source`: `url`, `publisher`, `coverage`. `url` is https with a host, and a Reddit share
     link (a `reddit.com` host with a path segment `s`) is refused: "Use the thread's own URL (…/comments/…), not a
     share link." `publisher` is 1–40 characters. `coverage` is `"whole"` or `"partial"`, and required.
   - Per place, only with `source` (any of them without it is an error: "mentions, quotes and dishes need a
     source"): `mentions`, an integer of 1 or more, required; `quotes`, optional, 0–3 of `{text, url?}`, `text` 1–200
     characters, `url` https with a host when present, and no more quotes than `mentions`; `dishes`, optional, 0–8 of
     `{name, mentions?}`, `name` 1–60 characters, `mentions` 1 or more and no more than the place's.
   - With `source`, a set holds 1–150 places; without it, the 50-place cap stands.
3. **The thread's identity.** `PlaceListPageIdentity.canonical` maps every Reddit form of a thread to one URL:
   hosts `reddit.com`, `www.`, `old.`, `new.` and `np.` become `www.reddit.com`, and `/r/<sub>/comments/<id>/<slug>/…`
   becomes `/r/<sub>/comments/<id>`, with `<sub>` and `<id>` lowercased. Other URLs canonicalize as today.
4. **`CrowdListEntries.make(contract:matches:skipped:)`**, pure, in `BrightLightsPlaces`: from the review's
   matches, it returns `[PlaceListImportEntry]`, one per Apple Maps place (the `mapItemIdentifier`, as
   `IncomingPlaces` matches). When several staged rows matched one place, `mentions` is the largest of theirs, never
   the sum; `nameAsListed` is the first staged name; `blurb` is the first quote's text in staged order; and
   `detailsAsListed` is the dish line of the first row that has dishes. `rank` is nil. Skipped and unmatched rows are
   left out.
5. **The dish line.** `CrowdDishLine.text(dishes:coverage:)`, pure: the dishes in the chat's order, joined with
   " · ", each name followed by its count when it has one of 2 or more, formatted by item 8's count text: "Brown
   butter corn cake 6+ · Summer tomato croissant". No dishes, nil.
6. **Import, in one write.** `importChatButtonTapped` runs `PlaceStagingOperations.importStaged` as today and, when
   the contract has `source`, `PlaceListOperations.importList` in the same transaction, with `title`, `publisher`,
   the canonical `source.url`, the entries from item 4, and each entry's `savedPlaceID` pointing at the place
   `importStaged` just found or wrote, so no place is added twice. Have `importStaged` return the place ID for each
   index, so nothing is matched twice.
7. **Restaging merges floors; it never adds or marks left.** `importList` gains `kind: PlaceListImportKind =
   .published`, an enum with `.published` and `.crowd(CrowdCoverage)`. `.published` is ADR-0011 D5 as today. `.crowd`
   marks nothing left; for an entry already on the list it keeps the larger `mentions`, and keeps the old `blurb` and
   `detailsAsListed` when the new ones are nil; and the list's `coverage` becomes `whole` when either the stored or
   the new coverage is. `PlaceListOperations.converge` and `PlaceListSurvivors.entriesBySurvivor` merge `mentions`
   as the larger and `coverage` as `whole` if either is.
8. **Order and display**, from pure functions shared by the Lists screen, the import review, the map pins and the
   dish line. A list whose entries carry `mentions` sorts by mentions, most first, then `nameAsListed`
   (`localizedStandardCompare`); every other list keeps its rank order. `CrowdCount.text(mentions:coverage:)` is
   "6×" for whole, "6+" for partial, and nil below 2. A crowd row shows it where a ranked row shows its rank.
   `PlaceListMembership.badgeText` reads "FoodNYC · 6+", or the short name alone when there's no count text. The
   list's header line reads "Read by chat from r/FoodNYC · Dec 14", with " · part of the thread" when partial.
9. **Label suggestions skip crowd entries.** `LabelSuggestion.matchListWords` reads only entries with no
   `mentions`, so a dish such as "Pizza" never suggests a cuisine.
10. **The review.** A From Chat set with `source` shows a header: the list's title, its publisher, "Becomes a list ·
    *n* places", and "Whole thread read" or "Part of the thread read". Each row adds its count text, its quotes (a
    quote with a `url` opens the comment), and its dish line under the chat's reason. The Import button reads
    "Import list".
11. **The helper.** The server instructions gain one paragraph, kept out of the first 512 characters:

    > To stage a discussion, such as a Reddit thread, as a crowd list, add `source`: the thread's own URL
    > (…/comments/…, not a share link, even if you read an archived copy), where it was posted, and `coverage`:
    > "whole" if you read every comment, else "partial". On each place, `mentions` is how many different
    > commenters you saw recommend it, counting everything you've read, never estimating what you haven't. Add up
    > to 3 `quotes` in commenters' words (200 characters or fewer), each with its permalink only if you have it,
    > and up to 8 `dishes` people say to order there, each with its own `mentions` only if you counted. Leave out
    > jokes and places named only to be dismissed. Don't rank. A big thread can go in parts: each set with the same
    > `source` adds to the same list, and staging it again only raises counts. If you can't read the thread, ask
    > Jon to paste its text.

    The example stays a plain set. In `find_places`, a list mention gains `mentions` and `dishes` (the stored line)
    when they're set, and `list_lists` gains `crowd: true` and `coverage` for a crowd list.

### Tests

The contract: a valid crowd set with no permalinks at all; one with permalinks; a missing `coverage`; a Reddit share
link refused and a `/comments/` URL accepted; `mentions` without `source`; a crowd place with no `mentions`, and
with 0; four quotes; more quotes than `mentions`; a 201-character quote; a non-https quote URL; a dish counted above
its place; a 61-character dish name; nine dishes; 150 places accepted with `source` and 51 refused without.
Canonical identity: `old.reddit.com/r/FoodNYC/comments/ABC123/some_slug/?utm=x` and
`https://www.reddit.com/r/foodnyc/comments/abc123` are one page; a non-Reddit URL unchanged.
`CrowdListEntries.make`: two staged names matching one place take the larger count, not the sum; first name, first
quote and first dish line win; skipped and unmatched rows are left out. The dish line and the count text, whole and
partial, with uncounted dishes. Import: a crowd set writes places, labels, the list with its coverage, and its
entries in one transaction, with no duplicate place when a staged place already exists. Restaging, with a place
already Been and labeled: counts 6 then 8 store 8, and 8 then 6 keep 8; a reading with no quote or dishes keeps the old
ones, and one with them replaces them; partial then whole stores whole, and whole then partial keeps whole; a missing
entry stays, unmarked; the place's standing and labels are untouched. A published list's re-import still marks
entries left. Order: mentions, then name; a ranked list unchanged. Badge text for 1 and 6, whole and partial.
Convergence keeps the larger count and the whole coverage. Label suggestions ignore a crowd entry's dishes. Helper:
the decoder errors reach the chat with `isError`; `find_places` and `list_lists` carry the new fields.

### Done when

- Tests pass, the builds are green through `quiet-run`, SwiftLint is clean, and `mentions` and `coverage` are in
  `cloudkit-expected-fields.txt`.

### S1 device pass

Deploy `placeListEntries.mentions` and `placeLists.coverage` to Production, then run `install-mcp-helper` on the
mini. The acceptance test is the r/FoodNYC thread Jon mined in ChatGPT on 2026-12-14 (about 140 places, no
permalinks):
1. In ChatGPT on the iPad, ask it to stage that thread as a crowd list, with what to order, using the thread's
   own URL. From Chat shows the set with its list header and "Part of the thread read"; rows show counts, quotes and
   dishes. Matching 140 places runs through Apple Maps' throttle, so give it a few minutes. Fix any uncertain match,
   mark one Been, and tap **Import list**.
2. Lists shows it beside the Times list, sorted by mentions, with "6+" on the repeats, "Read by chat from r/FoodNYC ·
   … · part of the thread", the dish line on rows, and the score counting the one marked Been.
3. Places shows "FoodNYC · 6+" on a repeated place, and its card shows the dish line. On the iPhone, the list
   arrives within a minute or two.
4. Ask the chat to read more of the thread and stage it again: the same list updates, counts only rise, nothing is
   doubled or marked as having left, and the place marked Been is still Been.
