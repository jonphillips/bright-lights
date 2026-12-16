# Effort — Names sort the way you'd file them, and the dossier says what kind of place it is first

**Status:** Dispatched · **Summary:** Every alphabetical list in the app sorts names the way a library or Apple Music
does: a leading "The", "A" or "An" is skipped, case and accents are ignored, and numbers sort by value, so The Four
Horsemen files under F. The place dossier then leads with what kind of place it is: under the photo, after the kind
and neighborhood, come all its labels, then what each list says about it, before the note, hours and facts. No
schema change.

**Implements:** [ADR-0007](../decisions/0007-places-and-the-check-sheet.md) (places) and the dossier from
[places-dossier](archive/places-dossier.md). Branch `effort/names-and-the-dossier`. Runs first, before
[union-hall-calendar](union-hall-calendar.md).
**Model:** `PlaceDetailView.placeForm` and `placeMetadata` and `PlaceDetailLabels` (`BrightLights/PlacesView.swift`),
and the `localizedStandardCompare` call sites listed in A3.

## Why

- `PlacesView` fetches `Place.order(by: \.name)`, which is SQLite's byte order: "The Four Horsemen" files under T,
  and a lowercase name sorts after every capitalized one. Elsewhere `localizedStandardCompare` fixes case and
  numbers, but still files "The …" under T.
- In the dossier, the line under the photo reads "Food · Dinner · Williamsburg" and stops. The other labels are in
  the Labels section, and each list's write-up is in the Lists section, both below hours and facts.

## The work

### A — Name order (`BrightLightsSchema`)

1. **`NameOrder`**, beside `PlaceNameNormalization`:
   - `sortKey(_ name: String) -> String`: trim whitespace, drop leading characters that aren't letters or digits
     (quotes, brackets, an em dash), then drop a leading English article, "The", "A" or "An", in any case, when a space
     and at least one more letter follow. "The Four Horsemen" → "Four Horsemen". "A&W", "A.O.C." and "Theory" are
     unchanged. "The" alone is unchanged.
   - `areInIncreasingOrder(_ lhs: String, _ rhs: String) -> Bool`: `localizedStandardCompare` on the keys, then on the
     full names, so "The Smile" and "Smile" have a stable order.
   - English only: "Le Bernardin" stays under L, as a New Yorker would look for it. The known miss is a name whose
     first word looks like an article and isn't one, such as An Choi, which files under C. Leave it.
2. **The display isn't touched.** The name reads exactly as stored everywhere. Only the order changes.
3. **Use it wherever the app sorts names or titles alphabetically for display.** The architect found these on
   2026-12-15. Check for others with `git grep -n "localizedStandardCompare\|order(by: \\\\.name)\|order(by: \\\\.title)"`:
   - Places: `PlacesView`'s `places` fetch (sort in Swift where it's shown, as the SQL order can't use the key),
     `PlaceCheckSheet` (the tie after distance), `PlaceFactsViews`' place picker, `ListEntryEditor`,
     `PlaceLensEvaluation`, `PlaceRefreshQueue`, `BookingOpening`, `PlaceMapSearch` (after folding),
     `LabelsSettingsView`'s place names.
   - Lists: `ListsView` (titles), `CaptureScreen`'s list picker, `PlacesView`'s and `PlaceLensViews`' list chips (short
     names), and a list's entries where ranks tie or are absent (`PlaceList.importOrder`, `IncomingPlaces`).
   - Sources: every `Source.active.order(by: \.name)` that's shown in name order, `RoundsProjection`,
     `SourcePageMatcher`, `BrowserModel`, `NewProjection`, `WhatsOnProjection`, `StayPlan`.
   - The chat helper: `BrightLightsMCPServer`'s name and title sorts, so a chat sees the app's order.
   - Not: `NeighborhoodFilter` (neighborhoods have no articles, and its "likely" order is deliberate), and any sort
     whose first key isn't the name (rank, date, distance, standing) except for its name tie-break.

### B — The dossier leads with what kind of place it is (`PlaceDetailView`)

The same view serves the iPad panel over the map, the iPhone sheet and the pushed screen, so all three change.

1. **The top section**, under the photo, in this order:
   - the name, on the pushed screen only (as today);
   - the metadata line, as today: kind, meals, Neighborhood, season;
   - **a labels line:** every other label assigned to the place, joined with " · ", in the vocabulary's facet order
     and each facet's label order, then loose labels. Same style as the metadata line, wrapping as needed. Omitted when
     there are none. Neighborhood isn't repeated;
   - **Known for**, when the dossier has it: the same `PlaceFactRow`, with its source and its remove action, moved
     out of the About section of `PlaceFactsDetailSections` so it shows once;
   - the action row, as today.
2. **The Lists section moves up**, to right after the top section, before Note. It keeps its content and order: the
   list in context first, each with its badge, its rank and name as listed, details, and the full write-up. Add to
   list… stays at its foot. A place on no list keeps the Add to list… row where the section sits today, after Visits,
   so it doesn't push hours down for nothing.
3. **Everything else keeps its order:** Note, business status, hours, facts, the Labels section (it's where labels
   are edited, so it stays), Visits, Pictures.

## Tests

- Package, `NameOrder`: "The Four Horsemen" between "Eataly" and "Gage & Tollner"; "the four horsemen" and "The Four
  Horsemen" next to each other; "A&W", "A.O.C.", "Theory" and "Anthem" unchanged keys; "\u{201C}The Odeon\u{201D}" under O;
  "Le Bernardin" under L; "4 Charles" before "21 Club"; "The" alone; "Smile" and "The Smile" stable.
- Package: `PlaceCheckSheet` groups, list entries without ranks, and `RoundsProjection` use the order (one test each).
- App: the dossier's labels line lists the non-Neighborhood labels in facet order and is absent with none.
- **Simulator check (executor):** the iPad simulator with the invented UI-test seed, with a place named "The …" and a
  place with three labels and two lists. Attach two screenshots to the PR: the Places list showing the "The …" place
  under its second word, and the dossier panel over the map showing the labels line, Known for and the Lists section
  above the hours.

## Done when

The tests pass, the screenshots are on the PR, the build is green through `quiet-run` for iOS and Mac, and SwiftLint
is clean. Then closeout (ADR-0005 D16), appending the device gate below.

## Device gate (Jon)

TestFlight, iPad:

1. Places → The Four Horsemen is under F. Lists and Sources sort the same way.
2. Places → map → tap a labeled place on a list → under the photo: kind and neighborhood, then its other labels, then
   Known for, then what each list says, all before the hours.
3. Tell the architect whether Known for belongs up there, and whether any name files where you didn't expect.
