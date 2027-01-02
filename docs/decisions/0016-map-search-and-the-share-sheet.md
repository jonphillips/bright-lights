# ADR-0016: Search on the map, and places from the share sheet

*Status: proposed — 2026-12-05. Summary: The Places map gets a search field over the map that finds our own places
first and then Apple Maps, and moves the map to what's picked. A share extension takes an Apple Maps place, a
contact card or a web page and adds it as a place, through the same path as tapping the map. For the extension to
write, the store moves into an app group, with Galavant's suspension handling lifted into `CloudSyncKit`. Both
designs are Galavant's (its map search overlay, ADR-0020 and its share target). Listings still come in only through
Capture.*

## Context

Jon, 2026-12-05, after the device pass: "right now the map functionality is pretty limited. We need a search
function AND a share extension, both of which we can lift from Galavant."

What's there today:

- **Search exists only inside Add place.** `MapPlacePicker` is a sheet with a list of Apple Maps results, built on
  `MapPlacesKit` (M4 S1, lifted from Galavant). Nothing searches the map itself, and nothing searches our own
  places by name except the list's filters.
- **There's no share extension.** ADR-0005 item 5 deferred a Safari one for listings, since the in-app browser
  covers Rounds. `PRODUCT.md` lists it under Later.
- **The store is in the app's own Application Support.** jon-platform `persistence-and-sync.md` § Capture into a
  shared container says a share extension writes the store directly, so the store has to live in an app group.

Galavant has every piece. `Galavant/MapPlaceSearchOverlay.swift` is a search field laid over its ideas map,
scoped to the camera, on the same search model `MapPlacesKit` now carries. `GalavantShare` takes a web page, an
Apple Maps place or a contact card (Galavant ADR-0020) and confirms the capture in a sheet. Galavant also handles
the two hard parts of a store in an app group: an extension's writes reaching CloudKit, and iOS killing the app
for holding a lock in a shared container when it's suspended (`0xdead10cc`).

Jon chose (2026-12-05): the extension takes places only, Galavant's way. Search covers our places and Apple Maps.
The work runs right after Device-pass round 2, before M7 S3.

## Decision

1. **Search sits on the map.** A search field over the Places map, Galavant's overlay, built on `MapPlacesKit`'s
   `MapPlaceSearchModel` scoped to the camera's viewport. As Jon types, **our own places come first**: a name match
   that ignores case and accents, across all of the household's places, whatever the list's filters say. Apple
   Maps suggestions follow. Picking one of ours moves the map to it and opens its card (M6 S2d). Picking an Apple
   Maps result resolves it, moves the map there and selects it as if Jon had tapped it, so the **＋ Add place** or
   **Open place** pill shows (Device-pass round 2, H). Return picks the first result. Search never adds a place by
   itself. **Add place** stays, for the iPhone and keyboard paths.
2. **The share sheet adds places.** The extension activates for an Apple Maps place (`com.apple.mapkit.map-item`),
   a contact card (`public.vcard`) or a web URL, using Galavant ADR-0020's predicate rule. Each share becomes a
   candidate `MapPlace` and goes through the add path the map uses, so a place already in our household is found
   by its Apple Maps identity and shown as already in Places, never added twice. A web page gives a name and
   address from its structured data or title. Then the Apple Maps match that list import already uses (ADR-0011)
   finds the place. If nothing matches, the sheet offers the Apple Maps search with the page's name filled in,
   as list import does. The sheet confirms the name, kind and standing (To try by default) and adds. The shared
   URL isn't stored as the place's website, since it's usually an article about the place.
3. **Listings don't come through the share sheet.** ADR-0005 item 5 stays deferred for listings, and Capture's
   browser stays the only way they come in.
4. **The store moves into an app group.** The Release group is `group.com.jonphillips.BrightLights`, and Debug uses
   `.dev` (jon-platform `persistence-and-sync.md` § The Dev variant). The file names stay the same. On launch,
   before anything opens the store, if the old store is in Application Support and the group has none, the app
   **moves** the store, its `-wal` and `-shm`, and the hidden metadatabase beside it into the group, and opens it
   there. The metadatabase's name comes from the store's name, so it keeps working, sync state included. It moves
   rather than copies, so two stores can never drift apart. If a move fails partway, the files already moved go
   back, the app opens the old location, and the failure is reported. The next launch tries again.
5. **A shared store gets Galavant's suspension handling, from `CloudSyncKit`.** The engine stops before the
   database suspends and starts again after it resumes. This is the `SEAM-LEDGER.md` row "Suspending a shared
   database around a running sync engine". Bright Lights wanting the same protection is that row's trigger, so the
   controller and its pure plan are lifted into `CloudSyncKit`, and Bright Lights adopts them there. Galavant
   moves onto the package through its own queue.
6. **The extension is a second writer that never runs sync.** It builds a stopped `SyncEngine` and never starts it.
   It waits, for a short bounded time, for its pending change to be written before it completes the request. The
   app restarts its engine when it comes to the foreground with pending changes. All three follow jon-platform
   `persistence-and-sync.md` § Capture into a shared container. The extension holds the app group and the iCloud
   container, not push.
7. **The extension's parts are lifted into packages, as ADR-0007 item 6 already requires.** Reading a location
   from a share (an `MKMapItem` or a vCard) goes to `MapPlacesKit`. Galavant's page side (its preprocessing
   JavaScript and reading the rendered page) goes to `WebExtractorKit`, unless the brief's first section finds a
   better home and records it. The confirm sheet and the add path are Bright Lights' own.

## Consequences

- Three efforts, in order: **map search** (one PR, no store change), **the app-group store** (one PR, no visible
  change, with its own device gate before anything writes from outside the app), and **the share extension**.
- The store move runs once on Jon's and Wendy's devices. Its device gate is the definition of done: after the
  update, every place, list and reaction is still there, and a change still syncs both ways.
- No schema change. `Place` already carries `mapItemIdentifier`, which is what deduplication needs.
- `PRODUCT.md`'s Later line for the share extension now points here.

## Amendment 1 — share an event (proposed 2027-01-02)

*Summary: a web page shared from Safari can be added as an event. Jon checks the title, venue and dates in the app, and
it lands as kept. This replaces "Listings still come in only through Capture".*

### Context

Jon, 2027-01-02, looking at an exhibition at a museum we don't follow: "if I run across an event like this, what are my
options/odds of being able to just hand it to the app and say 'create an event'". There were none. The share sheet adds
places, and Capture reads only pages reached from a source or a list.

### Decision

1. **A shared web page is a place or an event.** The confirm sheet has the choice. Apple Maps places and contact cards
   are places only.
2. **The extension hands the page over; the app reads it.** Safari gives the extension the rendered page, so nothing is
   fetched. The extension saves it in the app group and says to open Bright Lights. The app reads it and asks Jon to
   check it. The model key and the model call stay out of the extension. The saved page stays on that device and is
   never synced.
3. **One reading for one page:** the page's event metadata, else a model over its visible text, for title, venue, dates
   and ticket link. What's missing is left blank for Jon. Nothing is added without his tap, and every field can be
   typed by hand.
4. **An added event is kept.** It skips Events to Review.
5. **Its venue is a source.** The venue named on the sheet is an existing source, or a new **shared** one: manual,
   never in Rounds, never captured on its own. Sharing an event doesn't follow the venue; the source registry does.
6. **The Mac mini has no part in it** for now. It could later read bare links, or recheck a shared run for an extension.

### Not now

Bare links from apps that give no page, photos of posters, and text. A site that refuses the app's fetch would still be
a page Jon opens himself.

### Consequences

- No schema change. The registry version is bumped so an older build can't retire a shared source (ADR-0009 point 5).
- Two dispatches ([share-an-event](../efforts/share-an-event.md)): the reading first, tried on real pages, then the
  share flow.
