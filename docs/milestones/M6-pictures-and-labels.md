# M6 — Pictures and labels

*Architect, 2026-11-30. Arc: from places that are a name, a kind and a pin to places with pictures and labels, so
they're worth browsing and a lens or a chat has something to work with. Decisions:
[ADR-0012](../decisions/0012-place-pictures.md) and [ADR-0013](../decisions/0013-facets-and-labels.md). It starts
after M5. The repo is public, so every fixture uses invented places and generated images.*

The order after it, which Jon confirmed on 2026-11-30: **M7** chat staging ([ADR-0014](../decisions/0014-chat-stages-places.md)),
**M8** lenses ([ADR-0015](../decisions/0015-place-lenses.md)), **M9** opening hours and booking windows
(`open-questions.md`). Each gets its milestone file when the one before it closes.

## Slice ledger

- [ ] **S1** — A shared imaging kit
- [ ] **S2** — Pictures
- [ ] **S3** — Facets and labels
- [ ] **S4** — Suggested labels

Each slice is one dispatch, in this order. S1 is expanded below. The architect expands each later slice here before
dispatching it. The goals and pinned decisions already written for S2 to S4 are part of this plan.

**Merges:** S2 and S3 add synced tables, so Jon merges them. The architect merges the rest on approve, S1's
jon-platform PR included, once it has rerun that PR's verification.

## The schema, all of it, pinned now

M5 · S4 took v11 (`placeLists.shortName`), so M6's migrations are v12 and v13 (renumbered 2026-12-02).

**`placeImages`** (S2, migration "Add place images v12"). It's a child of `places`.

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

**Goal:** places have pictures from a list, their website, or Photos, shown wherever places are. Branch
`m6/s2-pictures`.

### Decisions pinned in this plan

- **Schema:** `placeImages`, exactly as pinned above.
- **`PlaceImageOperations`** in `BrightLightsSchema` is the only writer: add (processing through `ImagingKit`
  first, refusing a fifth picture), make cover, reorder, remove.
- **The preview-image reader** is a pure function in `BrightLightsExtraction`: page HTML → the first of
  `og:image`, `og:image:secure_url`, `twitter:image`, JSON-LD `image`, resolved against the page URL. It needs no
  HTML library: it reads `<meta>` tags and JSON-LD blocks the way the listing engine already reads JSON-LD.
- **The website fetch** happens when a place with a website and no pictures is added, and on **Find a picture**.
  It's one request for the home page, then one for the image, and follows ADR-0003 D4's manners through the
  existing robots rules. A failure is silent on add and reported on **Find a picture**.
- **List photos.** ADR-0011's import adds an entry's photo to its place when the entry is new to the list and the
  place has no pictures. **Add list photos** in a list's menu re-reads the list's page from the browser and does
  the same for every entry whose place has none. M5 S2's `ExtractedListEntry.imageURL` carries the photo.
- **Where pictures show:** the place detail's header (swipeable when there are several, with the source under it),
  check-sheet and list rows (thumbnail), and the map's callout. **Add from Photos**, **Find a picture**, **Make
  cover** and **Remove** are in the detail.
- **A removed picture stays removed** (ADR-0012 D6) with no column to remember it: the automatic fetch runs only
  when a place is added (and a list photo only for an entry new to its list), never on a later launch or sync. A place whose pictures
  were all removed gets a new one only through **Find a picture**.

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
