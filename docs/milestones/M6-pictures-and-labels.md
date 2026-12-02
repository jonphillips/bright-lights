# M6 — Pictures and labels

*Architect, 2026-11-30. Arc: from places that are a name, a kind and a pin to places with pictures and labels, so
they're worth browsing and a lens or a chat has something to work with. Decisions:
[ADR-0012](../decisions/0012-place-pictures.md) and [ADR-0013](../decisions/0013-facets-and-labels.md). It starts
after M5. The repo is public, so every fixture uses invented places and generated images.*

The order after it, which Jon confirmed on 2026-11-30: **M7** chat staging ([ADR-0014](../decisions/0014-chat-stages-places.md)),
**M8** lenses ([ADR-0015](../decisions/0015-place-lenses.md)), **M9** opening hours and booking windows
(`open-questions.md`). Each gets its milestone file when the one before it closes.

## Slice ledger

- [x] **S1** — A shared imaging kit
- [ ] **S2a** — Pictures on places
- [ ] **S2b** — List photos
- [ ] **S3** — Facets and labels
- [ ] **S4** — Suggested labels

Each slice is one dispatch, in this order. S2 became S2a and S2b on 2026-12-02. S1 and S2a are expanded below.
The architect expands each later slice here before dispatching it. The goals and pinned decisions already written for S2b to S4 are part of this plan.

**Merges:** S2a and S3 add synced tables, so Jon merges them. The architect merges the rest on approve, S1's
jon-platform PR included, once it has rerun that PR's verification.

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

## S2b — List photos

**Goal:** a list's places get the list's own photos, at import and for lists imported before pictures existed.
Its decisions are pinned above. The architect expands it after S2a merges.

**Before expanding it, confirm the read finds photos.** `ExtractedListEntry.imageURL` comes from a list page's
JSON-LD `image`, or from the model's read of the page's links. Neither has been measured on the Times' list, which
is S2b's reason to exist. Jon runs **Read as list (test)** on that page in a Debug build, and the architect counts
the entries that carry an image URL. If few do, S2b is rethought, not dispatched.

**Already settled for its expansion:** S2b writes through S2a's `addIfNone` with source `list`, so a place with a
picture is never touched. The photos are fetched one at a time after the import's write, outside its transaction,
and the review closes without waiting. The photo host's `robots.txt` is read once per run.

## S3 — Facets and labels

**Goal:** Jon and Wendy put labels on places, filter by them, and manage the vocabulary. Branch `m6/s3-labels`.

### Decisions pinned in this plan

- **Schema:** the three label tables, exactly as pinned above, with Neighborhood and Cuisine seeded in
  `Household.ensureDefault`.
- **`PlaceLabelOperations`** in `BrightLightsSchema` is the only writer: create a label (in a facet or loose),
  assign, unassign, rename, merge, move between facets, delete; create, rename, reorder and delete facets.
- **`PlaceVocabulary`** is ADR-0013 D8's one function: facets in order, each with its labels and place counts,
  then loose labels with counts. S4's suggester and M7's `get_vocabulary` both call it.
- **The place detail** gets a **Labels** section: each facet with its labels as chips (Neighborhood as a single
  choice, the rest multiple), then loose labels, and **Add label**, which searches the vocabulary and offers to
  create one. Creating needs a facet choice or Loose.
- **Places' filters** gain a **Labels** control: pick labels, grouped by facet, combined by ADR-0013 D9's rules.
  The combination is a pure function in `BrightLightsPlaces` that M8's `PlaceQuery` grows from.
- **Settings → Labels** manages the vocabulary (ADR-0013 D7).

## S4 — Suggested labels

**Goal:** labels arrive mostly as suggestions, and the places that already exist get a pass, so the first lenses
aren't empty. Branch `m6/s4-suggested-labels`.

### Decisions pinned in this plan

- **The suggester** in `BrightLightsPlaces` returns `[LabelSuggestion]` for a place, each either an existing label or
  a **new** one with its facet and the closest existing label. Sources, in ADR-0013 D5's order: Neighborhood from
  the place's Apple Maps address, the list entries' details lines, and then the model.
- **The model call** goes through `LLMClientKit` structured output with the place's name, kind, meals, list
  blurbs, note, and `PlaceVocabulary`. The prompt requires existing labels where they fit. It runs when a place's
  detail opens and has no labels, and in the pass below. Never during browsing.
- **In the detail,** suggestions show as chips under Labels, with **Accept all**. New labels show as "New: …" and
  need their own tap.
- **The labeling pass** is in Settings → Labels: **Suggest labels for places with none** walks those places a
  screen at a time, each with its suggestions, **Accept all**, and Next.
- **Coverage shows:** Settings → Labels shows how many places have no labels, which is the work list.
