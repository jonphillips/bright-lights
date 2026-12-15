# Effort — Chat sets match in the background

**Status:** Ready · **Summary:** A From Chat set starts matching against Apple Maps when it reaches the inbox, not
when its review opens. Each match shows as it lands, with progress, and is kept on the device, so closing the review
loses nothing. A restaged crowd set reuses its list's places, and the helper asks the chat for each place's
neighborhood. No schema change.

**Implements:** [ADR-0014](../../decisions/0014-chat-stages-places.md) (the review of a staged set) and its Amendment 4
(crowd lists). **Model:** `ListMatching.match` and `matchReimport` (`ListMatching.swift`),
`ListImportModel.prepareChatReview`, `ChatInboxModel`.

## Why

On 2026-12-14 Jon staged the r/FoodNYC thread from ChatGPT: about 140 places, no addresses. Every row in From Chat
read "No match found." Matching was almost certainly still running:

- `prepareChatReview` matches every row in one serial pass inside the review's `.task`, one Maps search per 1.5 s,
  so 4–6 minutes for 140 names.
- Chat rows start as `.notFound`, which reads "No match found", and nothing changes until the whole pass returns.
  Nothing shows progress.
- If the review closes, the task is cancelled, the `catch` marks every row `.searchFailed`, and the next open starts
  over from the first row.

## The work

1. **A row can be searching.** `IncomingPlaceMatch` gains `.searching`. Chat rows start there, not at `.notFound`.
   A searching row needs review, so Import waits, but Skip and Search Maps work on it. It reads "Searching Maps…"
   with a small spinner.
2. **`ListMatching.match` reports each result.** Add an optional `onResult: (Int, ListMatch, ListSearchStep?) async
   -> Void`, called as each entry finishes, beside the existing `progress`. Pacing and throttle handling don't
   change. On cancellation it still throws; results already reported stand.
3. **The inbox matches.** `ChatInboxModel` owns a new `StagedPlaceMatching` (`BrightLightsPlaces`, `@MainActor
   @Observable`). Once a `.places` entry decodes, it queues that set. It matches one set at a time, newest staged
   first, one entry at a time through item 2. Opening a set's review moves that set to the front.
   - Per file URL, it exposes the results so far (index → match and step) and progress (done, total).
   - A claimed or vanished file leaves the queue, and its running job is cancelled.
   - It runs while the app is open. When iOS suspends the app, it picks up from item 4 next time.
   - **A restaged crowd set reuses its list.** When the contract has `source` and a crowd list with the same
     `PlaceListPageIdentity.canonical` URL exists, a row whose normalized name matches one of that list's current
     entries resolves to that entry's place without a search, as `matchReimport` does. Only the rest go to Maps.
4. **Results are kept on the device.** Write one JSON file per staged file in `Caches/ChatPlaceMatches/`, named for
   the staged file. It holds, per index, the entry that was searched (`name`, `area`, `address`) and its result.
   - Store a result as a Codable record in `BrightLightsPlaces` that mirrors `MapPlace`'s fields. Leave jon-platform's
     `MapPlacesKit` unchanged.
   - Write the file after every result.
   - A cached result counts only when its entry equals the row's entry. `.searchFailed` is never cached, so it's
     retried.
   - Delete the file when its staged file is claimed. `maintain` also deletes any cache file whose staged file is
     gone.
   - Caches aren't synced, so each device matches for itself.
5. **The review reads the inbox's matching.** `ListImportReviewView(chatContract:fileURL:…)` takes the inbox's
   `StagedPlaceMatching`, at both call sites (`PlacesView`, `ChatPlacesReviewView`).
   - `prepareChatReview` no longer runs `ListMatching`, and its catch-all `.searchFailed` goes. It prepares labels at
     once.
   - The review applies its file's results as they land, through the existing saved-place mapping ("Already ours").
     It applies them only to rows still `.searching`. A row Jon resolved, skipped or searched by hand is never
     overwritten.
   - With no `fileURL`, the review starts a job for its own contract through the same type, without a cache file.
6. **Progress shows.** While any row is searching, the review shows a line above "Review places": "Matching 34 of
   140 · about 3 min left". When matching ends, it reads "Matched 128 of 140 · 12 to check", where "to check" counts
   uncertain, not-found and failed rows. A pure `MatchingProgress.text(done:total:toCheck:)` makes both. The
   estimate is remaining × 1.5 s, rounded up to whole minutes, and "under a minute" below 60 s. The inbox list row,
   and the Places banner when it shows one set, carry the short form: "Matching 34 of 140", then "12 to check".
7. **The helper asks for neighborhoods.** In the crowd paragraph of the server instructions, after "Don't rank.", add:
   "Give each place its neighborhood as `area`, such as "Williamsburg" or "East Village", when the thread or you
   know it; the app searches Maps with it." It stays out of the first 512 characters.

## Tests

- `ListMatching`: `onResult` fires once per entry, in order, with the values the returned result holds. Cancelling
  after 3 of 5 leaves 3 reported.
- `StagedPlaceMatching`, with the test clock, a stubbed search and a temporary caches folder:
  - Newest set first; opening an older set's review moves it ahead. Results and progress are per URL.
  - Claiming cancels the job and deletes its cache file.
  - A new instance with a cache file searches only the missing indices.
  - An entry whose `area` changed is searched again, and a `.searchFailed` result is retried.
  - A restaged crowd set resolves names already on its list with no search.
- Review: chat rows start searching and block Import; results apply as they land; a later result never overwrites a
  hand-resolved or skipped row; a match that's a saved place reads "Already ours"; cancellation leaves searching
  rows searching, not failed.
- `MatchingProgress.text`: 0, 1, 39 and 40 remaining; finished with and without rows to check.
- Helper: the instructions carry the `area` sentence, outside the first 512 characters.

## Not in this effort

- Matching on the mini. The helper can search Maps, but a 140-place set takes minutes, longer than a tool call
  should. Revisit if matching on the devices proves too slow.
- Trusting an address the chat gives without checking it, and any change to `ListMatching`'s pacing or throttle.

## Done when

Tests pass, the builds are green through `quiet-run`, and SwiftLint is clean; closeout (ADR-0005 D16), appending the
device gate below.

## Device gate (Jon)

Install the app on the mini (`scripts/install-bright-lights`, which now also installs the helper), then on the iPad:

1. Ask ChatGPT to stage the r/FoodNYC thread again as a crowd list, with neighborhoods. Within a minute, the Places
   banner reads "Matching n of 140", climbing.
2. Open the set: rows matched so far are filled in, and the rest read "Searching Maps…" and fill in as you watch,
   under "Matching … · about n min left".
3. Close the review, wait a minute, and reopen it: nothing has started over.
4. When it reads "Matched … · n to check", fix those rows, then tap **Import list**.
5. Stage part of the thread again: the places already on the list match at once.
