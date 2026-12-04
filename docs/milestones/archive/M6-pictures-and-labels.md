# M6 — Pictures and labels

*Architect, 2026-11-30. Arc: from places that are a name, a kind and a pin to places with pictures and labels, so
they're worth browsing and a lens or a chat has something to work with. Decisions:
[ADR-0012](../../decisions/0012-place-pictures.md) and [ADR-0013](../../decisions/0013-facets-and-labels.md). It starts
after M5. The repo is public, so every fixture uses invented places and generated images.*

The order after it, which Jon confirmed on 2026-11-30: **M7** chat staging ([ADR-0014](../../decisions/0014-chat-stages-places.md)),
**M8** lenses ([ADR-0015](../../decisions/0015-place-lenses.md)), **M9** opening hours and booking windows
(`open-questions.md`). Each gets its milestone file when the one before it closes.

## Slice ledger

- [x] **S1** — A shared imaging kit
- [x] **S2a** — Pictures on places
- [x] **S2c** — The website's pictures, Galavant's way
- [x] **S2d** — The list's words, on a place card
- [x] **S2b** — List photos
- [x] **S3** — Facets and labels
- [x] **S4** — Suggested labels

Each slice is one dispatch, in this order. S2 became S2a and S2b on 2026-12-02. S2c was added on 2026-12-03 and
runs before S2b. S2d was added later on 2026-12-03, at Jon's ask, and runs before S2b because its TestFlight
build carries S2b's measurement. S1, S2a, S2c, S2d, S2b, S3 and S4 are expanded below.
The architect expands each later slice here before dispatching it. The goals and pinned decisions already written for S2b to S4 are part of this plan.

**Merges:** S2a and S3 add synced tables, so Jon merges them. The architect merges the rest on approve, the
jon-platform PRs of S1 and S2c included, once it has rerun that PR's verification.

## The schema, all of it, pinned now

M5 · S4 took v11 (`placeLists.shortName`), so M6's migrations are v12 and v13 (renumbered 2026-12-02).

**`placeImages`** (S2a, migration "Add place images v12"). It's a child of `places`.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | TEXT PK | random UUID |
| `placeID` | TEXT NOT NULL | references `places`, `ON DELETE CASCADE` |
| `display` | BLOB NOT NULL | `ImagingKit`'s display tier, about 300 KB |
| `thumbnail` | BLOB NOT NULL | the 320 px tier |
| `width`, `height` | INTEGER NOT NULL | of the display tier |
| `sourceKind` | TEXT NOT NULL | `list`, `website`, `chat` or `photos` |
| `sourceURL` | TEXT | the image's URL, or the page it came from. Nil for Photos. |
| `position` | INTEGER NOT NULL | 0 is the cover |
| `createdAt` | TEXT NOT NULL | |

It has an index on `placeID`. At most four rows per place, enforced by the operations, not the schema.

**`placeFacets`** (S3, migration "Add labels v13"). It's a child of `households`.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | TEXT PK | random UUID, except the seeded two, derived from the household ID and the seed key (`neighborhood`, `cuisine`) |
| `householdID` | TEXT NOT NULL | references `households`, `ON DELETE CASCADE` |
| `name` | TEXT NOT NULL | |
| `seedKey` | TEXT | `neighborhood` or `cuisine` for the seeded facets, which can't be deleted. Nil otherwise. |
| `position` | INTEGER NOT NULL | |
| `createdAt`, `updatedAt` | TEXT NOT NULL | |

**`placeLabels`** (S3, the same migration). It's a child of `households`.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | TEXT PK | derived at creation from the household ID, the facet ID (or none) and the normalized name, so two devices adding "Sichuan" offline make one row |
| `householdID` | TEXT NOT NULL | references `households`, `ON DELETE CASCADE` |
| `facetID` | TEXT | a loose UUID with no foreign key, under the single-FK rule. Nil means loose. |
| `name` | TEXT NOT NULL | |
| `createdAt`, `updatedAt` | TEXT NOT NULL | |

Indexes are on `householdID` and `facetID`.

**`placeLabelAssignments`** (S3, the same migration). It's a child of `places`.

| Column | Type | Notes |
| --- | --- | --- |
| `id` | TEXT PK | derived from the place ID and label ID |
| `placeID` | TEXT NOT NULL | references `places`, `ON DELETE CASCADE` |
| `labelID` | TEXT NOT NULL | a loose UUID with no foreign key |
| `authorID` | TEXT | attribution only, as on reactions |
| `createdAt` | TEXT NOT NULL | |

Indexes are on `placeID` and `labelID`.

**What's settled with the schema:**

- **Normalizing a name** for IDs and matching lowercases it, strips accents and punctuation, and collapses spaces.
  It's one function in `BrightLightsSchema`, used everywhere a label is matched.
- **Deleting a label** deletes its assignments in the same transaction. **Merging** label A into B rewrites A's
  assignments to B (skipping places that already have B), then deletes A. **Deleting a facet** makes its labels
  loose. A seeded facet can't be deleted.
- **A renamed label keeps its ID.** The derived ID only prevents duplicates at creation.
- **Household convergence:** the private rule repoints a losing household's facets and labels to the survivor.
  Labels or facets that then collide by derived ID are merged as above, which is why IDs are derived. The shared
  rule deletes them with the loser by cascade. Pictures and assignments ride their places.
- **Not stored:** suggestions. They're computed when a place's detail or the labeling pass shows them.

## S1 — A shared imaging kit

**Goal:** Galavant's image processing becomes a domain-free jon-platform package, `ImagingKit`, so Bright Lights
processes pictures with the same code (ADR-0012 D2). There's no Bright Lights UI in this slice. Branches
`m6/s1-imaging-kit` in jon-platform and in Bright Lights.

This dispatch's code lands in jon-platform, so it follows jon-platform `agent-collaboration.md` § Dispatches whose
code lands in jon-platform. The package PR comes first. Once it merges, a companion Bright Lights PR adds the
dependency and keeps the records.

### Decisions pinned in this plan

- **What moves:** `galavant/GalavantLibrary/Sources/GalavantImaging/ImageProcessing.swift`, as it is: `ProcessedImage`,
  `ImageProcessing` with `Format`, its three limits and `process(_:format:…)`. Its comments come along, with
  Galavant's ADR references kept as the origin ("Galavant ADR-0009").
- **What stays in Galavant:** everything else, including `GalavantCapture`'s page-image extraction. Galavant keeps its
  copy until it adopts the kit in a Galavant dispatch. S1 records that as owed in `EXTRACTION-NOTES.md` and
  `SEAM-LEDGER.md`, as `MapPlacesKit` did. S1 doesn't change Galavant.
- **The package** is `packages/ImagingKit`, with one library and target, `ImagingKit`, on iOS 26 and macOS 26, with
  no dependencies.

### The work

1. **jon-platform PR** (`M6 · S1 — Shared imaging kit`, linking this section):
   - Create the package with the moved code.
   - Move `GalavantImagingTests`' tests, with any fixture images generated in the test rather than committed.
   - Add the `EXTRACTION-NOTES.md` row, update the image seam row in `SEAM-LEDGER.md` to lifted with Galavant
     adoption owed, and list the package in `README.md`'s package tree and its paragraph on shared packages.
2. **Bright Lights companion PR**, after the package PR merges:
   - Add `ImagingKit` by path to `BrightLightsLibrary`, as a dependency of `BrightLightsPlaces`.
   - Closeout.

### Tests

- Package (moved): a large image comes out within the display limit and target size, a small one isn't upscaled,
  orientation is applied, both formats encode, and bytes that aren't an image return nil.

### Done when

- jon-platform: the PR lists what ran, as that section requires: `scripts/quiet-run swift test --package-path
  packages/ImagingKit`, and the iOS Simulator compile from `packages/ImagingKit`.
- Bright Lights: `scripts/check-drift.sh` passes, and CI is green. Closeout (ADR-0005 D16). There's no device gate.

**Not in S1:** any picture UI or schema, Galavant's adoption, and page-image extraction.

## S2 — Pictures

**Goal:** places have pictures from a list, their website, or Photos, shown wherever places are.

**Split on 2026-12-02 into two dispatches.** S2a builds the table and every door but the list's. S2b adds list
photos. The split keeps the schema dispatch reviewable, and S2b has a question to answer first (below).

### Decisions pinned for both

These were pinned on 2026-11-30. S2a's expansion on 2026-12-02 amended two of them, marked *amended*.

- **Schema:** `placeImages`, exactly as pinned above. S2a adds it.
- **`PlaceImageOperations`** in `BrightLightsSchema` is the only writer: add (processing through `ImagingKit`
  first, refusing a fifth picture), make cover, reorder, remove.
- **The preview-image reader** is a pure function in `BrightLightsExtraction`: page HTML → the first of
  `og:image`, `og:image:secure_url`, `twitter:image`, JSON-LD `image`, resolved against the page URL. It needs no
  HTML library: it reads `<meta>` tags and JSON-LD blocks the way the listing engine already reads JSON-LD.
- **The website fetch** happens when a place with a website and no pictures is added, and on **Find a picture**.
  It's one request for the place's website page, then one for the image, and follows ADR-0003 D4's manners
  through the existing robots rules. A failure is silent on add and reported on **Find a picture**. *Amended:*
  the page is the place's `websiteURL` as stored, not its site's root. Apple Maps gives a place's own page, which
  for a chain's branch is the page with that branch's picture.
- **List photos** (S2b). ADR-0011's import adds an entry's photo to its place when the entry is new to the list
  and the place has no pictures. **Add list photos** in a list's menu re-reads the list's page from the browser
  and does the same for every entry whose place has none. M5 S2's `ExtractedListEntry.imageURL` carries the
  photo.
- **Where pictures show:** the place detail's header (swipeable when there are several, with the source under it),
  and check-sheet and list rows (thumbnail). **Add from Photos**, **Find a picture**, **Make cover** and
  **Remove** are in the detail. *Amended:* the map has no callout to show one in. Tapping a pin opens the
  detail, which has the picture. A callout is a candidate in `open-questions.md`, not part of M6.
- **A removed picture stays removed** (ADR-0012 D6) with no column to remember it: the automatic fetch runs only
  when a place is added (and a list photo only for an entry new to its list), never on a later launch or sync. A
  place whose pictures were all removed gets a new one only through **Find a picture**.

## S2a — Pictures on places

**Goal:** a place gets a picture from its website when it's added, and Jon or Wendy can find one, add from Photos,
choose the cover, reorder and remove. Pictures show in the detail and as thumbnails in Places and list rows.
Branch `m6/s2a-pictures`. **Adds a synced table, so Jon merges it,** after the architect's CloudKit steps
(jon-platform `persistence-and-sync.md` § Adding a synced table or column).

### Decisions pinned in this plan

**The table and its writer**

1. **Schema:** `placeImages` as pinned above, in migration "Add place images v12", with
   `index_placeImages_on_placeID`. `PlaceImage` is a `@Table` struct whose `sourceKind` is a `PlaceImageSource`
   enum (`list`, `website`, `chat`, `photos`). It joins the `SyncEngine`'s tables. Its fields join
   `cloudkit-expected-fields.txt`, including `display_hash` and `thumbnail_hash`: every BLOB syncs as a
   `CKAsset` (jon-platform `persistence-and-sync.md` § Schema hygiene). Galavant's `imageAssets` rows in its
   own expected-fields file show the shape.
2. **Order:** a place's pictures read in (`position`, `createdAt`, `id`) order, and the first is the cover. Every
   write that changes a place's pictures renumbers them 0, 1, 2… in that order, in its transaction. So two
   devices reordering offline at worst tie, the order stays stable, and the next change tidies it. One pure
   function in `BrightLightsSchema` holds the order, and every read uses it.
3. **`PlaceImageOperations`** takes an already-processed `ProcessedImage`, never raw bytes, so the schema needn't
   import a network or a picker:
   - `add(_:to:source:sourceURL:now:id:in:)` appends after the last picture. It throws `PlaceImageError.full`
     when the place has four and `.placeMissing` when the place is gone. On a place with no pictures, the new
     one is the cover.
   - `addIfNone(…)` is the automatic door. It writes only when the place exists and has no pictures, reading
     both inside the transaction, and otherwise does nothing. A picture added or synced while the fetch ran wins.
   - `makeCover(_:in:)`, `move(placeID:fromOffsets:toOffset:in:)` (the shape `onMove` gives) and `remove(_:in:)`.
4. **Deleting a place** deletes its pictures by the foreign key's cascade, as `placeVisits` already does.
   Household convergence needs nothing new: pictures ride their places, as the schema pins.
5. **`sourceURL`** holds the image's own URL for `website` (and later `list` and `chat`), and nil for `photos`.
   **Find a picture** uses it to skip a picture the place already has.

**Finding a picture on the website**

6. **`RobotsRules` moves** from `BrightLightsChecking` to `BrightLightsExtraction`, unchanged and still public.
   `BrightLightsChecking` already depends on `BrightLightsExtraction`, so the checker only changes imports.
   `BrightLightsPlaces` needs it and must not depend on the checker.
7. **`PreviewImageReader.imageURL(in:pageURL:) -> URL?`** in `BrightLightsExtraction`, pure, in the order pinned
   above. `<meta>` tags match by `property` or `name`, in either attribute order, with either quote, case-
   insensitively. It also reads `twitter:image:src`, an older spelling, after `twitter:image`. JSON-LD's `image`
   may be a string, an array, an `ImageObject` with `url`, or nested in `@graph`, and the first usable one wins.
   Entities like `&amp;` are decoded. Relative and protocol-relative URLs resolve against the page's final URL.
   Only `http` and `https` results count. The JSON-LD block scan is the one `ListExtraction` already has twice:
   lift it into one internal helper that the reader and both of those call.
8. **`PlacePictureFinder`** in `BrightLightsPlaces` runs the fetch through a `PictureFetchClient` dependency.
   Its live value is set up like `SourceCheckClient`'s non-rendered fetch: an ephemeral session, no cookies, and
   the same `BrightLights/<version> (personal, non-commercial)` user agent, with a 15-second timeout. The test
   value throws. For one place it makes at most three requests, in order:
   1. the website host's `robots.txt` (a 404 or other error allows; a 403 or 429 stops with `.blocked`). Rules are
      cached per host for the app's run.
   2. the place's `websiteURL`, tried as `https` when stored as `http`. It must be allowed by the rules and come
      back as HTML, or it stops with `.disallowed` or `.noPicture`.
   3. the image the reader names, once. It's the page's own named preview, so its host's `robots.txt` isn't read.
      Its bytes are capped at 10 MB (`.tooLarge`).

   Then it processes with `ImagingKit` (default HEIC), off the main actor, and returns the `ProcessedImage` and
   the image URL, or a `PlacePictureFinder.Failure`: `.noWebsite`, `.disallowed`, `.blocked`, `.unreachable`,
   `.noPicture`, `.tooLarge` or `.notAPicture`. Each failure has a short message for **Find a picture**.
9. **On add:** when Add place, a map place or a dropped pin creates a new place and the place has a website,
   `PlacesView` starts the find and writes through `addIfNone`. Both add paths finish in `PlacesView`, which outlives the Add sheet, so the task isn't cancelled
   when the sheet closes. A place is new when `PlaceOperations.add` returns it with the ID it was given; a match
   to an existing place returns that place's own ID, so `AddPlaceView`'s callback passes the ID it asked for. A
   failure is silent. A list import never fetches websites (S2b owns the list's door).

**The detail**

10. **The header:** at the top of the place's detail, the display image, in a paging view when there are several,
    with its source under it in small type: "From Photos", "From \<the website's host, without www\>", "From a
    list", "From a chat". The host is the place's `websiteURL` host, not the image's (often a CDN). A place
    with no picture shows no header: its kind's symbol shows in rows, as today.
11. **A Pictures section** in the detail lists the thumbnails in order, with the source on each row and
    "Cover" on the first. Rows reorder by dragging, as a list's `onMove`. A row's swipe action is **Remove**, with
    no confirmation: a removed picture is gone, and Find a picture or Photos can add another. Its context menu
    has **Make cover** and **Remove**. Below them:
    - **Find a picture**, shown when the place has a website and fewer than four pictures. While it runs it shows
      progress and is disabled. A found image whose URL matches an existing picture's `sourceURL` says "That's
      already one of this place's pictures." Any failure shows its message.
    - **Add from Photos**, a `PhotosPicker` for images limited to the room left (four minus the count). Each picked
      item is loaded as `Data`, processed and added in order. An item that won't process is skipped, and a count
      of skipped items is shown.
12. **Reads stay light.** A place's display images are read only by its detail. Rows and the Places list read a
    cover projection: for each place, its first picture's ID and thumbnail, never the `display` column. Rows
    decode thumbnails as they're shown, with no cache in this slice.
13. **Rows:** the Places check-sheet row and a list's row show the cover thumbnail, 44 pt and rounded, where the
    kind's symbol is now. With no picture, the symbol stays.
14. **One small image helper** in the app makes a SwiftUI `Image` from `Data` on iOS and macOS (`UIImage` or
    `NSImage`). Galavant's views are iOS-only, so they're no model for this.

### The work

1. `BrightLightsSchema`: the migration, `PlaceImage` and `PlaceImageSource`, the order function,
   `PlaceImageOperations` and `PlaceImageError`, the sync table, the cover projection, and
   `cloudkit-expected-fields.txt` (items 1 to 5, 12). `ImagingKit` becomes a dependency of `BrightLightsSchema`
   for `ProcessedImage`.
2. `BrightLightsExtraction`: `RobotsRules` moved in, the shared JSON-LD helper, and `PreviewImageReader` (6, 7).
3. `BrightLightsPlaces`: `PictureFetchClient` and `PlacePictureFinder` (8).
4. The app: the find on add (9), the header, the Pictures section with Find a picture and Add from Photos (10,
   11), the row thumbnails (13), and the image helper (14).

### Tests

Package (all images generated in the test, as `ImagingKit`'s are; all HTML invented):
- Migration v12 creates the table and index, and the expected-fields test covers `placeImages` with both
  `_hash` fields.
- `add` appends, makes the first picture the cover, throws `.full` on a fifth and `.placeMissing` for a deleted
  place. `addIfNone` writes for a place with none, and does nothing for a place with one or a missing place.
- `makeCover`, `move` and `remove` each leave positions 0…n−1 in the intended order. Two rows with the same
  position read in `createdAt`, then `id` order, and the next write renumbers them.
- Deleting a place deletes its pictures. A private household's loser keeps its places' pictures after convergence.
- The cover projection returns each place's first thumbnail, and nothing for a place without pictures.
- `PreviewImageReader`: the order (an `og:image` beats a `twitter:image` earlier in the page); `property` and
  `name`, either attribute order and quote; `&amp;`; relative, protocol-relative and absolute URLs against a
  redirected page URL; JSON-LD as a string, an array, an `ImageObject` and inside `@graph`; `data:` and
  non-HTTP URLs ignored; none gives nil.
- `PlacePictureFinder` with a stubbed client: a disallowed page makes no page request; a 404 `robots.txt`
  allows; a 429 is `.blocked`; `http` is tried as `https`; a page without a preview is `.noPicture`; a
  non-HTML page is `.noPicture`; an 11 MB image is `.tooLarge`; bytes that aren't an image are `.notAPicture`;
  a good page gives a processed image and its URL in three requests; a second find on the same host doesn't
  re-read `robots.txt`.
- The existing `RobotsRules` tests in `SourceCheckingTests` still pass.

### Done when

- `scripts/check-drift.sh` passes, and CI is green.
- The architect has run the CloudKit steps for `placeImages` and Jon has OK'd the diff, before the merge.
- Closeout (ADR-0005 D16), with a device gate whose check is § S2a device pass, below.

### S2a device pass

Jon deploys `placeImages` to Production, runs `testflight`, and installs on the iPad and iPhone. On the iPad, add
a restaurant from Apple Maps that has a website: within a few seconds its detail shows a picture, "From" its
site. Remove it, close the detail and reopen it: it doesn't come back. **Find a picture** brings it back, and
a second **Find a picture** says it's already there. **Add from Photos** with two photos, make the second the
cover, and drag the order. The Places list and the place's list row show the cover's thumbnail. On the iPhone,
and on Wendy's phone, the same place shows the same pictures in the same order. Add a dropped pin: no picture,
no error, and no **Find a picture**.

**Not in S2a:** list photos (S2b), a map callout, chat's door (M7), and lens cards (M8).

## S2c — The website's pictures, Galavant's way

**Goal:** a place added with a website gets up to four of the site's real photographs, best first, never its logo,
and Jon or Wendy tap one to make it the cover. **Find a picture** fills the room left the same way. Branches
`m6/s2c-page-images` in jon-platform and in Bright Lights. ADR-0012 Amendment 1 is the decision.

This dispatch's code lands in jon-platform first, so it follows jon-platform `agent-collaboration.md` § Dispatches
whose code lands in jon-platform, as S1 did. The package PR comes first. Once it merges, the Bright Lights PR adopts
it and closes out. There's no schema change, so the architect merges both.

### Decisions pinned in this plan

**The package, `PageImagesKit`**

1. **`packages/PageImagesKit`**, one library and target, on iOS 26 and macOS 26. It depends on SwiftSoup (by URL,
   `from: "2.7.0"`, as Galavant pins it) and swift-dependencies (as the other packages take it). It's domain-free:
   HTML and bytes in, URLs and scores out. No fetching.
2. **What moves from `galavant/GalavantLibrary`**, with its comments, and Galavant's ADR references kept as the
   origin:
   - `GalavantCapture/BodyImageExtractor.swift` and `ImageFiltering.swift`, as they are.
   - The image-only parts of `JSONLDExtractor` (`image` as a string, an array, or an `ImageObject`'s `url` or
     `contentUrl`, through `@graph`), `MetaExtractor` (`og:image`, `og:image:url`, `og:image:secure_url`,
     `twitter:image`, `twitter:image:src`) and `MicrodataExtractor` (`itemprop="image"`), and `ParseBuilder`'s
     `addImage` with its URL resolution. These become one small internal accumulator in place of `ParseBuilder`.
   - `GalavantPlaces/ImageRanking.swift`, `ImageRecommender.swift`, and `PlaceEnricher`'s `imageDimensions(in:)`.
   Galavant's own files don't change. Its adoption is owed, and the PR records it in `EXTRACTION-NOTES.md` and
   `SEAM-LEDGER.md`, as `ImagingKit`'s did.
3. **The public surface:**
   - `PageImageCandidates.urls(inHTML:pageURL:) -> [URL]`: Galavant's passes in Galavant's order (JSON-LD, meta,
     microdata, then the body), each URL resolved against `pageURL`, kept only if `ImageFiltering` finds it
     relevant, and de-duplicated in order.
   - `ImageRanking.ordered(_:)` and `ImageRankingCandidate`, unchanged, with the 400 px floor.
   - `ImageRecommender` as a dependency, unchanged: Vision's aesthetics score with utility images demoted, and a
     flat 0.5 test value.
   - `ImageDimensions.read(_ data: Data) -> (width: Int, height: Int)?`, unchanged.

**Bright Lights**

4. **`PreviewImageReader` is retired,** with its tests. `JSONLDReader` stays, since the extraction engine uses it.
5. **`PlacePictureFinder.find(websiteURL:skipping:limit:)`** returns up to `limit` results, best first, each a
   `ProcessedImage` and its image URL. `skipping` is the place's existing `sourceURL`s.
   1. `robots.txt` and the page, exactly as S2a: the same rules, cache, `https` upgrade, and failures.
   2. `PageImageCandidates.urls` on the page's HTML against its `effectiveURL`, minus anything in `skipping`.
   3. Download candidates in order, one at a time, **at most eight**, each capped at 10 MB by the fetch client.
      A candidate that fails, isn't 2xx, is over the cap, has no readable dimensions, or is under 400 px is
      skipped, not fatal. Each one kept gets its `ImageRecommender` score.
   4. `ImageRanking.ordered`, then process the first `limit` with `ImagingKit` off the main actor, skipping any
      that won't process.

   At most ten requests per find. `Failure` becomes `.noWebsite`, `.disallowed`, `.blocked`, `.unreachable` and
   `.noPicture` (nothing usable). `.tooLarge` and `.notAPicture` go, since one bad candidate no longer ends a
   find.
6. **Writing several at once.** `PlaceImageOperations` gains a `FoundImage` (a `ProcessedImage` and its
   `sourceURL`) and two operations that take an ordered list and an ID generator:
   - `addFoundIfNone(_:to:source:now:makeID:in:)` is the add-time door. It writes the list in order, up to four,
     only when the place exists and has no pictures, all read inside the transaction. The first is the cover.
   - `addFound(_:to:source:now:makeID:in:)` is Find a picture's door. It appends in order until the place has four,
     skips any whose `sourceURL` the place already has (checked inside the transaction), and ignores the rest.
     A missing place throws `.placeMissing`.

   Single-picture `add` and `addIfNone` stay: Photos and S2b use them.
7. **On add,** `PlacesView` asks the finder for four and writes through `addFoundIfNone`. A failure stays silent.
8. **Find a picture** becomes **Find pictures**, and its progress label becomes "Finding pictures…". It asks for
   the room left, skipping the place's `sourceURL`s, and writes through `addFound`. When nothing new is found, it
   says "No new pictures on the website." Any failure shows its message.
9. **Choosing the cover:** tapping a row in the Pictures section makes it the cover, and the section's footer says
   "Tap a picture to make it the cover." The context menu's **Make cover** and **Remove** stay, as does the
   swipe to remove.

### The work

1. **jon-platform PR** (`M6 · S2c — Page images kit`, linking this section): the package, its tests, the
   `EXTRACTION-NOTES.md` row, the `SEAM-LEDGER.md` update (Galavant's adoption owed), and the package listed in
   `README.md`'s package tree and its paragraph on shared packages.
2. **Bright Lights PR**, after the package PR merges: the dependency in `BrightLightsLibrary` (for
   `BrightLightsPlaces`) and `project.yml`, items 4 to 9, and closeout.

### Tests

All HTML is invented and all images are generated in the test. Bright Lights is public, so nothing is copied from
Galavant's fixtures.
- **Package:** the order (JSON-LD, then meta, then microdata, then the body). The body passes: lazy `data-src`,
  the first `srcset` entry, an inline `background-image`, a `<style>` block, `data-bg`, and a `<noscript>` image.
  Hygiene drops a `…/logo.png` and an `…/icon-192.png`. Relative and protocol-relative URLs resolve, and
  duplicates collapse. `ImageRanking` drops an image under 400 px, puts a higher score first, and keeps candidate
  order on a tie. `ImageDimensions` reads a generated PNG.
- **Bright Lights finder**, with a stubbed fetch client and recommender:
  - A page whose `og:image` is a logo, plus three body photos, returns the photos best-score first.
  - Twelve candidates make at most eight image requests.
  - A URL in `skipping` gets no request.
  - `limit` is respected.
  - A 404, an over-cap image, and bytes that aren't an image are each skipped while the rest succeed.
  - All candidates failing gives `.noPicture`.
  - S2a's `robots.txt` and page tests still pass.
- **Operations:**
  - `addFoundIfNone` writes three in order, with the first as cover, and does nothing for a place with one or a
    missing place.
  - `addFound` stops at four, skips a duplicate `sourceURL`, and throws `.placeMissing`.

### Done when

- jon-platform: the PR lists what ran, as that section requires: `scripts/quiet-run swift test --package-path
  packages/PageImagesKit` and the iOS Simulator compile from `packages/PageImagesKit`.
- Bright Lights: `scripts/check-drift.sh` passes, and CI is green.
- Closeout (ADR-0005 D16), with a device gate whose check is § S2c device pass, below.

### S2c device pass

On a TestFlight build, on the iPad:
1. Remove the logo from the place that got one in S2a, then tap **Find pictures**. Up to four of the site's
   photographs arrive, with no logo, and a photo is the cover.
2. Add a new restaurant from Apple Maps that has a website. Within a few seconds its detail shows up to four
   pictures, "From" its site.
3. Tap another picture to make it the cover. The Places row and the list row show it.
4. Remove two, then **Find pictures**. It fills the room, and says "No new pictures on the website." when there's
   nothing new.

On the iPhone, the same place shows the same pictures in the same order.

**Not in S2c:** Galavant's adoption of the kit, list photos (S2b, which keeps its single-photo door), and page
images for any source other than a place's website.

## S2d — The list's words, on a place card

**Goal:** what a list says about a place, its commentary, shows wherever the place is opened. Tapping a pin or a
row opens a **place card** as a popover, as Galavant's trip map does, not the half sheet. And **Read as list
(test)** ships in TestFlight, so Jon can take S2b's measurement while travelling. Branch
`m6/s2d-list-words-place-card`. No schema change, so the architect merges it.

**What's there already.** Each list entry's commentary is read and stored: `ExtractedListEntry.blurb` is written to
`placeListEntries.blurb` on import, and a re-import updates it (ADR-0011 D5). Only the import review shows it. The
Times' 100 Best had a blurb on 97 of its 99 entries (M5 S2's report). So this slice is mostly display. The one
change to capture is that the blurb must be the list's own words, whole.

### Decisions pinned in this plan

1. **The blurb is the commentary as printed, verbatim and whole.** `ListExtraction`'s model instructions say so:
   every paragraph of the entry's commentary, in order and joined by a blank line, with no summary, no rewording,
   and the street address still kept out. The `ItemList` rung's `description` is already taken as it is. The
   model's reply limit and chunk size don't change. A cut-off reply is already reported, and the device pass checks
   for one.
2. **`PlaceCardContent`**, a pure projection in `BrightLightsPlaces`, takes a place, its current list entries (no
   `leftOn`) with their lists, and an optional list context. It gives:
   - the place's name, kind, standing and season. The standing is worded as `PlaceCheckSheet`'s group titles
     ("High priority", "To try", "Someday", "Our place", "Would return", "Tried", "Once was enough", "Not for
     us"), and the season as `PlaceCheckSheetRowView` words it ("Next on …", "Ended …", nothing when in season).
     Both move into one function in `BrightLightsPlaces` that the check sheet, its row and the card all use, so
     the words can't drift;
   - **from a list's screen**, that list's entry first: rank, the name as listed, the details line, and the blurb;
   - then each other current entry, in `PlaceList.order`: its badge text (`PlaceListMembership.badgeText`) and its
     blurb. An entry with an empty or whitespace blurb shows its badge only.
3. **`PlaceCard`**, the view, shows that content in a scroll view. At the top is the cover's display tier, fetched
   for this one place, with the kind symbol when there's no picture. Below the text, **Website** opens the place's
   website when it has one, and **Open place** opens the full `PlaceDetailView` the way that screen opens it
   today. The card is read-only: Been, verdicts and edits stay where they are.
4. **It's a popover on every device**, Galavant's way (`TripDetailContent`): `.popover`, with
   `.presentationCompactAdaptation(.popover)` so the iPhone gets a popover, not a sheet, and a frame of
   `idealWidth: 360, idealHeight: 520`. **Open place** dismisses the card before the detail opens.
5. **What opens it:**
   - **A pin**, on the list's map (`ListsView`) and the Places map (`PlacesView`). The card points at the pin. As
     in Galavant's `PoolMapView`, the selected place is drawn as an `Annotation` styled like its marker (the same
     rank monogram or symbol, and the same tint), and the rest stay `Marker`s. The popover is attached to that
     annotation. If it doesn't present reliably from inside the map, anchor it on the map instead, at the pin's
     point from `MapReader` (`attachmentAnchor: .rect(.rect(…))`), and say which in the PR. Apple Maps POIs keep
     their `mapItemDetailPopover`.
   - **A row**, in the list pane and on the Places check sheet. The card points at the row. The list row's
     `NavigationLink` becomes a button, and its Been circle stays a separate button. The Places row's tap opens
     the card in place of the detail sheet. On iPad, a row's card also draws that place's pin as selected.
6. **One destination per screen.** `ListsModel.Destination` gains `.card(Place.ID, PlaceCardAnchor)`, where
   `PlaceCardAnchor` is `.pin` or `.row`. `PlacesView`'s `placeForDetail` becomes a `Destination` enum with `.card`
   and `.detail` cases, so the card and the detail can never both be up.
7. **Read as list (test) ships in every build** (Jon, 2026-12-03, reversing M5 S2's "never in a release build").
   It stays in Capture's **List tools** menu. Its report gains **Photos**, the number of entries with an image URL,
   and **Photo hosts**, each host with its count. Share's JSON already carries each entry's `imageURL`.

### The work

1. The prompt change (item 1).
2. `PlaceCardContent` and its tests.
3. `PlaceCard`, its presentations from pins and rows on both screens, and the destination changes.
4. The report's photo lines, with the `#if DEBUG` removed.
5. Closeout.

### Tests

All list text is invented: the repo is public, so nothing is copied from the Times.
- `PlaceCardContent`, from a list's screen: that list's entry comes first with its rank, name as listed, details
  and blurb, and another list's entry follows with its badge and blurb.
- With no list context: entries in `PlaceList.order`. A former entry (`leftOn` set) is left out, and a blank blurb
  gives a badge with no text.
- The shared standing and season words, for every standing (each to-try priority, each verdict and none, and not
  for us) and every season state. The check sheet's existing grouping tests still pass.
- The report counts photos and groups photo hosts, for an invented extraction with some image URLs missing.

### Done when

- `scripts/check-drift.sh` passes, and CI is green.
- Closeout (ADR-0005 D16), with a device gate whose check is § S2d device pass, below.

### S2d device pass

On a TestFlight build:
1. **On the iPad**, in Capture, open the Times' 100 Best Restaurants page and choose **Import as list** again.
   Note whether any reply was cut off.
2. Open the list. Tap a pin: a card points at it, with the rank, the name as listed, the details and the
   commentary, in the Times' own words and whole. Tap **Open place**: the card closes and the place opens.
3. Tap a row: the card points at the row, and on the iPad the place's pin shows as selected.
4. On the Places map, tap a pin and then a row of a place on the list. Each card shows the list's badge and its
   commentary.
5. **On the iPhone**, repeat 2 and 4. The card is a popover, not a sheet.
6. **For S2b:** on the same page, choose **Read as list (test)**, then paste the report's Photos and Photo hosts
   lines into the PR, or Share the JSON to it. Keep the JSON out of the repo.

**Not in S2d:** editing a blurb, a card for venues or listings, list photos (S2b), and any change to the import
review.

## S2b — List photos

**Goal:** a list's places get the list's own photos, at import and for lists imported before pictures existed.
Branch `m6/s2b-list-photos`. No schema change, so the architect merges it.

**The measurement (S2d's device pass, step 6, 2026-12-03).** Read as list (test) on the Times' 100 Best found 102
entries, all 102 with an image URL, all on `static01.nyt.com`, and 101 distinct. The one repeat is Lei, read twice
(ranked #76, and again unranked). Each file is named for its restaurant, so these are the list's own photos, not a
page image repeated. `static01.nyt.com/robots.txt` allows `/images/` to every agent; it disallows only
`/images/*.jpg?*noindex=1*`. Two of the URLs carry a resizing query (`?width=600&quality=75…`).

**What's there already.** `ExtractedListEntry.imageURL` is read but dropped at import. `PlaceImageOperations.addIfNone`
writes one picture only when the place has none (S2a). `PictureFetchClient` fetches with Bright Lights' user agent
and a byte cap (S2a). `IncomingPlaces.existingEntries(for:among:)` pairs a fresh read's entries with a list's saved
entries without searching Maps (M5's re-import). An import already keeps one entry per place, so Lei's second
reading becomes no second entry, and the review flags it as a duplicate.

### Decisions pinned in this plan

1. **`PlaceListPhoto`**, in `BrightLightsSchema` beside `PlaceListImportEntry`: a place ID and an image URL string.
   Both doors produce a list of them, and one runner fetches them.
2. **The import door.** `PlaceListImportEntry` gains `imageURL: String?`, carried from the extracted entry and never
   stored. `PlaceListOperations.importList` returns a `PlaceListImportResult`: the list, and a `PlaceListPhoto` for
   each entry **new to the list** whose image URL isn't blank, in the import's order. New means the list had no
   entry for that place before this import, current or former, so a place that left and came back isn't new. A
   place that already has pictures still appears; the runner skips it. `ListImportModel.importButtonTapped`
   returns the result.
3. **The review closes without waiting.** `ListImportReviewView` takes an `onImported` closure and calls it with the
   result after its write, then dismisses. `CaptureScreen` passes one that hands the photos to `BrowserModel`,
   which outlives the sheet and owns the run.
4. **The Add list photos door.** **Add list photos** is in a list's context menu in Lists, next to **Open page**.
   It opens the list's page in Capture (`router.capture`, as **Open page** does) and arms a read for that list. One
   second after the page finishes loading, as the passive capture waits, Capture starts the read if the loaded
   page's canonical URL (`PlaceListPageIdentity`) is the list's. Otherwise it disarms without reading. The same item is in Capture's
   **List tools** menu when the current page is a saved list's page, for a second try without leaving Capture.
   - The read is `ListReadPurpose.listPhotos(PlaceList.ID)`: the same extraction, with the same progress, then **no
     Maps search**. Its entries are paired with the list's current entries (no `leftOn`) by
     `IncomingPlaces.existingEntries(for:among:)`, and each pair with a non-blank image URL becomes a
     `PlaceListPhoto` for the saved entry's place. Unpaired entries are counted, not searched.
   - Any current entry whose place has no pictures counts, new or not. That is what makes this an explicit way
     back for a place whose pictures were removed (ADR-0012 D6), alongside Find pictures.
5. **`ListPhotoFetcher`**, in `BrightLightsPlaces`, takes the photos and runs them through `PictureFetchClient`,
   the database, `date`, `uuid` and `continuousClock` dependencies. It returns a `ListPhotoSummary`. In order:
   - **One request per place.** The first photo for a place wins, and the rest are dropped before any request.
   - **Skip without a request** a place that already has a picture or no longer exists, read just before its turn.
   - **`robots.txt` once per host per run**, held for the run only, not in the finder's app-wide cache. A 403 or
     429 stops the run as blocked. Any other failure allows, as S2a's does. A photo whose path the rules
     disallow is skipped and counted. The rules are checked against the URL as given, so a disallowed URL is
     never retried without its query.
   - **Only `http` and `https`** URLs, upgraded from `http` to `https` as the finder does.
   - **The full size first.** A URL with a query is tried first without it, and as given only when that fails
     (non-2xx, over the cap, or not an image). Every other URL is tried once.
   - **Each image capped at 10 MB**, and processed with `ImagingKit` off the main actor. There's no ranking and no
     size floor: the list chose the photo.
   - **Written through `addIfNone`** with source `list` and the URL actually fetched as `sourceURL`, each in its own
     short write. A picture added or synced during the run wins.
   - **A pause between image requests** of `max(1 s, the host's crawl-delay)`, from the clock, so the Times' list
     takes two to three minutes.
   - **A 403 or 429 on an image** stops the run as blocked. Any other failure is counted, and the run goes on.
   - **Cancellation** stops between photos. What's written stays, and the next run skips those places.

   `ListPhotoSummary` carries `added`, `alreadyHadPicture`, `failed`, `disallowed`, `unpaired` (0 at import) and
   `stopped` (`nil` or `.blocked(host)`).
6. **Where the run lives.** `BrowserModel` holds the one run, as a `ListPhotoRunState` enum: `.idle`,
   `.running(progress, task)` or `.finished(ListPhotoSummary)`. It isn't tied to the page, so navigating in
   Capture doesn't cancel it. While a run is going, **Add list photos** is disabled in both menus, and a new
   import's photos wait for it to finish, then run. Capture shows its progress in the read's capsule when no read
   is showing ("List photos: 12 of 98"). The summary shows in the same capsule until it's tapped or ten seconds
   pass, for example "Added 97 list photos · 3 had one · 2 failed", with an added "Stopped: static01.nyt.com
   blocked the request" when it stopped. An import with no photos to fetch shows nothing.
7. **No new manners.** The fetch uses the S2a client's user agent, ephemeral session and no cookies. It reads the
   photo host's `robots.txt`, makes at most two requests per photo, and never sends a login.

### The work

1. `BrightLightsSchema`: `PlaceListPhoto`, `PlaceListImportEntry.imageURL`, `PlaceListImportResult`, and
   `importList`'s new return (items 1, 2).
2. `BrightLightsPlaces`: `ListImportModel`'s carry of the image URL and its new return; the pairing for Add list
   photos, as a pure function; `ListPhotoFetcher` and `ListPhotoSummary` (2, 4, 5).
3. The app: `ListImportReviewView`'s `onImported`; `BrowserModel`'s `.listPhotos` purpose, armed read and run
   state; the two **Add list photos** items; Capture's progress and summary (3, 4, 6).
4. Closeout.

### Tests

All list text and URLs are invented, and all images are generated in the test. The repo is public.
- **Import:** a new list returns a photo for each entry with an image URL, in order, and none for blank ones. On a
  re-import, a known entry and a returning former entry give no photo, and an entry new to the list does. Two
  readings that become one entry give one photo.
- **Pairing:** a fresh read against a list's entries gives a photo per paired current entry with a URL, skips former
  entries, counts the unpaired, and makes no search.
- **`ListPhotoFetcher`**, with a stubbed fetch client, an immediate clock and an in-memory database:
  - It adds a photo to each place without one, as source `list` with the fetched URL, in order.
  - A place with a picture, or a deleted place, gets no image request.
  - Two photos for one place make one request.
  - `robots.txt` is read once per host per run: twice across two hosts, and again on a second run.
  - A disallowed path is skipped and counted.
  - A 429 on `robots.txt`, or on an image, stops the run as blocked, and the photos already written stay.
  - A URL with a query is fetched without it first, and falls back to the URL as given on a 404.
  - Over-cap bytes, and bytes that aren't an image, are counted as failed, and the run goes on.
  - A `data:` or `ftp:` URL is counted as failed with no request.
  - Cancelling mid-run keeps what was written.
- **The run state** (app tests, as `BrowserListReadTests` does): an import's photos queued behind a running run
  start when it finishes; navigating doesn't cancel a run; the armed read starts only on the list's own page.

### Done when

- `scripts/check-drift.sh` passes, and CI is green.
- Closeout (ADR-0005 D16), with a device gate whose check is § S2b device pass, below.

### S2b device pass

On a TestFlight build, on the iPad:
1. In Lists, open the Times' 100 Best list's context menu and choose **Add list photos**. Capture opens the page,
   reads it, then shows "List photos: n of …" while it runs, and a summary at the end. The list's rows fill in with
   thumbnails, and a place's detail says "From a list".
2. Choose **Add list photos** again. It reads the page, then finds every place already has a picture: the summary
   adds none.
3. Remove one place's pictures, then **Add list photos** once more: that place gets its list photo back.
4. Import a list you haven't imported before, if its Read as list (test) report shows Photos. The review closes at
   once, and the new places get their photos while you keep browsing.
5. On the iPhone and Wendy's phone, the same places show the same photos.

**Not in S2b:** a picture for a list entry that wasn't matched to a place, a list's photo replacing a website or
Photos picture, list photos for venues, storing an entry's image URL, and any change to how Read as list (test)
reports.

## S3 — Facets and labels

**Goal:** Jon and Wendy put labels on places, filter by them, and manage the vocabulary. Branch `m6/s3-labels`.
**Adds three synced tables, so Jon merges it,** after the architect's CloudKit steps (jon-platform
`persistence-and-sync.md` § Adding a synced table or column).

**What's there already.** `Household.ensureDefault` converges households at launch, repointing a private loser's
children and leaving a shared loser's to its cascade. `PlaceListEntry.id(listID:placeID:)` is the derived-ID
pattern (SHA-256 of the parts, shaped as a UUID). `PlaceFilter` in `BrightLightsPlaces` is Places' pure filter,
with device-local choices in `@Shared(.appStorage)`. The place detail is a `Form` in `PlacesView.swift`, and
standing changes record `authorID` from `@Shared(.currentPersonID)`. Settings is `SettingsView`'s sections.

### Decisions pinned in this plan

**The tables**

1. **Schema:** `placeFacets`, `placeLabels` and `placeLabelAssignments` as pinned above, in migration "Add labels
   v13", with `index_placeFacets_on_householdID`, `index_placeLabels_on_householdID`,
   `index_placeLabels_on_facetID`, `index_placeLabelAssignments_on_placeID` and
   `index_placeLabelAssignments_on_labelID`. `PlaceFacet`, `PlaceLabel` and `PlaceLabelAssignment` are `@Table`
   structs. `seedKey` is a `PlaceFacetSeed` enum (`neighborhood`, `cuisine`), stored as its string. All three join
   the `SyncEngine`'s tables and `cloudkit-expected-fields.txt`. Facets and labels ride the household's share
   (one FK, to `households`); assignments ride their place's (one FK, to `places`), and `facetID` and `labelID`
   are loose UUIDs.
2. **Derived IDs**, each a static `id(…)` in the `PlaceListEntry.id` pattern:
   - a seeded facet: `PlaceFacet.seededID(householdID:seed:)`;
   - a label: `PlaceLabel.id(householdID:facetID:normalizedName:)`, with `none` for a loose label's facet;
   - an assignment: `PlaceLabelAssignment.id(placeID:labelID:)`.
3. **Normalizing** is `PlaceLabel.normalized(_:)` in `BrightLightsSchema`: lowercase, fold diacritics, drop
   punctuation, collapse whitespace, trim. Every match of a label name uses it. A name that normalizes to empty
   is refused (`PlaceLabelError.emptyName`).
4. **Seeding:** `Household.ensureDefault` inserts Neighborhood (position 0) and Cuisine (position 1) for the
   survivor when it has no facet with that `seedKey`, with the seeded IDs, **only when the survivor is `.private`
   or `.sharedByMe`**. A `.sharedWithMe` household's facets come from its owner, so Wendy's device never writes a
   default name over a rename of Jon's that hasn't synced down yet.

**The one writer**

5. **`PlaceLabelOperations`** in `BrightLightsSchema` is the only writer of the three tables. Every operation is
   one transaction, takes `now` (and `ids` where it inserts), and sets `updatedAt` on what it changes.
   - **`createLabel(name:facetID:householdID:…)`** returns the existing label when one with the same normalized
     name is already in that facet (or loose), and creates nothing. Otherwise it inserts with the derived ID, or
     a random one when a renamed label already holds that ID (a renamed label keeps its ID).
   - **`assign(labelID:to:authorID:…)`** upserts the derived-ID assignment, so a second assign is a no-op.
     **`assign(labelID:to:replacingFacet:…)`** first removes the place's other labels in that facet: the
     Neighborhood editor uses it (ADR-0013 D3). **`unassign`** deletes the derived row.
   - **`rename`** keeps the ID. A rename to a name another label in the same facet already has throws
     `.nameTaken(existingID)`, and the UI offers Merge.
   - **`merge(_:into:)`** rewrites each of A's assignments as B's derived-ID row (keeping its `authorID` and
     `createdAt`), skips places that already have B, deletes A's rows, then deletes A. Merging a label into itself
     is refused. B keeps its facet.
   - **`move(_:toFacet:)`** (a facet, or `nil` for loose) keeps the ID, and throws `.nameTaken` when the target
     already has the name.
   - **`delete(label:)`** deletes its assignments, then the label.
   - **Facets:** `createFacet`, `renameFacet`, `moveFacets(fromOffsets:toOffset:)` (renumbering 0…n−1, as
     pictures do), and `deleteFacet`, which throws `.seededFacet` for a seeded one. Deleting a facet makes its
     labels loose, merging any whose name a loose label already has into that loose label, then deletes the
     facet.
6. **Convergence** (CloudKit law 3: no unique indexes, so two devices offline can make duplicates):
   - **Survivors**, by one total order each: seeded facets per (household, `seedKey`), the seeded ID first, then
     `createdAt`, then `id`; other facets per (household, normalized name), by `createdAt` then `id`; labels per
     (household, facet, normalized name), by `createdAt` then `id`.
   - **`PlaceLabelOperations.converge(householdID:in:)`** moves each losing facet's labels to its survivor, then
     merges each losing label into its survivor (as `merge`), then deletes the losers. It runs in the app's launch
     write, after `ensureDefault`.
   - **`ensureDefault`'s private repoint** moves the loser's facets and labels to the survivor, then runs
     `converge` for the survivor, so the loser's seeded facets and same-named labels merge into the survivor's.
     The shared rule needs nothing: the loser's facets and labels go with it by cascade, and assignments ride
     their places.
   - **Reads never write.** The vocabulary picks the same survivors and maps a loser's ID to its survivor's, so a
     duplicate that hasn't been converged yet reads as one label.

**Reading it**

7. **`PlaceVocabulary`** in `BrightLightsSchema` is ADR-0013 D8's one read: `PlaceVocabulary.read(householdID:in:)`
   returns the facets in position order, each with its labels by name and the count of places carrying each,
   then the loose labels with counts, plus the map from any label ID to its survivor's. S4's suggester and M7's
   `get_vocabulary` call it. A place's labels read through the same map.
8. **`PlaceLabelFilter`** in `BrightLightsPlaces` is the combination (ADR-0013 D9), pure: given the selected label
   IDs and the vocabulary, a place matches when, for each facet with a selected label, it carries one of that
   facet's selected labels (OR inside a facet), and it carries every selected loose label (AND across facets and
   loose labels). Nothing selected matches everything. `PlaceFilter` gains `labels: PlaceLabelFilter` and a
   place's label IDs, and applies it wherever it applies today, list and map. M8's `PlaceQuery` grows from it.

**The app**

9. **The detail's Labels section**, after Place: one row per facet that has labels on this place, "Cuisine" with
   "Sichuan, Noodles" as its value, and one "Labels" row for loose ones. A row's tap opens the picker filtered to
   that facet. Then **Add label**, which opens the picker over the whole vocabulary.
10. **The picker**, `LabelPickerView` on a `LabelPickerModel` in `BrightLightsPlaces`: a search field, then the
    matching labels grouped by facet with checkmarks for the place's, where a tap toggles. Neighborhood's labels
    (the facet whose `seedKey` is `neighborhood`) choose one, through `assign(…replacingFacet:)`; every other
    facet and loose labels allow several. When the search text matches no label's normalized name, the last row
    is **Create "Szechuan"…**, which asks for a facet (each facet, then Loose) and creates and assigns it.
11. **Places' filters** gain a **Labels** button beside More, "Labels" or "Labels · 2" when some are chosen. It
    opens a sheet (a popover on iPad) of the vocabulary's facets and loose labels with checkmarks, and **Clear**.
    The choice is device-local, `@Shared(.appStorage("brightLightsPlaceLabelFilter"))`, as the list choice is. A
    label that no longer exists reads as unselected.
12. **Settings → Labels** (ADR-0013 D7), a new Labels section with one link, on a `LabelsSettingsModel` with one
    `Destination` enum for its sheets and alerts:
    - **Facets** first, in order, reordered by dragging. A row's context menu has **Rename** and, unless seeded,
      **Delete** (confirmed: "Its labels become loose"). **Add facet** is in the toolbar.
    - Then one section per facet, then **Loose**, each label with its place count. A label row's context menu
      has **Rename**, **Merge into…** (a picker of every other label), **Move to…** (each other facet, or Loose)
      and **Delete**. Swipe is **Delete**. Delete confirms with the place count ("Leaves 4 places").
    - A `.nameTaken` from Rename or Move offers **Merge** into the label that has the name.

### The work

1. `BrightLightsSchema`: the migration, the three types and `PlaceFacetSeed`, the derived IDs, normalizing,
   seeding, the repoint and `converge`, `PlaceLabelOperations` and `PlaceLabelError`, `PlaceVocabulary`, the sync
   tables, and `cloudkit-expected-fields.txt` (items 1 to 7).
2. `BrightLightsPlaces`: `PlaceLabelFilter` and `PlaceFilter`'s use of it, `LabelPickerModel`, and
   `LabelsSettingsModel` (8, 10, 12).
3. The app: the launch write's `converge`, the Labels section, the picker, the filter button and sheet, and
   Settings → Labels (6, 9 to 12).
4. Closeout.

### Tests

Package, with every name invented:
- Migration v13 creates the tables and indexes, and the expected-fields test covers all three.
- Normalizing: "Sichuan", " sichuan ", "Sìchuān" and "Sichuan!" match; "  !! " is refused.
- `ensureDefault` seeds both facets once for a private household, seeds a `.sharedByMe` survivor, and seeds
  nothing for a `.sharedWithMe` one.
- `createLabel` returns the existing label for a matching name in the same facet, makes a separate one in another
  facet or loose, and gets a random ID when a renamed label holds the derived one.
- `assign` twice makes one row; `assign(…replacingFacet:)` leaves one Neighborhood label on the place and keeps
  its Cuisine labels; `unassign` removes it.
- `rename` keeps the ID and throws `.nameTaken` on a taken name. `merge` moves A's places to B, skips a place that
  has both, keeps `authorID`, deletes A, and refuses A into A. `move` keeps the ID and throws `.nameTaken`.
  `delete(label:)` deletes its assignments. `deleteFacet` refuses a seeded facet, makes the rest loose, and merges
  a collision with an existing loose label. `moveFacets` renumbers.
- Convergence, with seeded duplicates: two labels with one name in one facet, two custom facets with one name,
  and two seeded Cuisine facets each converge to the survivor by the pinned order, with every assignment on the
  survivor and none lost. Before `converge`, `PlaceVocabulary` already reads them as one, with combined counts,
  and writes nothing.
- Household convergence: a private loser's labels and facets end up on the survivor, its Cuisine merged into the
  survivor's Cuisine with its labels, and a same-named label merged. A shared loser's go by cascade.
- `PlaceVocabulary`: facet order, labels by name, counts of distinct places, loose labels last.
- `PlaceLabelFilter`: none selected matches all; two Cuisine labels match either; Cuisine plus Neighborhood needs
  both; a loose label is required; a deleted label's ID is ignored. `PlaceFilter` combines it with kind and
  standing.
- `LabelPickerModel`: search matches by normalized name; Create appears only with no exact match; creating needs a
  facet or Loose and assigns. `LabelsSettingsModel`: `.nameTaken` routes to the Merge offer.

### Done when

- `scripts/check-drift.sh` passes, and CI is green.
- The architect has run the CloudKit steps for the three tables and Jon has OK'd the diff, before the merge.
- Closeout (ADR-0005 D16), with a device gate whose check is § S3 device pass, below.

### S3 device pass

Jon deploys the three tables to Production, runs `testflight`, and installs on the iPad and iPhone, **the iPad
first** (it seeds the household's facets). On the iPad:
1. Settings → Labels shows Neighborhood and Cuisine, neither deletable. Add a facet, Vibe, and drag it above
   Cuisine.
2. On a restaurant, **Add label**: choose a Neighborhood, then choose another and see it replace the first. Create
   "Sichuan" in Cuisine and "takeout" loose. Its Labels section shows both rows.
3. On a second restaurant, type "sichuan": the picker offers the existing label, not Create.
4. In Places, **Labels**: Sichuan shows both restaurants; Sichuan plus the first Neighborhood shows one; adding
   takeout keeps the one that has it. The map shows the same places. Clear.
5. In Settings → Labels, rename Sichuan to "Szechuan", create "Sichuan" again on a third place, then merge it into
   Szechuan: all three places carry Szechuan. Delete Vibe: its labels show under Loose.
6. On the iPhone and Wendy's phone, the same labels and facets show, in the same order, on the same places. Wendy
   adds a label; it shows on the iPad.

**Not in S3:** suggestions of any kind and the coverage count (S4), labels on the place card or a list's rows,
labels on venues or listings, chat's vocabulary tool (M7), and lenses (M8).

## S4 — Suggested labels

**Goal:** labels arrive mostly as suggestions, and the places that already exist get a pass, so the first lenses
aren't empty. Branch `m6/s4-suggested-labels`. No schema change, so the architect merges it.

**What's there already.** S3's `PlaceVocabulary.read`, `PlaceLabel.normalized`, `PlaceLabelOperations` (`createLabel`,
`assign`, `assign(…replacingFacet:)`) and `LabelPickerModel`, which already finds the Neighborhood facet by
`seedKey`. `TastePrompt` is the house model call: `ModelRequest(tier: .frontierPreferred, …, responseFormat:
.jsonSchema(…))`, a defensive parse that degrades to nothing, and `FrontierResolver` to tell whether a key exists. A
place's list entries carry `detailsAsListed` and `blurb`. A place stores its pin and an address string, and no
neighborhood: see [ADR-0013 Amendment 1](../../decisions/0013-facets-and-labels.md#amendment-1--neighborhood-from-nycs-map-2026-12-04).

### Decisions pinned in this plan

**The sources**

1. **`LabelSuggestion`** in `BrightLightsPlaces`: a facet (or loose), and either `.existing(labelID)` or
   `.new(name, closest: labelID?)`, with its source (`map`, `list`, `model`). Suggestions are never stored
   (ADR-0013 D5).
2. **Neighborhood from NYC's map** (ADR-0013 Amendment 1).
   - **The data:** NYC Department of City Planning's 2020 Neighborhood Tabulation Areas, from NYC Open Data.
     `scripts/nyc-neighborhoods` downloads the GeoJSON once, keeps the residential areas (the dataset's own type
     field says which; parks, cemeteries and airports are dropped), simplifies each boundary to about 10 m, and
     writes `BrightLightsPlaces/Resources/nyc-neighborhoods.json`: each area's name and polygons, under 1 MB. The
     script, its source URL and the download date are committed, and a `README` beside the resource credits the
     source. Settings → About gets the line "Neighborhood boundaries: NYC Department of City Planning".
   - **The lookup:** `NYCNeighborhoods.name(at:)` in `BrightLightsPlaces`, pure, point-in-polygon over the resource,
     loaded once. A name loses a trailing parenthetical ("Bedford-Stuyvesant (West)" reads "Bedford-Stuyvesant").
     Outside every area it returns nil.
   - It's matched by normalized name to the Neighborhood facet's labels: `.existing` when one matches, otherwise
     `.new`. It's suggested only while the place has no Neighborhood label.
3. **The list's words.** Each of the place's list entries' `detailsAsListed` is split on "·" and ",", trimmed, and
   each piece matched by normalized name against the Cuisine and Neighborhood facets' labels, `.existing` only. A
   piece that matches nothing is dropped: the model sees the details line and proposes new labels from it.
4. **The model**, `LabelSuggester` in `BrightLightsPlaces`, a `DependencyKey` in the `TastePrompt` pattern
   (`testValue` returns nothing):
   - **In:** the place's name, kind, meals, address, note, each list entry's details line and blurb (each blurb cut
     to 600 characters), the map's neighborhood when there is one, and the vocabulary's facets with their labels.
   - **The prompt** says: use an existing label whenever one fits; a facet must be one of those given, or loose;
     at most six labels; no Neighborhood when one is given; nothing about price, hours or quality.
   - **Out:** `.jsonSchema(name: "place_labels")`, `{"labels": [{"facet": "<facet name, or empty for loose>",
     "name": "…"}]}`. The parse matches the facet by normalized name (an unknown facet drops the row) and the label
     by normalized name within it, then becomes `.existing` or `.new`. Malformed output gives no suggestions.
   - **When there's no key** (`FrontierResolver` finds none), the model source is skipped and the others still
     show.
5. **Combining**, `LabelSuggestions.combine(…)` in `BrightLightsPlaces`, pure: map, then list, then model, the
   first of any duplicate (same facet, same normalized name) winning; nothing already on the place; at most one
   Neighborhood. **`closest`** for a `.new` suggestion is the label in the same facet whose normalized name is
   nearest by edit distance, when that's at most a quarter of the longer name (rounded up); otherwise none.

**Where they show**

6. **In the detail,** under Labels, a row of chips: an existing label shows its name, a new one "New: Szechuan",
   with its closest beside it as "Sichuan?". A tap on an existing chip, or on "Sichuan?", assigns it. A tap on a
   New chip creates the label in its facet and assigns it. Neighborhood goes through `assign(…replacingFacet:)`.
   **Accept all** takes every existing-label suggestion; New chips stay for their own tap (ADR-0013 D6).
   - The map and list sources show whenever they have something. **The model runs only when the place has no
     labels**, once per place for the app's run (results held in memory, in the app), and shows a small progress
     line while it runs. Never during browsing: rows, the map and the Places list never compute suggestions.
   - All of it lives in a `PlaceLabelSuggestionsModel` in `BrightLightsPlaces`, with `@Dependency` for the
     database, `date.now`, `uuid` and `LabelSuggester`.
7. **The labeling pass,** in Settings → Labels: **Suggest labels for places with none** opens a screen that walks
   those places by name, one at a time: the place's name, kind, address and cover thumbnail, its suggestions as
   in the detail, **Accept all**, and **Next**. It fetches the next place's suggestions while the current one is
   showing, never more than one ahead. Places marked Not for us are left out. The last place's Next ends the pass.
   It runs on a `LabelingPassModel` in `BrightLightsPlaces`.
8. **Coverage:** Settings → Labels shows "12 places have no labels" above the pass's button, the same set the pass
   walks, Not for us excluded.

### The work

1. `scripts/nyc-neighborhoods`, the resource and its `README`, and `NYCNeighborhoods` (2).
2. `BrightLightsPlaces`: `LabelSuggestion`, the list-words matcher, `LabelSuggester`, `LabelSuggestions.combine`,
   `PlaceLabelSuggestionsModel` and `LabelingPassModel` (1, 3 to 7).
3. The app: the detail's chips and Accept all, the pass screen, coverage, and the About line (6 to 8).
4. ADR-0013's amendment is in this plan. Closeout.

### Tests

Package, with every place and list text invented. Coordinates may be real NYC points: they're public geography.
- `NYCNeighborhoods`: a point in Williamsburg names Williamsburg; a point in a park and one in New Jersey give nil;
  "Bedford-Stuyvesant (West)" reads "Bedford-Stuyvesant". The resource loads and is under 1 MB.
- The list's words: "Sichuan, Noodles · $ · Williamsburg" against labels Sichuan and Williamsburg gives both as
  existing; "$" and an unknown cuisine give nothing.
- `LabelSuggester` with a `StubModelClient`: the request carries the vocabulary and the place's words and uses
  `place_labels`; an existing name in another case and with accents becomes `.existing`; an unknown facet is dropped;
  a new name gets `closest` within the distance and none beyond it; malformed JSON gives nothing; no key makes no
  request.
- `combine`: map beats model for one Neighborhood; duplicates collapse; labels on the place are left out.
- `PlaceLabelSuggestionsModel`: the model runs only for a place with no labels, once per run; Accept all assigns
  only existing labels; a New tap creates and assigns; a Neighborhood accept replaces the old one.
- `LabelingPassModel`: walks unlabeled places by name without Not for us; prefetches one ahead; the count matches
  coverage.

### Done when

- `scripts/check-drift.sh` passes, and CI is green.
- Closeout (ADR-0005 D16), with a device gate whose check is § S4 device pass, below.

### S4 device pass

On a TestFlight build, on the iPad, with a frontier key set:
1. Open a Williamsburg restaurant with no labels: a Neighborhood chip "Williamsburg" (New, the first time) shows at
   once, and model chips follow within a few seconds, existing labels by name and new ones as "New: …".
2. Tap the New Neighborhood chip, then **Accept all**: the labels land, and new chips stay until tapped.
3. Open a second Williamsburg place: Williamsburg now shows as an existing label.
4. On a place from the Times' list whose details line names a cuisine you have as a label, that label shows.
5. Settings → Labels shows how many places have no labels. Run the pass for five places with Accept all and Next;
   the count drops by the places that got labels.
6. Remove the key: a place with no labels still shows its Neighborhood chip, and no model chips.
7. Settings → About shows the boundaries' credit.

**Not in S4:** suggestions for venues or listings, model suggestions for a place that has labels, a stored or
dismissed suggestion, neighborhoods outside NYC from any map, chat's vocabulary tool (M7), and lenses (M8).
