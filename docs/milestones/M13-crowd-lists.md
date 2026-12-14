# M13 — Crowd lists

*Architect, 2026-12-13. Arc: from lists that only a published ranking can become, to a chat reading a discussion,
such as a Reddit thread of favorite bites in NYC, and staging it as a list sorted by how many people mentioned each
place. The chat reads and judges; the app counts and orders; a tap imports. Decision:
[ADR-0014 Amendment 4](../decisions/0014-chat-stages-places.md#amendment-4--a-chat-can-stage-a-crowd-list-proposed-2026-12-13),
on [ADR-0011](../decisions/0011-place-lists.md)'s lists. The repo is public, so every fixture uses invented places,
threads and comments.*

## Slice ledger

- [ ] **S1** — Crowd lists

One dispatch, after M12.

**Merges:** S1 adds a synced column, so Jon merges it and deploys it to Production.

**The chat helper.** S1's migration is new to the installed helper, so after S1 is on the mini, Jon runs
`install-mcp-helper` there.

## S1 — Crowd lists

### Goal

ADR-0014 Amendment 4, end to end: a chat stages a `BL-PLACES` set with `source` and `mentions`, From Chat reviews it
as a list, and Import writes a crowd list that shows on the Lists screen sorted by mentions. Branch
`m13/s1-crowd-lists`.

### Decisions pinned in this plan

1. **Schema.** Migration "Add list entry mentions v20" adds `mentions INTEGER` (nullable) to `placeListEntries`,
   and the field goes in `cloudkit-expected-fields.txt`. `PlaceListEntry.mentions: Int?`, and
   `PlaceListImportEntry.mentions: Int?`. `PlaceListOperations.converge` and
   `PlaceListSurvivors.entriesBySurvivor` merge it as the larger of the two, as they merge the other fields.
2. **The contract** (`BLPlacesContract`, still `BL-PLACES v1`): optional top-level `source` (`url`, `publisher`)
   and optional per-place `mentions` (`url`, `quote`). Validation, with messages written for the chat:
   - `source.url` and every mention's `url` are https URLs with a host; `source.publisher` is 1–40 characters.
   - With `source`, every place has 1 or more mentions, each quote is 1–200 characters, and a set holds 1–150
     places. Without it, the 50-place cap stands, and any `mentions` is an error ("mentions need a source").
3. **`CrowdListEntries.make(contract:matches:skipped:)`**, pure, in `BrightLightsPlaces`: from the review's
   matches, it returns `[PlaceListImportEntry]`, one per Apple Maps place (the `mapItemIdentifier`, as
   `IncomingPlaces` matches). `mentions` is the count of distinct mention URLs across every staged place that
   matched it. `nameAsListed` is the first staged name, `blurb` the first quote, both in staged order. `rank` is nil.
   Skipped and unmatched rows are left out.
4. **Import, in one write.** `importChatButtonTapped` runs `PlaceStagingOperations.importStaged` as today and, when the
   contract has `source`, `PlaceListOperations.importList` in the same transaction, with `title`, `publisher`
   and the canonical `source.url`, the entries from item 3, and each entry's `savedPlaceID` pointing at the place
   `importStaged` just found or wrote, so no place is added twice. Have `importStaged` return the place ID for each
   index, so nothing is matched twice.
5. **Restaging never marks entries left.** `importList` gains `marksLeft: Bool = true`. The crowd path passes
   false: missing entries keep their `leftOn`, and the rest is ADR-0011 D5 as today.
6. **Order and display**, from one pure function shared by the Lists screen, the import review and the map
   pins: a list whose entries carry `mentions` sorts by mentions, most first, then `nameAsListed`
   (`localizedStandardCompare`). Every other list keeps its rank order. Where a ranked row shows its rank, a crowd
   row shows "3×" when mentions is 2 or more, and nothing otherwise. `PlaceListMembership.badgeText` reads
   "AskNYC · 3×", or the short name alone when it's 1. The list's header line reads "Read by chat from
   r/AskNYC · Dec 13" (publisher, `importedAt`).
7. **The review.** A From Chat set with `source` shows a header: the list's title, its publisher, and "Becomes a
   list · *n* places". Each row adds its mention count and its first quote under the chat's reason. The Import
   button reads "Import list".
8. **The helper.** The server instructions gain one paragraph, kept out of the first 512 characters: "To stage a
   discussion, such as a Reddit thread, as a crowd list, add `source` (the thread's URL and where it was posted) and,
   on each place, `mentions`: one per comment that recommends it, with the comment's permalink and a quote of 200
   characters or fewer in the commenter's words. Leave out jokes and places named only to be dismissed. Don't
   rank. If you can't open the thread, ask Jon to paste its text." The example stays a plain set. In
   `find_places`, a list mention gains `mentions` when it's set, and `list_lists` gains `crowd: true` for a crowd
   list.

### Tests

The contract: a valid crowd set; `mentions` without `source`; a crowd place with no mention; a 201-character quote;
a non-https permalink; 150 places accepted with `source` and 51 refused without. `CrowdListEntries.make`: two staged
names matching one place sum their distinct permalinks; a permalink repeated across them counts once; first name
and first quote win; skipped and unmatched rows are left out. Import: a crowd set writes places, labels and the list
in one transaction, with no duplicate place when a staged place already exists; restaging adds a new entry, updates
counts, and leaves a missing entry unmarked; a published list's re-import still marks it left. Order: mentions, then
name; a ranked list unchanged. Badge text for 1 and 3. Convergence keeps the larger count. Helper: the decoder errors
reach the chat with `isError`; `find_places` and `list_lists` carry the new fields.

### Done when

- Tests pass, the builds are green through `quiet-run`, SwiftLint is clean, and `mentions` is in
  `cloudkit-expected-fields.txt`.

### S1 device pass

Deploy `placeListEntries.mentions` to Production, then run `install-mcp-helper` on the mini. In ChatGPT on the iPad,
point it at a real r/AskNYC thread of favorite places to eat and ask it to stage the thread as a crowd list:
1. From Chat shows the set with its list header; rows show counts and quotes. Fix any uncertain match, mark one Been,
   and tap **Import list**.
2. Lists shows it beside the Times list, sorted by mentions, with "3×" on the repeats, the "Read by chat" line, and
   the score counting the one marked Been.
3. Places shows "AskNYC · 3×" on a repeated place. On the iPhone, the list arrives within a minute or two.
4. Ask the chat to stage the same thread again: the same list updates, and nothing is marked as having left.
