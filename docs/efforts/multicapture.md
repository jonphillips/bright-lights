# Effort — MultiCapture

**Status:** Ready · **Summary:** Capture pages stop being hidden. With a source open, the Capture bar's `…` menu
becomes a gear that opens the source's settings. The Capture step reads **MultiCapture** when the source has pages.
Settings holds the whole page list: add the page you're on, add a URL, rename, reorder, delete, and a line saying
what MultiCapture does. No schema change.

**Implements:** [ADR-0005](../decisions/0005-rounds-and-browser-capture.md) (rounds and browser capture). Branch
`effort/multicapture`. Builds on [capture-pages](archive/capture-pages.md) and PR #149, which makes Capture read
the current source's live row. If #149 hasn't merged when this is dispatched, fold its change in.

## What Jon said (2026-12-11)

"Since the more menu is only a settings option, how about we just have a settings icon there instead. And then
'Capture' or 'MultiCapture' depending on what's defined for a site. Then the pages that will be captured would be
listed in settings, where I could choose to delete one … or add a URL. I think this thing is going to be a nice
little superpower, so I'd rather it was not mysterious."

What the architect found: with a source open, the `…` menu holds its settings, a Done that repeats the bar's Done
step, "Capture this page" (only when the source has pages), and actions for *other* sources matching the page.
Adding a page lived only in that menu, which never offered it for the open source (fixed in #149).

## The work

### A — The Capture bar

**Decisions pinned:**
- **With a current rounds source, the `…` menu becomes a gear** (`gearshape`, accessibility label "*Source*
  settings") that opens the source-settings sheet, as the menu's first item does today. Its other items go: Done
  (the bar's Done step already does it), "Capture this page" (moves, below), and other sources' actions (they live
  in Settings → Sources). With no current source, the existing `…` menu is unchanged.
- **The Capture step** reads **Capture** (`plus.circle`) when the current source has no capture pages and
  **MultiCapture** (`square.stack.3d.down.right`) when it has any, with accessibility label "MultiCapture, N pages".
  MultiCapture runs the walk exactly as today.
- **One page only on a MultiCapture source:** a context menu on the MultiCapture step holds **Capture this page
  only**, running today's single-page capture with the source assigned.
- **Status line** (`captureStatus`, no report yet, page on a source that doesn't capture passively): "*Source* ·
  tap Capture to read this page", or "*Source* · tap MultiCapture to read its N pages" when it's the current source
  and has pages.

### B — Capture pages in the source's settings

**Decisions pinned:**
- `SourceDetailView`'s **Capture pages** section keeps its rows (title, then the URL's path in `.secondary`), tap to
  rename, swipe to delete, and `EditButton` reorder (iOS).
- **Its footer says what it is:** "MultiCapture opens these pages in order, scrolls each until no more shows load,
  and reads them. Review then covers them all. For a list split over numbered pages, add each page."
- **Empty state:** "No pages yet. Add one, and Capture becomes MultiCapture."
- **Two add rows close the section:**
  - **Add the page you're on** ("*title*" beneath in `.secondary`), shown only when the sheet was opened from
    Capture, the browser's page is on one of the source's registered hosts (`SourcePageMatcher`), and it isn't
    already in the list. `SourceDetailView` takes an optional current page (a `CapturePage`, default `nil`), which
    `CaptureScreen` builds with `CapturePage.title(from:url:)` and the fragment removed. Settings → Sources passes
    none.
  - **Add a URL…** opens an alert with a URL field. A pure library function,
    `CapturePage.page(fromTypedURL:for:) -> CapturePage?`, trims the text, requires an `http` or `https` URL whose
    host is one of the source's registered hosts or a subdomain of one, drops the fragment, and titles it from its
    path. If it returns `nil`, the alert's message reads "Use a page on *registered hosts, comma-separated*." and
    nothing is saved.
  - Both go through `CapturePage.adding`, so a duplicate (ignoring the fragment) is a no-op.
- **The "Add this page to *source*'s capture pages" menu item goes**, from both menus. Settings is the one place
  pages are added.

## Tests

- Unit: `CapturePage.page(fromTypedURL:for:)`: accepts a registered host and its subdomain, and with surrounding
  whitespace; rejects another host, a non-http scheme, and text that isn't a URL; drops the fragment; titles from
  the path.
- UI test: seeded source with two invented capture pages, opened in Capture → the Capture step reads
  MultiCapture → the gear opens its settings → the footer text shows → Add a URL… with an invented URL on the
  source's registered host → it's listed last → Add a URL… with another host → the error message shows and the list
  is unchanged.
- UI test: a seeded source with no capture pages, opened in Capture → the step reads Capture.
- The existing rename and delete UI test still passes. Every fixture is invented: the repo is public.

## Device pass

The completing PR adds this gate to `device-passes.md`:

`- **multicapture:** TestFlight on the iPad. Capture → Oh My Rockness → the bar shows a gear, not …, and the step
reads Capture → browse to /shows/recommended → gear → Add the page you're on → Done → the step reads MultiCapture
→ gear → Add a URL… → type the /shows/popular URL → it's listed; type a URL on another site → refused → Done →
MultiCapture → both pages walk and tick → Review. Long-press MultiCapture → Capture this page only works. Tell the
architect what still looks off.`

## Done when

- A and B are in, and the tests above pass.
- The build is green through `quiet-run`, and SwiftLint is clean.
- closeout (ADR-0005 D16).
