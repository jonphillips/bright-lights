# Effort — Taps that answer at once

Status: Ready
Summary: Finishing a review, keeping an event, and opening, rating or labelling a place each make you wait 0.4 to 1.7 seconds on a fast Mac, longer on an iPad. The audit found why: screens redo whole-library work for every row, or read every picture to show one place's. This PR fixes all six causes. In the audit's test copy, finishing a review went from 1.7 s to 0.6 s, and rating a place from 0.6 s to 0.25 s. Nothing looks different, and nothing synced changes.

**Implements:** jon-platform `docs/ios/swift-style.md` § Live queries stay cheap. The measurements are in the
[live-query audit](https://github.com/jonphillips/jon-platform/blob/main/docs/reviews/2026-12-30-live-query-cost.md); you don't need to read it.
Takes all six bugs that were open in `docs/bugs.md`, named by label below.

- [ ] One dispatch, one PR, one commit per item, in this order.

No item changes what a screen shows, its order or its wording. If one would, stop and ask in the PR.

## 1. Pictures and other narrowed queries start from `.none` (place-pictures-read-all)

A bare `@FetchAll private var images: [PlaceImage]` reads the whole table on the main thread before `init` narrows it. Write
`@FetchAll(PlaceImage.none) private var images: [PlaceImage]`, and leave the `init` line as it is.

The bug names three declarations. Fix all sixteen that `init` replaces, since the edit is the same:

| File | Properties |
| --- | --- |
| `PlacePicturesView.swift` | `images` in `PlacePicturesSection` and in `PlacePicturesHeader` |
| `AppContainer.swift` | `listings` in `WhatsOnScreen`; `reactions` and `listingSources` in `ListingDetailView` |
| `PlacesView.swift` | `allVisits`, `allLists`, `allListEntries`, `allFacets`, `allLabels` and `allLabelAssignments` in the place's detail; `entries` in `EditListEntryEditor` and in `AddToListEditor` |
| `SourcesView.swift` | `listings` in `ClearedListingsView` |
| `PlaceLabelsViews.swift` | `assignments` in `PlaceLabelAssignmentObserver` |
| `GettingHomeViews.swift` | `sources` in `ListingGettingHome` |

A `@FetchAll` that `init` doesn't replace stays bare: `.none` there would empty the screen.

## 2. A map marker doesn't search the places (map-markers-refilter-places)

In `PlacesView.swift`:

- In `mapPane`, delete `|| openMapCardPlace?.id == place.id`. `openMapCardPlace` is found by `selectedPlaceID`, so the clause is only true when the one
  before it is.
- `householdPlaces` works out `household` again for every place it filters. Read `household?.id` once, before the filter.

## 3. The review looks artists up by key (review-rescans-artists)

`ScreenList.householdArtistPlays` filters every artist for each row, and `ArtistPlaysLine.line` then scans them all by name.

- Add `ArtistPlaysLookup` to `BrightLightsTaste`, beside `ArtistPlaysLine`. Its init takes the plays and a household ID, keeps that household's, and groups them by
  `artistKey`. It holds `artistKeys` and `titleArtistKeys`, and `line(for:)` looks up only the listing's candidates.
- It replaces `ArtistPlaysLine.line(for:plays:)`, so there's one way to get the line. The rules don't change: a one-word title still needs strong evidence, the most-played
  artist wins, and ties go to the earlier key.
- `ScreenList.body` builds one lookup in a `let` and passes it to the sort and to each row. `TastePrompt.batches` builds one before its loops, where today it filters
  again for each listing. `ListingDetailView` builds one for its single line.

## 4. Possible Bookings works itself out once per redraw (coming-up-rebuilds)

In `WhatsOnScreen` (`AppContainer.swift`), `projection` and `stayOpenings` are computed properties, and one redraw reads each several times.

- `body` takes each once, in a `let`, and passes them down: to `comingUpContent`, `mixedDeadlines`, `passedSection` and `itemRows`, and to the `id:` of `.task` and the value of
  `.onChange(of:)`.
- Code that runs later (inside `.task`, `.onAppear`, the `.onChange` actions, and the sheets) keeps reading the properties, so it sees the state at that moment.

## 5. An index for the artists (artist-plays-no-index)

Migration `"Add artist plays index v27"`:

```sql
CREATE INDEX "index_artistPlays_on_householdID_and_artistKey" ON "artistPlays"("householdID", "artistKey", "id")
```

It's local: no column changes, so `cloudkit-expected-fields.txt` doesn't either. Keep `index_artistPlays_on_householdID`.

## 6. Places stops watching the sync records (sync-metadata-wakes-places)

Do this last: the audit measured Places without this query, but didn't try the fix.

`PlacesView`'s `metadata` query reads `SyncMetadata`, which every write to any synced table touches, so each write redraws Places a second time. Places only needs it to choose between two
households, which happens while a share is arriving.

- `Household.sharingStates(in:) -> [UUID: HouseholdSharing]` in `BrightLightsSchema`, taken from the body of `sharingLookup(in:)`, which then calls it.
- `PlacesView` drops the query and holds those states in `@State`, empty at first. `.onChange(of: households, initial: true)` reads them with one `database.read`, wrapped in `withErrorReporting`.
  `household` still calls `Household.survivor`, and a household with no state counts as private. With one household the answer is right before the read.
- Reading on that change is enough. SQLiteData writes a shared household's row and its owner in one transaction, so the owner is there when `households` changes. When
  `ensureDefault` removes the extra household, `households` changes again.
- Settings and Taste notes keep their queries: Settings shows the sharing state live, and the audit didn't find either one slowing a tap.

## Tests

Package:

- **`ArtistPlaysLookup`:** move the existing `ArtistPlaysLine` expectations to it unchanged. Add: another household's plays never match; two performers who tie on plays give the earlier
  key; a one-word title with 24 plays and no year gives no line.
- **The index:** `db.indexes(on: "artistPlays")` has it with its three columns in order, and `EXPLAIN QUERY PLAN` for `ArtistPlay.canonical` names it. See the second fail without the migration.
- **`sharingStates`:** a household whose metadata has another owner is `.sharedWithMe`, one of ours is `.private`, and one with no metadata is absent. If a test can't write
  `SyncMetadata`, say so in the PR and test the choice through `Household.survivor` instead.

UI: no new test, since nothing on screen changes. These already cover the changed paths and must pass. `scripts/verify` runs only UI classes whose files changed, so run these three classes with
`scripts/app-tests`:

- `StaysUITests`: `testArtistPlaysShowOnTheReviewRowAndTheDetail`, `testPossibleBookingsListsDeadlinesWithoutStays`, `testAWaitingTryInDeadlinesOffersTheCalendarNotTheAnswers`;
- `PlacesAndListsUITests`: `testPlaceMapPinOpensAndReopensItsCard`, `testPictureHeaderDoesNotChangeTheNoteRowWidth`, `testDossierEditOffersStarsByTheWholeListsRatings`;
- `CaptureAndResponsivenessUITests`: the two `testResponsiveness…` tests and `testCaptureReviewAllOpensOneScreenAndDoneClearsIt`.

## Done when

- Those pass, `scripts/verify` is green, and closeout has run (ADR-0005 D16).
- `git grep -nw SyncMetadata -- BrightLights/PlacesView.swift` prints nothing. It prints one line on `main`.
- `git grep -nw householdArtistPlays -- BrightLights` prints nothing. It prints five lines on `main`.

**Device pass:** none. Nothing looks different, and with-Wendy already opens Places on her phone, the one place item 6 could show the wrong household.

## Out of scope

- Timing it again. The audit measured the fixes, and its harness was thrown away.
- `TasteCounts` and the other work left in a review's 0.6 s.
- Whole-table queries on small tables that `init` doesn't replace.
