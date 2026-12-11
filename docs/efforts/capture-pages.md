# Effort — Capture pages

**Status:** Ready · **Summary:** A manual source can keep a list of pages to capture (for Oh My Rockness: Recommended,
Popular, a venue page or two). **Capture all** walks them in the browser, scrolling each until it stops growing,
captures each, and shows a checklist; then one Review covers them all. The Capture bar says when a page is
capturable but won't capture itself, and an aggregator's shows at a venue the mini already reads are hidden rather
than doubled. One new synced column.

**Implements:** [ADR-0005](../decisions/0005-rounds-and-browser-capture.md) (rounds and browser capture);
[ADR-0003](../decisions/0003-the-mac-checks-the-sources.md) (what the mini reads); jon-platform
`persistence-and-sync.md` (adding a synced column). Branch `effort/capture-pages`. Queued after
[places-and-capture-polish](archive/places-and-capture-polish.md), whose Capture `…` menu and source-settings sheet this
builds on.

## What Jon saw (2026-12-11)

"Oh My Rockness is a great source of shows, but I can't tell what's capturable and what isn't. What I really want is
to go to /shows/recommended, /shows/popular, /venues/brooklyn-paramount… capture all the events, even if I have to
navigate to a second page for some, and then process all."

What the architect found:
- Oh My Rockness pages are a JavaScript shell that loads shows from an API needing a token the page's script
  supplies. The mini can't read it and mustn't work around that; the in-app browser loads it normally. Each page
  loads 50 shows and fetches more on scroll.
- `SourcePageMatcher.allowsPassiveCapture` is true only for venues and presenters, so an aggregator page does
  nothing on load and nothing says to tap Capture.
- `BrowserCapture` reconciles with `complete: false`, so captures of several pages add up. Nothing is lost by
  capturing page 2.
- An aggregator's venue lands in `Listing.room`. Jon's database already holds 43 Oh My Rockness listings at Brooklyn
  Steel, which the mini also reads from its own feed. Listings aren't matched across sources.

## The work

### A — A source's capture pages (schema)

**Decisions pinned:**
- **Migration "Add capture pages v19"** (or the next free version): one nullable TEXT column on `sources`,
  `capturePages`, holding a JSON array of `{ "title": String, "url": String }` in order. Add it to `Source` as the raw
  string, with a typed accessor in the library (`[CapturePage]`, decode failure reads as empty) and a pure function
  that returns the new encoded value for add, remove, rename and move. Follow `persistence-and-sync.md` for a new
  synced column: add it to `EXPECTED_SCHEMA_FIELDS` / `cloudkit-expected-fields.txt` and put a validated Development
  proposal in `docs/cloudkit/`, as source-fixes did. The import waits for Jon.
- No registry or seeding change: Jon adds pages from the browser (B).

### B — Adding and editing them

**Decisions pinned:**
- **Capture's `…` menu** gains **"Add this page to *source*'s capture pages"** (`plus.rectangle.on.rectangle`) when
  the current page matches the current rounds source (`SourcePageMatcher`) and isn't already in its list (compare
  URLs without fragment). The title is the page's title, trimmed of the site name after " | " or " - "; empty falls
  back to the URL's path. A confirmation overlay reads "Added to Oh My Rockness NYC · 3 pages".
- **The source's settings** (`SourceDetailView`, reached from Settings → Sources and from Capture's `…` menu) gains a
  **Capture pages** section: one row per page (title, then the URL's path in `.secondary`), in order. Tap a row to
  rename it (a prompt). Swipe to delete. Reorder with the system handles in edit mode (an `EditButton` in the
  section header, iOS only, as Labels does). Empty reads "Browse to a page in Capture and add it from the … menu."

### C — Capture all

**Decisions pinned:**
- **When the current rounds source has capture pages,** the Capture step reads **"Capture all N"**
  (`square.stack.3d.down.right`) and runs the walk. **"Capture this page"** moves into the `…` menu. A source with no
  capture pages is unchanged.
- **The walk**, in a `@MainActor` model method on `BrowserModel` (or a small model beside it), one page at a time,
  in order:
  1. Load the page in the Capture browser and wait for it to finish loading.
  2. **Scroll until it stops growing:** scroll to the bottom with JavaScript, wait 1.5 s, read
     `document.body.scrollHeight`; stop when the height is unchanged twice in a row, or after 12 scrolls. The stop
     rule is a pure function over the sequence of heights, unit-tested.
  3. Capture through the existing `capture(page:sources:assignedSource:)` path with the source assigned, so each
     page is one model call as today.
  4. Wait 3 s before the next page (politeness: one page at a time, no parallel loads).
- **Progress** shows in the existing top overlay style: a checklist of the pages, each pending, "Reading…", "✓ 48
  shows · 12 new" or "✗ *reason*", and a **Stop** button that cancels after the current step. A page that fails
  (load error, no listings, capture error) is marked and the walk moves on.
- **When the walk ends**, the overlay stays until dismissed and reads "N pages · M shows · K new". The Review step
  is prominent with the source's whole new count, as today. The walk doesn't mark the source checked; Done does.
- Navigating away or switching source cancels the walk.
- Pages that paginate by link rather than by scroll are handled by adding page 2 as another capture page. No
  next-link following.

### D — Say when a page is capturable

**Decision pinned:** in `captureStatus`, when there's no report yet and the page matches a source that doesn't
capture passively, the status reads "*Source* · tap Capture to read this page" (or "tap Capture all" when C applies),
instead of only the source's name.

### E — Don't double a venue the mini already reads

**Decisions pinned:**
- **One pure predicate in the library:** an aggregator listing is *covered* when its source's `type` is
  `"aggregator"` and its `room`, normalized with `PlaceNameNormalization.normalized`, equals the normalized `name` of
  an active (not retired) source in the same household whose `mode` is automated and whose `type` is `"venue"`.
- **At capture,** covered listings from an aggregator aren't written. The capture report counts them ("6 skipped:
  the mini reads Brooklyn Steel"), and the walk's checklist line includes the skipped count.
- **In the projections,** `NewProjection` and `WhatsOnProjection` leave covered listings out, so the ones already
  stored (Brooklyn Steel today) disappear from Events to Review and What's on without a data migration. Nothing is
  deleted.

## Tests

- Unit: `[CapturePage]` encode/decode, including bad JSON reading as empty; add (no duplicate URL, fragment
  ignored), remove, rename, move.
- Unit: the scroll stop rule: grows then holds twice → stop; never holds → stops at 12; holds immediately → stops
  after two reads.
- Unit: the title trimming for added pages.
- Unit: the covered predicate (match after normalization, retired and manual sources don't count, venue type only,
  non-aggregator listings never covered) and its use in `NewProjection` and `WhatsOnProjection`.
- Unit: the migration runs on the previous version's database and existing sources read `capturePages` nil.
- UI test: seeded source with two invented capture pages → its settings list both in order → rename one → delete
  the other.
- The walk itself loads real pages, so it's checked on the device gate, not in a test. Every fixture is invented:
  the repo is public, and no captured third-party page goes in the repo.

## Device pass

The completing PR adds this gate to `device-passes.md`:

`- **capture-pages:** Jon imports the Development schema and deploys sources.capturePages to Production, then
TestFlight on the iPad. Capture → Oh My Rockness → browse to /shows/recommended → the status says tap Capture → … →
Add this page; do the same for /shows/popular and the Brooklyn Paramount venue page → Settings → Sources → Oh My
Rockness lists three pages; rename one. Back in Capture, Capture all 3 → each page scrolls, captures and ticks with
its counts, with a pause between → Review covers all the new shows → Done. Brooklyn Steel shows from Oh My Rockness
are gone from Events to Review. Tell the architect what still looks off.`

## Done when

- A through E are in, and the tests above pass.
- The Development schema proposal is in `docs/cloudkit/`, validated, and the expected-fields list carries the
  column.
- The build is green through `quiet-run`, and SwiftLint is clean.
- closeout (ADR-0005 D16).
