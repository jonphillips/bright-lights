# Effort — The place's dossier over the map, the map follows the filters, and every list on the row

**Status:** Ready · **Summary:** Places, a list's screen, and a lens's screen adopt Galavant's Region guide standard. The
list stays put, and tapping a row or a pin opens the place's dossier in a panel over the map's right edge, about 14%
wider than Galavant's. Tapping another place swaps it in, and the pin stands out and comes into view. On iPhone the
dossier is a half-height sheet. Changing a filter, a neighborhood above all, frames the map to the pins that are left. A
place's row on Places names every list it's on, not just the first. No schema change.

**Implements:** [ADR-0007](../decisions/0007-places-and-the-check-sheet.md) D5 ("the map and the ideas list are one
screen … as in Galavant"). **Model:** Galavant `Galavant/Ideas/IdeaMapSplitView.swift` (the panel),
`IdeaDetailView.Chrome` and `PoolMapView` (the focused pin). Read Galavant's archived briefs
`guide-dossier-panel.md` and `ideas-map-and-guide.md` Parts 1 and 2 first: this effort is those two, in Bright Lights.

## Why

Jon, 2026-12-14: Galavant's Region guide "finally nailed the interaction between a list of places, the map, and the
dossier on the right," and the dossier could be 10–20% wider. Bright Lights today:

- Tapping a row or a pin pops a `PlaceCard` popover anchored to it. **Details** then opens `PlaceDetailView` as a
  full sheet over everything. That's two steps, and the list and map are hidden behind the sheet.
- Places, a list (`PlaceListDetailView`) and a lens (`PlaceLensViews`) each build this list-and-map split and its
  popover on their own.
- The map's camera starts on a fixed NYC region and never follows the filters. Picking Greenpoint leaves the map
  on all of Brooklyn.
- A place's row shows `memberships.first?.badgeText` (`PlaceCheckSheet.Row.listBadge`), so a place on three lists
  names one.

## The work

### Part 1. One split container, with the dossier as a panel (regular width)

- **`PlaceMapSplitView`** (new, the app target) is Galavant's `IdeaMapSplitView`. It takes the open place's id, an
  `onClose`, a list column and a map. All three screens use it on regular width.
  - The list column keeps today's width (`minWidth: 320, idealWidth: 390, maxWidth: 480`) and always shows.
  - When a place is open, the panel floats over the map's trailing edge: **410 points wide** (Galavant's 360 plus about
    14%), inset 12 points, a 16-point corner radius, a shadow, and the system background. It takes `.id(placeID)`, so
    another place replaces it instead of updating it.
  - While the panel is open, the map gets `.safeAreaPadding(.trailing, 422)`, so framing and the focused pin land in
    the part of the map you can see.
  - The panel slides in from the trailing edge and fades. Swapping between places doesn't animate.
- **The panel is the place's dossier: `PlaceDetailView` with a chrome value,** as Galavant's `IdeaDetailView.Chrome`
  does it:
  - `.navigationBar` is today's view, still used wherever `PlaceDetailView` is a sheet or a push (Stays, chat review,
    search, add).
  - `.panel(onClose:)` draws its own header row: the name (one line, headline), **Edit**, and a close button
    (`xmark`, "Close"). It sets no navigation title or toolbar. **Don't wrap the panel in a `NavigationStack`.**
  - The dossier's own sheets (log visit, labels, booking, add to stay, delete) work the same in both.
- **What the card showed moves into the dossier,** so retiring the popover loses nothing. The dossier's **Lists**
  section becomes the card's list entries: badge, the name and details as listed, and the full blurb. Each entry still
  opens its list. When the dossier opens from a list's screen, that list's entry comes first, as
  `PlaceCardContent(listContext:)` orders it today. A dropped pin keeps its Delete.
- **Every tap goes to the panel.** A row tap, a pin tap, and a search result picked on the map
  (`selectMapSearchResult`'s `.card`) set the open place. Leave the Responsiveness workload's seeded detail sheet as it
  is, so its measurements stay comparable. Tapping another place swaps it, and
  Close clears it. The card popovers go from these screens. If nothing else uses `PlaceCard` afterwards, delete it.
- Keep today's `PlaceDestination` enum as the single source. Replace `.card(id, anchor)` with `.dossier(id)` rather
  than adding a second destination, and drop `PlaceCardAnchor`.

### Part 2. The focused place stands out on the map and in the list

- **The pin:** today's `selectedPin` (an accent-tinted `Annotation`) becomes the focused place's pin. Make it about 1.5×
  a marker, accent-filled with a white stroke, as Galavant's focused pin is. Draw it last, so it sits on top. Its tap
  opens the dossier.
- **Into view:** when focus changes to a place outside the visible map (allowing for the panel), pan so it's centered.
  Keep the span, and don't zoom.
- **The row:** the open place's row stays tinted (as `selectedPlaceID` does now). When the place was opened from a
  pin, scroll its row into view (`ScrollViewReader`).
- Closing the dossier clears focus, and the pin goes back to a plain marker.

### Part 3. iPhone: a sheet that starts at half height

On compact width, the dossier is a sheet over the list or map, as Galavant's is:
`.presentationDetents([.medium, .large])`, `.presentationBackgroundInteraction(.enabled(upThrough: .medium))`, and
`.panel(onClose:)` chrome. Tapping another row or pin behind it swaps its content in place without dismissing it (the
content takes `.id(placeID)`). The list/map segmented picker stays.

### Part 4. The map frames what the filters leave

- **`PlaceMapFraming.region(latitudes:longitudes:)`** (new, `BrightLightsPlaces`, pure) returns the region that
  frames the given pins: their bounding box with 15% padding on each side, at least 0.006° of latitude and longitude
  (a few blocks), centered on the box. It returns nil for no pins. A single pin gets the minimum span around it.
- **When it frames:**
  - On Places, when the screen appears and whenever a filter changes: kind, meal, standing, open, list, neighborhood,
    labels, and the More toggles. Derive one `Equatable` value from the filter state and frame on its change. Animate
    the move.
  - On a list's screen, when it appears and when its Show or Open filter changes; on a lens's screen, when it appears
    and when whatever narrows its pins changes. Both replace today's fixed starting camera.
  - Not when data changes under the filters (a sync, a new place, an edit), not when the dossier opens, and not when
    nothing is left to frame.
- It frames the pins the map shows: `PlaceMapPins.visiblePlaces`, which keeps the open place's pin even when it's
  filtered out.

### Part 5. Every list on a place's row (Places)

- `PlaceCheckSheet.Row.listBadge: String?` becomes `listBadges: [String]`: every current membership's `badgeText`, in
  the lists' order (`PlaceListMembershipProjection` already orders them).
- `PlaceCheckSheetRowView` shows them on one caption line joined with `", "`, at most two lines. The line is left out
  when there are none.

## Tests

- **Package:**
  - `PlaceMapFraming`: several pins give their padded box; one pin gives the minimum span around it; a box narrower
    than the minimum is widened about its center; no pins give nil.
  - `PlaceCheckSheet`: a place on three lists has three badges, in list order; a place on none has none.
- **App target:**
  - The `PlaceDestination` change: from an open dossier, tapping another place sets `.dossier(newID)` in one step, and
    close clears it.
  - The filter key changes when a neighborhood is added or removed, and doesn't change when a place is edited.
- Existing UI tests that open a card (`place-detail-sheet`, the long-blurb card fixture in `BrightLightsApp.swift`)
  move to the dossier. The long-blurb fixture now proves the dossier's actions stay reachable above a long blurb.

## Not in this effort

- Resizing or dragging the panel, and remembering the iPhone sheet's height (Galavant doesn't either).
- Widening Galavant's panel to match. That's Galavant's to dispatch if Jon wants it.
- Lifting `PlaceMapSplitView` into jon-platform. It's recorded in jon-platform's `SEAM-LEDGER.md`.

## Done when

`scripts/check-drift.sh` passes, and the app-target tests ran headless and passed. Closeout (ADR-0005 D16), appending
the device gate below.

## Device gate (Jon)

On the iPad, on Places:

1. Tap a row: the dossier floats over the right of the map, the list stays, and the pin is big and accent-colored.
2. Tap three more rows, then a pin: each swaps in with no back step. The pin's row scrolls into view and tints.
3. Tap a row whose place is off the map: its pin pans into view.
4. Pan the map with the panel open. Edit something, save, then Close.
5. Pick Greenpoint under Neighborhood: the map frames Greenpoint's pins. Add Williamsburg: it widens to both. Pick
   Food · Dinner: it frames what's left.
6. Find a place on several lists: its row names each one.

Then open a list and a lens: the same dossier and framing. On the iPhone, tap a row: a half-height sheet. Tap another
behind it: it swaps. **Then judge:** is 410 points the right width?
