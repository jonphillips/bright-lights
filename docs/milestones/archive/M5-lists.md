# M5 — Lists

*Architect, 2026-11-30. Arc: from places captured one at a time to a published list (the New York Times' 100 best
restaurants first) imported in one pass, every entry a place, with a score for how Jon and Wendy are doing on it.
Decisions: [ADR-0011](../../decisions/0011-place-lists.md) and
[ADR-0005 Amendment 4](../../decisions/0005-rounds-and-browser-capture.md#amendment-4--room-to-read-and-logging-in-2026-11-30).
The repo is public, so every fixture is an invented list, and no list's real text is ever committed.*

## Slice ledger

- [x] **S1** — Room to read
- [x] **S2** — Reading a list
- [x] **S2b** — Reading a list, tuned
- [x] **S2c** — Reading a list, unthrottled
- [x] **S2d** — Reading a list, found
- [x] **S3** — Lists
- [x] **S4** — Lists on the map

Each slice is one dispatch, in this order. All of them are expanded below. S2b was added on 2026-12-01 from
S2's report on the real Times page (§ S2's report), S2c from S2b's rerun (§ S2b's report), and S2d on 2026-12-02
from S2c's (§ S2c's report). S2d's device pass doesn't hold S3: S3's review handles not-found entries either way.
The goals and pinned decisions already written for S3 and S4 are part of this plan.

**Amended 2026-11-30 for what follows M5** (ADR-0012 to ADR-0015): S2 reads each entry's photo URL, S3's review
is built for incoming places from any door, and the screens S3 and S4 build show any set of places with a score,
so lenses (M8) reuse them.

**Merges:** S3 adds synced tables and S4 a synced column, so Jon merges them. The architect merges the rest on
approve.

## The schema, pinned now

Migration "Add place lists v10". Days are `Date` values at the start of the day in New York, as for stays.

**`placeLists`**, a child of `households`.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | TEXT PK | random UUID |
| `householdID` | TEXT NOT NULL | references `households`, `ON DELETE CASCADE` |
| `title` | TEXT NOT NULL | as the page names it, editable |
| `publisher` | TEXT | "The New York Times", editable |
| `pageURL` | TEXT NOT NULL | a re-import of this URL updates this list (ADR-0011 D1) |
| `importedAt` | TEXT NOT NULL | the last import |
| `createdAt`, `updatedAt` | TEXT NOT NULL | |
| `shortName` | TEXT | added in S4 by migration "Add place list short name v11": the short name Jon typed, "NYT 100". Nil means it's worked out (S4 item 6) |

Indexes are on `householdID` and `pageURL`.

**`placeListEntries`**, a child of `placeLists`.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | TEXT PK | derived from the list ID and place ID, as `stayPlanItems` derives its ID, so one place is one entry per list |
| `listID` | TEXT NOT NULL | references `placeLists`, `ON DELETE CASCADE` |
| `placeID` | TEXT NOT NULL | a loose UUID with no foreign key, under the single-FK rule |
| `rank` | INTEGER | nil on an unranked list |
| `nameAsListed` | TEXT NOT NULL | the name as the list prints it |
| `detailsAsListed` | TEXT | the list's one line of details, as printed: "Pakistani, Indian · $ · Queens" |
| `addressAsListed` | TEXT | the street address the list prints, "73-01 37th Road, Jackson Heights" (amended 2026-12-01 from S2's report: it settles matches and re-matches) |
| `blurb` | TEXT | |
| `firstSeenOn` | TEXT NOT NULL | a day |
| `leftOn` | TEXT | a day, set when a re-import no longer finds the entry (ADR-0011 D5) |
| `createdAt`, `updatedAt` | TEXT NOT NULL | |

Indexes are on `listID` and `placeID`.

**What's settled with the schema:**

- **No check column and no stored score** (ADR-0011 D3, D4). Been is the place's standing, and the score is a
  projection.
- **Deleting a place deletes its entries** in the same transaction, as it does its plan items. Deleting a list
  deletes its entries by cascade and leaves the places.
- **Household convergence** (`Household.ensureDefault`): the private rule repoints a losing household's lists to
  the survivor. Their IDs are random, so there's no re-keying, and entries follow their list. The shared rule
  deletes them with the loser by cascade.
- **Two devices importing the same page offline** can make two lists. Both show, and either can be deleted. Only
  Jon imports, so there's no convergence pass.

## S1 — Room to read

**Goal:** on iPad and Mac, a page in the Capture tab gets the screen's width, and we know whether Passwords' AutoFill
can help with a site login. There's no schema. Branch `m5/s1-room-to-read`.

### Decisions pinned in this plan

- **The sidebar collapses when a page opens** in the Capture tab on a regular width. That means a source picked from
  the Due panel, **Next**, Sources' **Open in browser**, a listing's **Tickets**, and a link followed from the empty
  page. It doesn't collapse while the browser shows its empty page. The `NavigationSplitView`'s column visibility
  is owned by `AppContainer` and set through `AppRouter`, so Capture doesn't reach into the container.
- **Picking a source hides the Due panel** on every width, as `selectSource` already does on compact.
  `openScreen` (the screening panel) still shows it. Leaving the Capture tab and coming back keeps both choices.
- **The toolbar's panel button** stays. Jon can bring the sidebar back with the system's sidebar button.
- **AutoFill is an investigation with a short report.** On the iPad, on a login form in the web view (the Times'
  works), check whether the AutoFill key or credential suggestions appear, with the on-screen keyboard and with a
  hardware keyboard. If a `WebPage.Configuration` or WebKit setting turns AutoFill on, set it in Bright Lights'
  browser, or in `WebExtractorKit`'s `WebPage.browser` if it's app-agnostic (a jon-platform PR first, as M4 S1
  did). Either way, the PR says what was found. Never fill a form from the app (ADR-0005 Amendment 4 D3).

### The work

1. `AppRouter` gains the sidebar's column visibility, and `AppContainer` binds its `NavigationSplitView` to it.
2. Every way that loads a page into the Capture tab on a regular width sets it to detail only.
3. `selectSource` hides the inspector on every width.
4. The AutoFill check, and the setting if one exists.

### Tests

- `AppRouter` (package or app-target unit test, whichever holds it): opening a source, a ticket link and Next each
  set detail-only visibility on a regular width, and leave it alone on compact.

### Done when

- `scripts/check-drift.sh` passes, and CI is green. The PR states what the AutoFill check found.
- Closeout (ADR-0005 D16), with a device gate whose check is § S1 device pass, below.

### S1 device pass

On the iPad in landscape: open the Capture tab and pick a source. The page fills the width, and the Due panel is
hidden. Bring the panel back with its button, tap **Next**, and the panel hides again. Open a listing's **Tickets**
from Coming up, and the browser opens at full width. Log out of one site and log in again, noting whether Passwords
offered the login.

**Not in S1:** anything about lists, and any change to iPhone's layout.

## S2 — Reading a list

**Goal:** the engine reads a list page into entries and matches each to Apple Maps, and a debug-only report says how
well that went on the Times' real page. There's no schema, and nothing is saved. Branch `m5/s2-reading-a-list`.

### Decisions pinned in this plan

- **`ListExtraction`** in `BrightLightsExtraction`, pure like the listing engine: `(document, pageURL) →
  ListExtractionResult`, holding the list's title and publisher when found, its entries, warnings, the rung used,
  and model usage. An entry is `ExtractedListEntry`: `rank: Int?`, `name`, `details: String?`, `blurb: String?`,
  `area: String?` (a neighborhood or borough, when the details give one, used only for matching), and
  `imageURL: String?` (the entry's photo, read but not saved until M6 gives places pictures, ADR-0012).
- **The ladder** (ADR-0011 D7): a schema.org `ItemList` whose items have names; otherwise the model rung, through
  `LLMClientKit` structured output with a fixed entry schema.
  - The model reads the page's main text, split into chunks of about 25,000 characters on paragraph boundaries,
    one call per chunk.
  - Results are merged in page order. An entry repeated across a chunk boundary (same rank and name) is kept once.
  - An entry without a name is dropped and counted. A rank that repeats or skips is a warning, not a drop.
  - Each call's reply limit is the engine's existing 16,000 tokens. A cut-off reply is reported and its chunk
    counts as incomplete, as listing extraction does.
- **`ListMatching`** in `BrightLightsPlaces`: entry → `ListMatch`, which is `.matched(MapPlace)`,
  `.uncertain([MapPlace])` (up to three candidates) or `.notFound`. It searches `MapPlaceSearchClient` for
  "name, area" (or the name alone), with the same New York bias as Add place. It's `.matched` only when the top
  result's name, normalized for case, accents, punctuation and a leading "The", equals the entry's or one contains
  the other. Otherwise it's `.uncertain`. Searches run at most four at a time.
- **A debug-only report.** In DEBUG builds, the Capture tab's toolbar menu has **Read as list (test)**. It runs both
  steps on the current page and shows a sheet: entries found, how many have a rank, details and a blurb, ranks
  missing or repeated, matched / uncertain / not found counts, model calls, tokens, and time taken. It lists the
  uncertain and not-found entries with their candidates. **Share** exports the report as JSON. It's never in a
  release build.

### The work

1. `ExtractedListEntry`, `ListExtractionResult` and `ListExtraction`, with the two rungs and chunking.
2. `ListMatch` and `ListMatching` over `MapPlaceSearchClient`.
3. The DEBUG report sheet and its Share.

### Tests (package)

- The `ItemList` rung on an invented fixture page, with and without ranks.
- The model rung with a stub client returning recorded output for an invented page of 60 entries across three
  chunks. Order is kept, a boundary duplicate is merged, a nameless entry is dropped and counted, and a repeated
  rank warns.
- Chunking splits on paragraph boundaries and never splits inside a paragraph shorter than the chunk.
- A cut-off reply marks its chunk incomplete.
- `ListMatching` with a stub search client: an exact name, "The" and accents, containment, a mismatch (uncertain
  with candidates) and no results.

### Done when

- `scripts/check-drift.sh` passes, and CI is green.
- Closeout (ADR-0005 D16), with a device gate whose check is § S2 device pass, below. The architect records the
  report's numbers in this file and amends the schema or S3 if they call for it, before S3 is dispatched.

### S2 device pass

On the iPad, logged in to the Times, open the 100 Best Restaurants page in the Capture tab. If the page loads
entries as you scroll, scroll to the end first, and note that you had to. Run **Read as list (test)**, then Share
the JSON to the PR, or paste its counts and the uncertain and not-found names. Keep the JSON out of the repo.

**Not in S2:** saving anything, the review screen, and a capture helper for lazy loading. If the page needs
scrolling or its Grid View to show every entry, S3 adds a capture helper (ADR-0005 Amendment 1).

### S2's report (2026-12-01)

Jon ran **Read as list (test)** on the Times' 100 Best Restaurants page, in an iPhone simulator with a Claude key.
The iPad's Capture toolbar didn't show (S2b item 9), and Debug builds aren't in TestFlight. The page showed every
entry without scrolling, so **S3 needs no capture helper**.

| | |
| --- | --- |
| Rung | model: the page has no named `ItemList` |
| Entries | 99 of 100, all ranked; rank 15 missing, no repeats, none dropped nameless |
| Details / blurbs / photos | 99 / 97 / 99 |
| Model | 4 calls, one after another; 43,240 tokens in, 33,042 out |
| Time | 365 s |
| Apple Maps | 22 matched, 3 uncertain, 0 not found, **74 search failed** |
| Title / publisher | the `h1`'s raw HTML / not found |

What it showed:
- **Apple Maps throttled the burst.** The first 25 searches in page order succeeded, and every one after failed.
  The 22 matches were all right.
- **The address settles what the name can't.** "Ho Foods" came back as three Whole Foods. Each entry prints a street
  address, which the model folded into the blurb.
- **"&" isn't "and".** "A&A Bake and Doubles" against "A&A Bake & Doubles Shop" was left uncertain.
- **Rank 15 fell between chunks:** 14 and 16 are both there, and no call was cut off.
- **Six minutes is too slow** for an import, and the first tap looked like nothing happened.
- **Without a frontier key, the model rung ran on-device,** whose context can't take a 25,000-character chunk.

## S2b — Reading a list, tuned

**Goal:** the reader gets every entry, matches nearly all of them, and says what it's doing, and Capture's toolbars
work on iPad and iPhone. There's no schema, and nothing is saved. Branch `m5/s2b-reading-a-list-tuned`.

### Decisions pinned in this plan

1. **Searches are paced, not burst.** `ListMatching` runs one search at a time, at most one every 1.5 seconds on
   `@Dependency(\.continuousClock)`. A search that fails as throttled (`MKError.loadingThrottled`, however
   `MapPlaceSearchClient` surfaces it) waits 30 seconds and retries, up to twice, before it's `.searchFailed`.
   Any other error is `.searchFailed` at once. The four-at-a-time limit goes.
2. **The address leads the search.** `ExtractedListEntry` gains `address: String?`: the street address as printed,
   without the website. The query is "name, address" when there's an address, else "name, area", else the name.
   The model's schema gains `address`, and its instructions keep the address and website out of the blurb.
3. **"&" counts as "and"** in `PlaceNameNormalization`, on both sides, before punctuation is dropped.
4. **Details keep their separators.** The model joins the printed detail cells with " · ", as in
   "Pakistani, Indian · $ · Queens".
5. **Chunks overlap.** Every chunk after the first opens with the whole paragraphs from the end of the chunk before
   it, up to 3,000 characters. An entry from chunk n+1 whose rank and normalized name match an entry from chunk n
   (nil rank equal to nil) is dropped. Same-named entries in one chunk are both kept.
6. **Model calls run in parallel,** at most four at once, and results merge in page order.
7. **Title and publisher read clean.** The title strips tags, turns `<br>` into a space, decodes entities with
   `ExtractionEngine.decodeEntities`, and collapses whitespace. Publisher is `og:site_name`, then the `ItemList`'s
   publisher, then nil.
8. **Reading a list needs a frontier key.** Before reading, the app checks
   `FrontierResolver().resolve(isConfigured: { apiKeyStore.key($0) != nil })`. With none, it says "Reading a list
   needs an API key. Add one in Settings → Model." and doesn't start. The engine never falls back to on-device for
   a list.
9. **Capture's toolbars work on both sizes.**
   - On a regular width with the sidebar collapsed (`.detailOnly`), Capture's top toolbar shows: Sources due and,
     in Debug, List tools. On 2026-12-01 neither showed on the iPad.
   - On compact width, the bottom bar fits on one line. Next and Capture stay as buttons, and **Mark as checked**
     moves into the ellipsis menu, which shows whenever there's a current source.
10. **The read shows progress, and keeps its result.** `ListExtraction` and `ListMatching` take a progress closure,
    and the report action shows it ("Reading the page: chunk 2 of 4", "Matching 37 of 99") in an overlay that also
    marks the read as started. The result is kept unless the page has moved to a different document. Compare URLs
    without their fragment. If it is discarded, say so.
11. **The report gains the new fields:** each entry's address, the throttle retries, and the time spent reading
    and matching, separately.

### The work

1. `BrightLightsExtraction`: items 2, 4, 5, 6, 7 and the progress closure.
2. `BrightLightsPlaces`: items 1, 2 (the query), 3 and the progress closure.
3. The app: items 8, 9, 10 and 11.

### Tests (package)

- Pacing: with a `TestClock`, five searches start 1.5 seconds apart. A throttled search retries after 30 seconds
  and succeeds. One throttled three times is `.searchFailed`. A non-throttle error fails at once.
- The query uses the address when there is one, then the area, then the name alone.
- Normalization: "A&A Bake and Doubles" matches "A&A Bake & Doubles Shop".
- Overlap: an invented entry whose text straddles a chunk boundary is found exactly once. Two same-named entries
  inside one chunk both survive.
- Parallel calls: a stub that answers chunk 2 before chunk 1 still yields page order, and never has more than
  four calls in flight.
- Title: an `h1` of nested spans with a `<br>` yields "The 100 Best Restaurants in New York City 2026".
  Publisher falls back from `og:site_name` to the `ItemList`'s.

### Done when

- `scripts/check-drift.sh` passes, and CI is green.
- Closeout (ADR-0005 D16), with a device gate whose check is § S2b device pass, below.

### S2b device pass

In an iPad simulator with a Claude key, open the Times' 100 Best Restaurants page in Capture with the sidebar
collapsed. Choose **Read as list (test)** from the toolbar, and progress shows until the report opens. Expected:
100 entries, no skipped ranks, a clean title, matched, uncertain and not found adding up to at least 95, no search
failed, and under three minutes. Paste the summary counts and the uncertain and not-found names in a comment on the
PR. Never paste the JSON: the repo is public. Then, in an iPhone simulator, Capture's bottom bar fits on one line.

**Not in S2b:** saving anything, the review screen, and LLMClientKit's on-device context error (a jon-platform fix).

### S2b's report (2026-12-01)

Jon read the same Times page in an iPad simulator with a Claude key, on a build of `fe51d0a`. Progress showed
the whole way, and Capture's bottom bar fits on one line on the iPhone.

| | |
| --- | --- |
| Rung | model |
| Entries | 102: all 100 ranks, no repeats, no skips, none dropped nameless, and 2 with no rank |
| Details / blurbs | 101 / 99 |
| Model | 4 calls in parallel; 47,289 tokens in, 37,638 out |
| Apple Maps | 87 matched, 15 uncertain, 0 not found, 0 search failed; 4 throttle retries |
| Time | 437 s: 120 s reading, 317 s matching |
| Title / publisher | "The 1 00 Best Restaurants in New York City 2026" / not found |

What it showed:
- **Each list search is two Apple Maps requests.** `MapPlaceSearchClient.liveValue.search` sends a
  points-of-interest request and an address request side by side, so 1.5 seconds a search is 80 requests a
  minute against Apple's 50 ("Tried to make more than 50 requests in 60 seconds"). That's also why S2's first
  25 searches, and no more, succeeded. The retries saved every search here, at 30 seconds each.
- **Pacing counts from the end of a search,** so each search's own time (about 0.45 s) adds to the 1.5 s.
- **Reading is now about two minutes,** four parallel calls that each write about 9,400 tokens, mostly blurbs.
  `blurb` is a schema column, so that stays.
- **The title splits "100".** `cleanTitle` turns every tag into a space, so a "1" and "00" in separate spans
  read "1 00".
- **Five minutes is the target now** (Jon, 2026-12-01), not three. An import is rare, and the progress shows the
  whole way. Getting under three would mean matching while still reading, which isn't worth its cost.
- **The uncertain ones are near-misses the address would settle.** A second run had 14 uncertain. Three are two
  places, or one inside another ("X and Y", "X at Y"), so Maps has the host's name. About six are one common word,
  where the top result is another place or a bare address. The rest are named a little differently in Maps. The
  printed address is in the query, but matching only compares names.
- **One entry had no rank,** an extra beyond the 100. That's for S3's review, where it can be kept or skipped.

## S2c — Reading a list, unthrottled

**Goal:** a list's matching stays under Apple Maps' limit, so it never waits on a throttle, a printed address
settles near-misses, the title reads clean, and the whole read takes under five minutes. There's no schema, and
nothing is saved. Branch `m5/s2c-reading-a-list-unthrottled`. MapPlacesKit is a jon-platform package, so this
dispatch is app-hosted (jon-platform `agent-collaboration.md` § Dispatches whose code lands in jon-platform): the
package PR first, then this app's companion PR.

### Decisions pinned in this plan

1. **MapPlacesKit gains a points-of-interest search.** `MapPlaceSearchClient` gets
   `searchPointsOfInterest(query, scope)`: one `.pointOfInterest` `MKLocalSearch` per search region, with the same
   region handling as `search`. It's additive. `search`, `complete` and `resolve` don't change, and the new
   initializer parameter has a default, so every app's existing `MapPlaceSearchClient(...)` still compiles.
   `testValue` returns `[]` for it, as for `search`.
2. **List matching uses it.** `ListMatching` calls `searchPointsOfInterest`, not `search`. A list is of places, so
   the address half added nothing, and with one request a search, 1.5 seconds is 40 requests a minute.
3. **Searches are paced start to start.** A search starts 1.5 seconds after the previous one started, or at once
   if that has already passed, on `@Dependency(\.continuousClock)`. The throttle retry (30 seconds, up to twice)
   stays as a backstop.
4. **Tags in a title vanish.** `cleanTitle` turns `<br>` into a space and removes every other tag without one,
   as a browser renders inline elements. Entities and whitespace are handled as now.
5. **A printed address settles a near-miss.** When names don't match (as now), a candidate whose street address
   has the printed address's house number and street, and whose name shares a word of three or more letters with
   the printed name, is `.matched`. The first such candidate wins. Street comparison is a pure function in
   `BrightLightsPlaces`: case-folded, "Street"/"St", "Avenue"/"Ave", "Road"/"Rd" and the like folded, ordinal
   suffixes dropped ("37th" is "37"). Without a printed address, matching is as now.

### The work

1. jon-platform, `packages/MapPlacesKit`: item 1, with its PR titled "M5 · S2c — MapPlacesKit points-of-interest
   search" and linking this section.
2. `BrightLightsPlaces`: items 2, 3 and 5. `BrightLightsExtraction`: item 4.

### Tests

- MapPlacesKit: `searchPointsOfInterest`'s request has `resultTypes == .pointOfInterest` and one request per
  region. Test it through the request-building function, as `search`'s region handling is tested, since
  `MKLocalSearch` can't run in tests.
- Pacing: with a `TestClock` and a stub search that takes 1 second, five searches start 1.5 seconds apart, not
  2.5. A stub that takes 2 seconds starts the next at once.
- Matching calls `searchPointsOfInterest` and never `search`. A stub `search` records an issue if it's called.
- Title: `<h1><span>The </span><span>1</span><span>00</span> Best Restaurants<br>in New York City 2026</h1>`
  yields "The 100 Best Restaurants in New York City 2026".
- Address: invented fixtures. "Little Bakery at Big Cafe" with a printed "12 Example Avenue" matches a candidate
  "Big Cafe Grill", "12 Example Ave" (neither name contains the other, so only the address settles it). The same
  candidate at "14 Example Ave" stays uncertain. So does a candidate at the printed address whose name shares no
  word ("Other Place"). "37th Road" equals "37 Rd".
- Existing ListMatching tests move to the new closure. The throttle tests still pass as written.

### Done when

- The MapPlacesKit PR merges first, with the verification it ran listed in its body. The app PR then passes
  `scripts/check-drift.sh`, and CI is green.
- Closeout (ADR-0005 D16), with a device gate whose check is § S2c device pass, below.

### S2c device pass

In an iPad simulator with a Claude key, read the Times' 100 Best Restaurants page from Capture with **Read as list
(test)**. Expected: 100 ranked entries, no skipped ranks, the title "The 100 Best Restaurants in New York City
2026", at least 90 matched, matched, uncertain and not found adding up to at least 95, no search failed,
**0 throttle retries**, and under five minutes. Give the architect the summary counts and the uncertain and
not-found names, never the JSON: the repo is public.

**Not in S2c:** saving anything, the review screen, and matching while reading.

### S2c's report (2026-12-02)

Jon read the same Times page in an iPad simulator with a Claude key, on a build of `d330e94`.

| | |
| --- | --- |
| Entries | 101: all 100 ranks, no repeats, no skips, and 1 with no rank |
| Details / blurbs | 100 / 99 |
| Model | 4 calls; 47,345 tokens in, 37,596 out |
| Apple Maps | 88 matched, 4 uncertain, 0 not found, 9 search failed; 0 throttle retries |
| Time | 279 s: 126 s reading, 153 s matching |
| Title | "The 100 Best Restaurants in New York City 2026" |

What it showed:
- **The throttle is gone,** and the read is inside five minutes.
- **The 9 failures are really not found.** `MKLocalSearch` throws `MKError.placemarkNotFound` when a search
  finds nothing (checked on 2026-12-02, for points-of-interest and combined searches alike), and `ListMatching`
  counts any non-throttle error as a failure. Before S2c, the address half of the search answered with the bare
  address, so these 9 were among S2b's uncertain ones.
- **A points-of-interest search on "name, printed address" can find nothing** where the name alone would. All 9
  are places Maps knows, including a few well known ones; two are one place inside or beside another.
- **The 4 uncertain are short or common names,** for S3's review.

## S2d — Reading a list, found

**Goal:** an entry Maps can find is never a failure, and an address that hides a place doesn't stop the search.
There's no schema, and nothing is saved. Branch `m5/s2d-reading-a-list-found`. App only: no jon-platform change.

### Decisions pinned in this plan

1. **Nothing found isn't a failure.** In `ListMatching`, a search that throws `MKError.placemarkNotFound` (in
   `MKErrorDomain`) has no candidates, like an empty result. Only other non-throttle errors are `.searchFailed`.
2. **An empty search widens.** The queries form a ladder: "name, address" when there's an address, then "name,
   area" when there's an area, then the name alone, without repeats. An entry tries the next only when the one
   before found nothing, and stops at the first that finds candidates. Each step is a search, paced as now (1.5
   seconds start to start), with the throttle retry per search. The first query is the one S2b pinned.
3. **The address check still applies** to candidates from any step, with the printed address (S2c item 5).
4. **The report shows the step that found each entry** ("address", "area", "name"), and nothing for one not
   found.

### The work

1. `BrightLightsPlaces`: items 1 to 3.
2. The app: item 4.

### Tests (package)

- `placemarkNotFound` on every step is `.notFound`, not `.searchFailed`, and makes one search per step. Another
  error still fails at once, without widening.
- Ladder: an entry with an address and an area whose first search finds nothing searches "name, area" next, and
  stops there when that finds a candidate. One with neither searches the name once.
- Pacing: with a `TestClock`, an entry's second step starts 1.5 seconds after its first.
- An invented "Little Bakery at Big Cafe" whose address search finds nothing, and whose name search finds "Big
  Cafe Grill" at the printed address, is matched.

### Done when

- `scripts/check-drift.sh` passes, and CI is green.
- Closeout (ADR-0005 D16), with a device gate whose check is § S2d device pass, below.

### S2d device pass

In an iPad simulator with a Claude key, read the Times' 100 Best Restaurants page with **Read as list (test)**.
Expected: no search failed, at least 94 matched, 0 throttle retries, and under five minutes. Give the architect
the summary counts and the uncertain and not-found names, never the JSON: the repo is public.

**Not in S2d:** saving anything, the review screen, and splitting "X and Y" names into two places.

## S3 — Lists

**Goal:** Jon imports a list from the Capture tab, reviews it, and finds it in a new Lists screen with its score.
Re-importing shows what's new and what left. Branch `m5/s3-lists`. **Adds two synced tables, so Jon merges it,**
after the architect's CloudKit steps (jon-platform `persistence-and-sync.md` § Adding a synced table or column).

### Decisions pinned in this plan

The decisions pinned on 2026-11-30 stand, and S3's expansion on 2026-12-02 settled the rest. This list holds both.
One widens: Skip, pinned for a not-found row, is offered on every row in the review (item 12, amended at review).

**The schema and its writer**

1. **Schema:** `placeLists` and `placeListEntries`, exactly as pinned above, in migration "Add place lists v10".
   Both join the `SyncEngine`'s tables, and their fields join `cloudkit-expected-fields.txt`.
2. **`PlaceListOperations`** in `BrightLightsSchema` is the only writer: import, re-import, rename and delete a
   list. `PlaceOperations.deletePlace` also deletes the place's entries in its transaction.
3. **New places** start as `.toTry(.someday)`, with their kind from the Apple Maps category
   (`PlaceKind(pointOfInterestCategory:)`). `PlaceOperations.add` gains a `standing` parameter, defaulting to
   `.toTry(.normal)`. An entry whose Maps place already exists (same `mapItemIdentifier` in the household) links
   to it, through `PlaceOperations.add`'s existing dedupe.
4. **Been** on a new place makes it `.tried(nil)`. On an existing to-try place it does the same. It never changes
   a tried or not-for-us place. The write reads each place's standing inside the transaction, so a change Wendy
   synced while the review was open wins.
5. **Import writes everything in one transaction:** the list, its entries, new places and Been standings. IDs
   come from `@Dependency(\.uuid)`, and days are New York days, as for visits.

**Reading and matching**

6. **Import as list** joins **List tools** in the Capture toolbar's one primary-action group, which is now in
   every build. **Read as list (test)** stays beside it in Debug builds. Import reads the page as S2d does, with
   the same progress and discard rules: `BrowserModel`'s list-read state records what the read is for (report or
   import), and a finished import opens the review.
7. **A list is its page.** Its identity is the page URL without fragment, query or trailing slash, compared
   case-insensitively on the host. When two lists share it (two devices imported offline), a re-import updates
   the older (`createdAt`, then `id`).
8. **A re-import matches entries by their printed name before it searches.** A read entry whose normalized name
   (`PlaceNameNormalization`) equals an existing entry's `nameAsListed` is that entry, current or left. Repeated
   names pair in rank order. Only the rest go to `ListMatching`, so a re-import of an unchanged list makes no Maps
   searches.

**The review**

9. **The review is for incoming places from any door** (ADR-0014 D6). It's built over an `IncomingPlaces` value
   in `BrightLightsPlaces` whose `origin` is an enum with one case now, `.list`, carrying the page URL, the
   title and publisher, and on a re-import the list it updates. M7 adds `.chat`. Each row has a name, area,
   address, its match, Been, and an optional picture URL (carried, not saved: M6 saves it), plus list fields of
   its own: rank, details line and blurb. M7 adds a reason and labels.
   `IncomingPlaces` holds the rules (ordering, resolving, skipping, duplicates, whether Import is enabled) as pure
   value code, and an `@Observable` `ListImportModel` in the app drives the screen, with one `Destination` enum.
10. **Evidence first** (jon-platform `semantic-fidelity.md`): the review is the boundary's check, and
    `IncomingPlaces` declares itself review-dependent. Each row shows the rank, the name and address as printed,
    and the matched place's name and address side by side. A match that `ListMatching` found by the name alone
    (S2d's `foundAt == .name`) for an entry that printed an address says **by name only**.
11. **Order:** rows that need a look come first (uncertain, not found, search failed, and duplicates), then the
    rest in rank order, unranked last by printed name.
12. **Fixing a row:** any row's match can be changed. Tapping it offers its candidates and **Search Maps**, the
    same search Add place uses, prefilled with the printed name. That search moves out of `PlacesView` into a
    shared picker that returns a `MapPlace`. **Skip** is offered on every row in the review, with Undo
    (widened at review from rows that need a look: a fixed row can still be left out). A skipped entry isn't written, and the next re-import offers it again.
13. **One place, one entry.** An entry's ID is derived from the list and the place, so two entries matched to one
    place can't both be written. Between two rows, the better-ranked keeps it. Against an entry the re-import
    already found by name, that entry keeps it. The row that loses shows "Same place as #14" among the rows that
    need a look, until its match changes or it's skipped.
14. **Been** shows the place's standing for an existing place: tried is on and locked (a standing change is made
    in the place's detail), not for us shows "Not for us" with no toggle, and a to-try or new place's toggle starts
    off.
15. **Import** is enabled once every row is matched or skipped. Its title counts what it writes: "Import 100".
    It then lands on the list's screen in Lists.
16. **The header:** on a first import, the list's title and publisher, editable before Import. On a re-import, the
    list's name, and the title and publisher don't change.

**Re-import**

17. **A re-import's review** shows only the new entries, to review as above, then **Left the list**, listed with no
    action, then a line counting the entries that update without review. **Left the list** follows the rows: an
    entry whose place a new row resolves to isn't listed (item 18). With nothing new and nothing gone, the button
    reads **Update**.
18. **On Import:** a known entry gets the latest rank and as-listed fields, and loses its `leftOn` if it had one.
    A new entry gets `firstSeenOn` today. An existing current entry the read didn't find gets `leftOn` today,
    unless a new row resolved to its place, which makes it that entry, with its fields updated. `importedAt`
    updates. Rows keep their IDs: nothing is deleted and reinserted.

**Lists**

19. **The screen:** `AppScreen.lists`, "Lists", `list.number`. On iPad and Mac it's in the sidebar after Places.
    On iPhone it's the last tab, under More (ADR-0011 D10), so `AppScreen` gets a sidebar order and a tab order.
    It's a plain screen in the shell, with no navigation container of its own.
20. **Lists' root** shows each list with a score ring and "31 of 100", and the publisher. A row's context menu
    has **Rename**, **Open page** (the list's page in Capture, through the router, for a re-import) and
    **Delete list**, which confirms that the places stay. With no lists, the screen says how to import one.
21. **A list's screen** has the score line, "31 of 100 · 6 our places · 2 not for us", and **All** and **Not yet**
    (to-try places only), a device-local choice. Its rows are in rank order: rank, the name as listed, the details
    line, the verdict when there is one, and the check mark. Tapping a row opens the place's detail. The context
    menu has **Open place** and **Log visit**. A to-try row's swipe action is **Been**. *Formerly on the list*
    comes last, with each entry's left day.
22. **The check mark** is the control (jon-platform `ui-and-platforms.md` § Row actions). On a to-try entry, a tap
    makes the place tried at once (ADR-0011 D3) and opens a **Been** sheet with a verdict (Decide later by default)
    and an optional visit (day and meal). Skipping it leaves the place tried with no verdict. A checked mark does
    nothing on a tap: unchecking is a standing change in the place's detail. A not-for-us entry shows "Not for us"
    in place of the mark.
23. **The score** is a pure projection in `BrightLightsPlaces` over any set of places: been (tried, any verdict),
    our places, not for us, and the count. For a list, the set is its current entries whose place exists, so
    formerly listed entries don't count. M8's lenses pass their own set. **A list's screen is a view over a set of
    places** plus the list's own parts (rank, as-listed fields, Formerly on the list), so a lens can show the same
    rows, filter and score without them.

### The work

1. `BrightLightsSchema`: the migration, `PlaceList` and `PlaceListEntry` with the derived entry ID,
   `PlaceListOperations`, the household convergence rule, `PlaceOperations.add`'s standing and `deletePlace`'s
   entries, the sync tables, and `cloudkit-expected-fields.txt` (items 1 to 5, 18).
2. `BrightLightsPlaces`: `IncomingPlaces` (items 9 to 16), page identity and re-import matching (7, 8, 17), and
   the list projection and score (21, 23).
3. The app: Import as list and the read's purpose (6), `ListImportModel` and the review screen (9 to 17), the
   shared Maps picker (12), Lists, its list screen and the Been sheet (19 to 22).

### Tests

Package:
- Migration v10 creates both tables and their indexes, and the expected-fields test covers them.
- An entry's derived ID is stable, and the same list and place make one entry.
- Import writes the list, entries and new places (`.toTry(.someday)`, kind from the category), links an existing
  place by `mapItemIdentifier`, and applies Been only to new and to-try places. A place made tried or not for us
  after the review opened keeps its standing.
- Re-import: a known entry's rank and as-listed fields update and its ID holds; a new entry gets today's
  `firstSeenOn`; a missing one gets `leftOn`; one that returns loses it; a new row resolved to a place already on
  the list updates that entry rather than adding one; the title and publisher don't change.
- Re-import matching: known entries by normalized printed name, including left ones, with repeated names paired
  in rank order; only the rest are searched.
- Page identity ignores fragment, query and trailing slash; with two lists for one page, the older is updated.
- `deletePlace` deletes the place's entries. Deleting a list deletes its entries and keeps the places. Rename.
- Household convergence: a private loser's lists move to the survivor, with their entries; a shared loser's lists
  go with it.
- `IncomingPlaces`: order (needs a look first, then rank, unranked last); resolving and skipping, with Undo;
  "Same place as" keeps the better rank, and a known entry beats a new row; Left the list drops an entry a new
  row resolves to; Import is enabled only when every row is matched or skipped; Been's
  starting state per standing; **by name only** only for an entry with a printed address.
- Score: counts been, our places and not for us; left entries and missing places don't count. The list
  projection's order, Not yet, and Formerly on the list ordered by left day, latest first.

App (`BrightLightsTests`):
- `ListImportModel`: a re-import of an unchanged list searches nothing, and its button reads Update. Import's
  title counts the written rows.
- Screen order: Lists follows Places in the sidebar order and is last in the tab order.

### Done when

- `scripts/check-drift.sh` passes, and CI is green.
- The architect has run the CloudKit steps for both tables and Jon has OK'd the diff, before the merge.
- Closeout (ADR-0005 D16), with a device gate whose check is § S3 device pass, below.

### S3 device pass

Jon deploys `placeLists` and `placeListEntries` to Production, runs `testflight`, and installs on the iPad and
iPhone. On the iPad, open the Times' 100 Best Restaurants page in Capture and choose **Import as list**. Progress
shows, then the review: rows that need a look come first. Fix one by a candidate and one with Search Maps, skip
one, and turn Been on for three you've been to. Import lands on the list, and its score counts the three. Tap the
check mark on another, choose a verdict, and see the score go up. On the iPhone, Lists is under More with the same
score, and so it is on Wendy's phone. Back on the iPad, **Open page** and **Import as list** again: the review shows
nothing new (or only what's new), makes no Maps searches, and offers **Update**. Report how long each import took.

**Not in S3:** the map, Places' On a list filter and a place's lists (S4), pictures (M6), and chat's door (M7).

## S4 — Lists on the map

**Goal:** the list layer shows up where places do. A list has a map with its ranked pins. A place's detail says which
lists it's on and opens them. Places filters to a list. Branch `m5/s4-lists-on-the-map`. It closes M5. **It adds one
synced column, `placeLists.shortName`, so Jon merges it,** after the architect's CloudKit steps (jon-platform
`persistence-and-sync.md` § Adding a synced table or column).

### Decisions pinned in this plan

The three decisions pinned on 2026-11-30 stand. S4's expansion on 2026-12-02 settles the rest, and this list
holds both. Jon asked the same day for the short name to be editable, which adds `shortName` (item 6).

**A list's map**

1. **A list's screen shows its places on a map, as Places does.** On iPad and Mac the rows sit beside the map. On
   iPhone, a **List · Map** segmented control switches between them, and the choice is device-local, like Places'.
   This is the "view over a set of places" from S3 item 23, so M8's lenses reuse the same layout.
2. **The map shows the rows the list is showing.** It follows **All** and **Not yet**, and *Formerly on the list*
   isn't on it.
3. **A pin shows the rank** as its monogram ("14"). An unranked entry shows its place kind's symbol.
   **Been** (tried, any verdict) is green, **not yet** (to try) is the accent color, and **not for us** is gray.
   An out-of-season place is dimmed, as on Places' map.
4. **Tapping a pin opens the place's detail**, as a row does. Tapping elsewhere on the map does nothing: adding a
   place stays in Places.
5. **The pins are a pure projection** in `BrightLightsPlaces`: `PlaceListProjection` gains each row's pin (place,
   rank, style). The app draws them. Places' own map isn't changed.

**A place's lists**

6. **A list has a short name, which Jon can edit.** It's the list's `shortName` when that's set. Otherwise it's
   worked out from the list's fields:
   - **The rule:** take the publisher, drop a leading "The", and keep it whole if it's one word, or use its words'
     initials if it's several. Then add the first number in the title. "The New York Times" with "The 100 Best
     Restaurants in New York City" gives "NYT 100", and "Eater" with "The 38 Essential Restaurants" gives
     "Eater 38". With no publisher, it's the title cut to 16 characters. `PlaceListShortName` in
     `BrightLightsPlaces` holds this rule.
   - **Editing:** **Rename** gains a **Short name** field below Title and Publisher, filled with the short name as
     it shows. Saving stores it trimmed. Saving it blank, or unchanged from the worked-out name, stores nil, so a
     list nobody has named keeps following its title and publisher. `PlaceListOperations.rename` takes it.
   - **Import never sets it,** and a re-import leaves it alone, as it does the title.
7. **Membership is a projection** in `BrightLightsPlaces` over lists and entries: for each place, its *current*
   entries (no `leftOn`), ordered by the list's `createdAt` and then `id`. A place that left a list isn't on it.
8. **A place's detail has a Lists section** when the place is on one or more: one row per list, "NYT 100 · #14"
   (just "NYT 100" for an unranked list). Tapping a row opens that list in Lists. The section is read-only:
   entries are changed by importing.
9. **Opening a list goes through the router.** `AppRouter.openList(_:)` selects Lists and sets its path to that
   list. On iPhone that's the Lists tab under More. Lists' navigation becomes value-based: a path of list IDs, kept
   in the shell like New's, with `navigationDestination(for:)`, which replaces `NavigationLink(destination:)`. A
   place's detail shown in a sheet dismisses first.
10. **A check-sheet row shows its place's first list** (item 7's order) as a badge after the name: "NYT 100 · #14".
    A place on no list shows none.

**The On a list filter**

11. **Places gains an On a list filter**, a menu beside More, after ADR-0007 D5's filters. Its choices are
    **Any place** (off, the default), **On any list**, and then each list by its short name. Its label reads
    "On a list" when off and the short name when a list is chosen.
12. **It combines with the other filters.** NYT 100, To try and Food together give the list's untried
    restaurants, on both the map and the check sheet. The check sheet's groups don't change.
13. **It's device-local**, kept in app storage as the others are: empty for Any place, `any`, or a list's ID. A
    stored list that no longer exists reads as Any place.
14. **The filter lives in `PlaceFilter`.** It gains a list choice, and `PlaceCheckSheet` takes the membership from
    item 7, so the rule stays in one tested place.

### The work

1. `BrightLightsSchema`: migration v11, `PlaceList.shortName`, `PlaceListOperations.rename`'s short name, and the
   two fields in `cloudkit-expected-fields.txt` (6).
2. `BrightLightsPlaces`: `PlaceListShortName` (6), the membership projection (7, 10), the pins on
   `PlaceListProjection` (3, 5), and `PlaceFilter`'s list choice with `PlaceCheckSheet` taking membership (11 to 14).
3. The app: Rename's Short name field (6), the list screen's map and its iPhone mode (1 to 4), the Lists section in a place's detail (8),
   `AppRouter.openList(_:)` and Lists' value-based navigation (9), the check-sheet badge (10), and the On a list
   menu (11 to 13).

### Tests

Package:
- Migration v11 adds `shortName` to `placeLists`, and the expected-fields test covers it.
- Short name: a publisher with several words, a one-word publisher, a leading "The", no number in the title, and no
  publisher. A stored `shortName` wins over the rule.
- Rename stores a typed short name trimmed, and stores nil for a blank one or one equal to the worked-out name. A
  re-import keeps a stored short name.
- Membership: current entries only, ordered by the list's `createdAt` then `id`; the badge text with and without
  a rank; a place on no list has none.
- Pins: rank as monogram, kind symbol when unranked; been, not yet and not for us styles; Not yet's map shows only
  to-try rows; formerly listed entries have no pin.
- `PlaceFilter`: Any place includes everything the other filters allow. On any list keeps only places with a
  current entry. A chosen list keeps only its places. It combines with kind, meal and standing. A list ID with no
  list reads as Any place.

App (`BrightLightsTests`):
- `AppRouter.openList(_:)` selects Lists and sets the path to that list, from any screen.

### Done when

- `scripts/check-drift.sh` passes, and CI is green.
- The architect has run the CloudKit steps for `placeLists.shortName` and Jon has OK'd the diff, before the merge.
  Done early, on 2026-12-02: Development has `shortName` as `ENCRYPTED STRING`, with its modification-time field.
  The review checks the code matches: a nullable `String` column named `shortName`.
- Closeout (ADR-0005 D16), with a device gate whose check is § S4 device pass, below. It ticks S4 and closes M5.

### S4 device pass

Jon deploys `placeLists.shortName` to Production, runs `testflight`, and installs on the iPad and iPhone. On the
iPad, open the Times list in Lists. The map beside the rows shows ranked pins, been in
green. Switch to **Not yet**: the been pins go. Tap a pin, and the place's detail opens. Its Lists section reads
"NYT 100 · #14". Tap it and land on the list. In Places, choose **On a list → NYT 100** with **To try** and
**Food**: the map and the check sheet show only the list's untried restaurants, and each row carries its NYT 100
badge. In Lists, **Rename** the list's short name to "Times 100": the badge and the filter's menu follow. Clear it,
and "NYT 100" comes back. On the iPhone, the list's **Map** mode shows the same pins and the new name.

**Not in S4:** pictures on pins or rows (M6), a list's lenses (M8), and lists of our own (ADR-0007 still rejects
them).
