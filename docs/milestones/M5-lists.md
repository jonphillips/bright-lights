# M5 — Lists

*Architect, 2026-11-30. Arc: from places captured one at a time to a published list (the New York Times' 100 best
restaurants first) imported in one pass, every entry a place, with a score for how Jon and Wendy are doing on it.
Decisions: [ADR-0011](../decisions/0011-place-lists.md) and
[ADR-0005 Amendment 4](../decisions/0005-rounds-and-browser-capture.md#amendment-4--room-to-read-and-logging-in-2026-11-30).
The repo is public, so every fixture is an invented list, and no list's real text is ever committed.*

## Slice ledger

- [x] **S1** — Room to read
- [x] **S2** — Reading a list
- [ ] **S2b** — Reading a list, tuned
- [ ] **S3** — Lists
- [ ] **S4** — Lists on the map

Each slice is one dispatch, in this order. S1, S2 and S2b are expanded below. The architect expands S3 and S4
here before dispatching them. S2b was added on 2026-12-01 from S2's report on the real Times page (§ S2's report),
and S2b's rerun of that report comes before S3's expansion. The goals and pinned decisions already written for S3
and S4 are part of this plan.

**Amended 2026-11-30 for what follows M5** (ADR-0012 to ADR-0015): S2 reads each entry's photo URL, S3's review
is built for incoming places from any door, and the screens S3 and S4 build show any set of places with a score,
so lenses (M8) reuse them.

**Merges:** S3 adds synced tables, so Jon merges it. The architect merges the rest on approve.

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

## S3 — Lists

**Goal:** Jon imports a list from the Capture tab, reviews it, and finds it in a new Lists screen with its score.
Re-importing shows what's new and what left. Branch `m5/s3-lists`.

### Decisions pinned in this plan

- **Schema:** both tables, exactly as pinned above.
- **Import as list** is in the Capture tab's toolbar menu on any page (ADR-0011 D6). It reads and matches as S2
  does, then opens the review.
- **The review is for incoming places from any door,** not only lists. It's built over an `IncomingPlaces` batch
  whose origin is a list (now) or a chat (M7, ADR-0014 D6), and whose rows carry a name, an area, a match, Been,
  and optional fields a later door fills: a reason, labels, a picture. S3 shows only what a list provides, and
  the list's rank and details are its own fields on the row.
- **The review** (ADR-0011 D8) lists every entry in rank order: rank, name as listed, details line, and the match
  with its address. A place that already exists shows its standing. Uncertain and not-found rows come first and can
  be fixed by picking a candidate or searching. A not-found entry can also be skipped. Each row has a **Been**
  toggle, on already for a place that's tried. **Import** writes everything in one transaction.
- **New places** start as `.toTry(.someday)`, with their kind from the Apple Maps category. **Been** on a new
  place makes it `.tried(nil)`. On an existing to-try place it does the same. It never changes a tried or not-for-us
  place.
- **A re-import** of a known page URL shows only what's new (to review as above) and what left (listed, with no
  action needed). Rank and the as-listed fields update without review.
- **`PlaceListOperations`** in `BrightLightsSchema` is the only writer: import, re-import, rename, delete a list.
  `PlaceOperations.delete` also deletes the place's entries.
- **Lists** (`AppScreen.lists`, "Lists", `list.number`), placed after Places. Its root lists each list with its
  score ring and "31 of 100". A list's screen shows its entries in rank order, each with a check mark for been, the
  verdict when there is one, and the details line. Tapping the check mark on an unchecked entry runs ADR-0011 D3.
  Tapping the row opens the place. *Formerly on the list* is a section at the end. Filters: **All** and **Not yet**.
- **The score** is a pure projection in `BrightLightsPlaces` over any set of places: been (tried), our places, not
  for us, and the count. For a list, the set is its current entries, so formerly-listed entries don't count. M8's
  lenses pass their own set.
- **The list screen is a view over a set of places** plus what's list-specific (rank, as-listed fields, Formerly
  on the list), so a lens can show the same rows, filters and score without the list parts.

## S4 — Lists on the map

**Goal:** the list layer shows up where places do. Branch `m5/s4-lists-on-the-map`.

### Decisions pinned in this plan

- **A list's map.** A list's screen has a map mode with its places: been and not yet in different styles, and the
  rank on each pin.
- **Places shows list membership.** A place's detail lists its lists with rank ("NYT 100 · #14"), each opening the
  list. Rows on the check sheet show the first list's short badge.
- **An On a list filter** in Places, with a list picker, alongside ADR-0007 D5's filters. It's device-local, like the
  others.
