# Effort — The list button in Capture

**Status:** Dispatched · **Summary:** Importing a list moves from the top-right menu to a **List** button in Capture's
bottom bar: **Import list** on a new page, **Update list** and **Add list photos** on a list we already have. The
leftover **Read as list (test)** report goes. The web page fills the browser again after the sidebar or the inspector
changes its width. The robots.txt reader stops treating commented-out lines as rules. No schema change.

**Implements:** [ADR-0011](../../decisions/0011-place-lists.md) D6 (import is an explicit action in the Capture tab) and
[ADR-0012](../../decisions/0012-place-pictures.md)'s **Add list photos**. Where the action sits is Jon's call from
2026-12-06: a bottom-bar button, with no Event / List mode to switch first.
**Builds on:** `CaptureScreen`, `BrowserModel`, `ListImportReviewView`, and `WebExtractorKit`'s `WebBrowserView`.

## Why

Jon's iPad report, 2026-12-06:

- The list action sits in a top-right menu beside the sources-due toggle, away from the bottom bar where every other
  page action lives.
- **Read as list (test)** is still in that menu. M5 S2 specified it as DEBUG-only (archived `M5-lists.md` § S2), but
  nothing guards it. Jon tapped it, got one uncertain and one not-found entry, and could only share JSON. The working
  path, **Import as list**, sits beside it under a near-identical name. Since S3, the import review covers everything
  the report showed, and fixes uncertain and not-found rows by search.
- On The Infatuation's Greenpoint guide, the page drew in about two thirds of the web view, and the rest was blank.
  The drawn width matches the web view's width minus the left sidebar's. So the likely cause is that the page laid out
  while the sidebar was showing and didn't lay out again when the sidebar closed.

## The work

### A — The List button

1. **One value says what the button does.** Add `CaptureListAction` in `BrightLightsPlaces` (pure, tested):
   `.importList` or `.update(PlaceList)`, worked out from the page URL and the lists, using
   `PlaceListPageIdentity.canonical` as `CaptureScreen.currentList` does today. Remove `currentList` from the view.
2. **The button goes in the bottom bar, right after Capture.** Capture and List both read the page you're on, while
   Review, Done and Next step through a round. The button works whether or not a round is running.
   - `.importList` → a button **Import list** (`list.number`). It runs today's `.importList` read and opens
     `ListImportReviewView`.
   - `.update(list)` → a `Menu` labeled **Update list**. It holds **Update list**, which is the same read (the review
     already handles re-imports by page URL), and **Add list photos** (`.listPhotos(list.id)`), which reads "Adding
     list photos…" while it runs.
   - While a list read is running, the button reads **Reading…** and is disabled, as Capture does. It's also disabled
     when there's no page.
   - In the compact layout, the button is icon-only, like the other steps. All three `ViewThatFits` layouts have to
     fit. Check the compact one on the narrowest iPhone the app runs on.
3. **The top-right menu goes.** The `primaryAction` group keeps only **Sources due**. Leave its comment about item
   order in place.

### B — Remove the test report

4. Delete **Read as list (test)**, `ListReadPurpose.report`, `listReadReport`, the report sheet and
   `ListReadReportView`. Remove `ListReadReport` and its share-as-JSON code too, unless something other than the
   report uses them. `readCurrentPageAsList` no longer defaults to a purpose, so every call site names one. Update
   `BrowserListReadTests` so the import and photo purposes keep their coverage.

### C — The page fills the browser

5. **Reproduce first.** iPad simulator, regular width:
   - Open the sidebar and load a wide page (`theinfatuation.com/new-york/guides/best-greenpoint-restaurants`).
   - Close the sidebar, then try the same with the Sources due inspector and with a Stage Manager resize.
   - Note which width changes leave the page at its old width, and whether Reload fixes it.
6. **Fix the cause, where it lives.** If the stale width comes from `WebView` inside `WebBrowserView`, the fix goes in
   `WebExtractorKit`, because Galavant and Yes Chef share that view. Follow jon-platform `agent-collaboration.md`
   § Dispatches whose code lands in jon-platform: the package PR comes first, and this app's PR follows. If the cause
   is in `CaptureScreen`'s layout, fix it there. Either way, write the cause in the PR. Don't fix it by reloading the
   page, which would lose Jon's scroll position and anything he has typed.

### D — Commented-out robots.txt lines are comments

7. **The bug.** `RobotsRules` strips a comment with `split(separator: "#", maxSplits: 1).first`. Swift's `split`
   drops empty pieces, so the line `# Disallow: /` comes back as ` Disallow: /` and becomes a live rule. Cloudinary's
   robots.txt is all comments, including a commented-out `User-Agent: *` / `Disallow: /`. That is why Jon's
   Infatuation import (Cloudinary-hosted photos, 2026-12-06) reported 17 disallowed. Keep only the text before the
   first `#`, so a line that starts with `#` is empty.
8. **It's shared.** `ListPhotoFetcher`, `PlacePictureFinder` and the Mac's `SourceChecker` all use `RobotsRules`, so
   the source checks have been over-blocking the same way. Tests in `BrightLightsExtraction`:
   - a commented-out group allows everything;
   - a trailing comment (`Disallow: /a # note`) keeps `/a`;
   - Cloudinary's real file, inlined, allows an image path.
   In the PR, list any sources that were stuck on a false disallow, if the Mac's check history shows them.

## Done when

- `CaptureListAction` is tested for: a new page, a page whose URL canonicalizes to a saved list (a trailing slash, a
  query, a fragment), and no page.
- On iPad and iPhone, the bottom bar shows **Import list** on a new page, and **Update list** with **Add list photos**
  on a page we already have as a list. The top-right list menu is gone.
- No build has **Read as list (test)** or `ListReadReportView`.
- A robots.txt whose disallow lines are commented out allows every path, and the three callers pick that up.
- After each width change in step 5, the page lays out to the web view's full width without a reload.
- Device pass owed (Jon): the List button on iPad and iPhone, and step 5's sidebar case on the iPad.
