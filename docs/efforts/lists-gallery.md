# Effort — The Lists page, redesigned

Status: Ready
Summary: Each card on the Lists page opens with its four photos joined into one picture that fills the top of the card, each almost four times as wide as now. Under it are the title in black on two lines, the score ring on the right, and the publisher and count. Every card in a row is the same height, and lens cards match. Then a second PR: each list shows its publisher's icon (Eater's E, Michelin's flower), taken from the page's own site icon. Lists already here get theirs when their page is next opened in Capture, and one page covers every list from that site. The icon is a synced field, and Jon deploys it.

**Implements:** [ADR-0011 Amendment 8](../decisions/0011-place-lists.md). Two dispatches, one PR each, S1 first. S1 changes no schema. Every fixture is invented,
and no real icon or photo is committed.

- [x] **S1** — One card, with its photos joined
- [ ] **S2** — The publisher's icon

**Order:** after [booked-and-list-names](archive/booked-and-list-names.md) S1, which also edits `ListsView.swift`. S2 and that effort's S2 each add a synced field. When
both have merged before the next TestFlight build, one Production deploy covers them.

## What Jon saw (iPad, 2026-12-30)

"Feels like this page could be better designed. Include a header logo from the scraped list and make the four sample photos bigger and 'connected'
rather than all the space between?" What the code does:

- **The photos float.** `GalleryMosaic` stretches its cells to half the card, but `PlaceImageThumbnail` fixes its picture at 44 pt inside
  them. The mosaic was meant to be joined: its spacing is 3.
- **The text is blue and centered.** The list cards' `NavigationLink` has no `.buttonStyle(.plain)`, so it takes a button's tint and its
  centered lines. Lens cards have the plain style.
- **Cards in a row have different heights,** since titles run from one line to three.
- **"Lists" is on the page twice,** in the bar and as the first section's header.
- **Two cards read "Greenpoint Best Restaurants".** Only small gray text tells The Infatuation's from Eater's.

## S1 — One card, with its photos joined

1. **One `GalleryCard` view** draws list cards, On several lists and lens cards. It replaces `galleryCard(…)` and `PlaceLensGalleryCard`'s own
   layout. Links, context menus and `several-lists-card` stay as they are. Its button style is plain.
2. **The mosaic fills the top of the card,** edge to edge, clipped by the card's own corners, with 2 pt between photos and no corner radius of
   their own. It's 3:2, the usual shape of the photos, so four of them keep that shape too. By how many covers there are:
   - four: two by two;
   - three: one down the left half, two stacked on the right;
   - two: side by side;
   - one: the whole area;
   - none: the kind's symbol, or the card's, centered on `.quaternary`, in the same 3:2 area.

   Each photo fills its cell and is cropped to it. `PlaceImageThumbnail` keeps its fixed size for rows. The mosaic draws its images itself, through
   `BrightLightsImage`. A photo's overflow is clipped for taps as well as for drawing.
3. **Under the photos:** the title in the primary color, `.headline`, leading, on two lines with the space for both reserved, so the cards in a row match. At
   accessibility text sizes the title isn't limited. `PlaceScoreRing` is at the trailing edge, level with the title's top. Below the title is one line in secondary:
   "Eater NY · 0 of 24", or "4 of 70" with no publisher. A lens has its base filter there: "Chinese, Takeout · 2 of 9", on one line.
4. **The "Lists" section header goes.** The bar already says it. "Lenses" keeps its header.
5. **The card is one accessibility element:** title, publisher, "0 of 24 been". A title cut to two lines is read in full.

The grid's columns don't change. iPhone's single column gets the same card.

**Tests.** The layout by cover count is a pure function in `BrightLightsPlaces`, beside `PlaceMosaic`, returning each cell's frame for a size: 0 to 4 covers
fill the size exactly, with 2 pt gutters and no overlap. UI, `PlacesAndListsUITests`: two seeded list cards in one row, one with a title of one line and one of
three, have the same height (run it on today's code first and see it fail). `testSeveralListsIsFirstAndNamesEachMembership` finds a list's title as a static text.
If the combined element hides it, point the test at the card.

**Done when:** those pass, `scripts/verify` is green, and closeout has run.

**Device pass:** (feel) TestFlight, iPad, then iPhone. Lists → each card's photos join into one picture, and the cards line up. Scroll to Lenses → the same card.
On the iPhone, and on The Best Chinese Restaurants, which has one photo → tell the architect if a photo looks soft. The gallery uses the 320 px
thumbnails, which match a quarter of an iPad card and are stretched on those two.

## S2 — The publisher's icon

1. **`PlaceList.publisherIcon`,** a nullable blob in the next migration. `uniqueLists` and `mergeListMetadata` keep the survivor's, else the first loser's that has one.
   The chat's tools don't return it.
2. **`PageIcon.candidates(in:pageURL:)`** in `BrightLightsExtraction`, pure and deterministic, no model. It reads the page's `<link>` tags and returns URLs, best first:
   - `apple-touch-icon` and `apple-touch-icon-precomposed`, largest `sizes` first. One with no `sizes` counts as 180, Apple's size for it;
   - then `rel` containing `icon`, largest `sizes` first;
   - never SVG (`type`, or the path's extension), which ImageIO can't read, and never `mask-icon`. Relative URLs resolve against the page, and only http and https count.
3. **`ListIconFetcher`** in `BrightLightsPlaces` tries at most the first two candidates, one second apart, through `pictureFetchClient`, capped at 1 MB. It stops at a 403 or 429. As with a
   page's own pictures (ADR-0012 Amendment 1), these are what a browser loads with the page, so `robots.txt` isn't read. The bytes go through
   `ImageProcessing.process` with `displayMaxPixel: 180`, the size sites publish, and the display copy is stored. An image under 40 px on its shorter side is
   skipped: it's drawn at 20 pt, which is 40 px on the iPad.
4. **One icon serves a site.** The write fills every list in the household that has no icon and whose page is on the same host, ignoring "www.". It never replaces one.
5. **When it runs:**
   - **Importing a list.** The review's **Import** copies the icon from another list on that host. With none there, it fetches one after the import has been written. `ListImportPayload`
     carries the candidates, since the page may be gone by then. A list a chat staged has no page, so it only copies.
   - **Opening a list's page in Capture.** In the `isLoading` handler, after the page settles, when the page is one of a list's pages (`PlaceListPages.list`) and that list has no icon.
     That's how today's lists get theirs. It runs beside passive capture and never holds it up.

   A failure is silent: the card has no icon, and the next opening tries again. Nothing fetches an icon for a page Jon hasn't opened.
6. **Where it shows,** at 20 pt with a 5 pt corner radius, on white so a transparent icon shows in dark mode, before the publisher's name:
   - on the card's publisher line;
   - on the list's own screen, in the row that opens its page.

   It's hidden from accessibility, since the name follows it. A list with no icon starts its line with the name.

**Tests.** Package:

- candidates: touch icon before a 512 px `rel="icon"`; sizes ordered; SVG and `mask-icon` skipped; `rel="icon shortcut"` found; a relative URL resolved; a page with none gives none;
- fetch: the second candidate is used when the first won't decode; 403 stops; a 32 px image is skipped; a third is never requested;
- write: two lists on one host both get it, "www." or not; another host and a list that has one don't change; another household's doesn't;
- import: a new list on a known host makes no request;
- the migration; two copies of a list joining keep the icon.

App, beside `BrowserListReadTests`: a loaded page that belongs to a list with no icon asks once; one that belongs to no list, or whose list has one, never asks.

**Done when:** those pass, `scripts/verify` is green, and closeout has run. **Schema deploy:** `placeLists.publisherIcon` goes in
`cloudkit-expected-fields.txt`. The architect imports it to Development at review, and Jon deploys to Production before the next TestFlight build.

**Device pass:** (risk) After the schema deploy, TestFlight on the iPad and Wendy's phone. Lists → touch and hold a Greenpoint list → **Open page** → wait for it to load → back to Lists → every list from
that site has the icon. Do the same for one list each from Eater, The Infatuation, Michelin, the Times and Reddit → Wendy's phone shows them too. Tell the architect which site gave none.

## Out of scope

- The publisher's wide logo from the page's header (ADR-0011 Amendment 8, Rejected).
- Choosing which places' photos a card shows. On several lists shows Penny's logo because that's Penny's cover: choose another picture on the place.
- Choosing or removing an icon by hand.
