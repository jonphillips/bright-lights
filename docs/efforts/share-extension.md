# Effort — Places from the share sheet

**Status:** Designed · **Summary:** A share extension adds a place from an Apple Maps share, a contact card or a
web page, through the map's add path, so a place we already have is found rather than added twice. It writes the
app-group store as a second writer that never runs sync. Galavant's share target, with its location and page parts
lifted into `MapPlacesKit` and `WebExtractorKit`. Listings still come in only through Capture. No schema change.

**Implements:** [ADR-0016](../decisions/0016-map-search-and-the-share-sheet.md) D2, D3, D6 and D7. Galavant
ADR-0020, and jon-platform `persistence-and-sync.md` § Capture into a shared container. Branch
`effort/share-extension`, plus a jon-platform package PR first.

**Ready when:** [app-group-store](archive/app-group-store.md) has passed its device gate. The extension writes the store
in the app group, so it can't start before that store is proven on real devices.

## The work

### A — Lift the extension's parts (jon-platform PR)

- **Location from a share → `MapPlacesKit`.** Take Galavant's `GalavantShare/CaptureExtraction.swift`
  `location(from:)`, `mapItemLocation`, `sharedLocation(from:)` and `sharedLocation(fromVCard:)`, and lift them as
  a function from `[NSItemProvider]` to a `MapPlace` candidate. Test it with an archived `MKMapItem` and a vCard
  fixture.
- **The page side → `WebExtractorKit`.** Galavant's `ExtensionPreProcessing.js` and reading its result (the
  rendered page's HTML and URL), with a fetch fallback for a bare URL. If `WebExtractorKit` is the wrong home, say
  where it went and why in the PR.
- Add `SEAM-LEDGER.md` rows for anything lifted, or update the existing ones. Galavant's move onto the package is
  queued in Galavant.

### B — The extension target

- `BrightLightsShare`, an iOS share extension in `project.yml`, named and identified as Galavant's is, with a
  `.share` bundle ID suffix per configuration. Its entitlements are the app group and the iCloud container, and
  no push.
- Activation is Galavant ADR-0020's predicate: a web URL, a vCard or an Apple Maps map item.
- The bootstrap is the app's own except that the engine is stopped (Galavant's
  `bootstrapDatabaseForShareExtension`), done once per process.

### C — From a share to a place

- **An Apple Maps place or a vCard:** A's function gives the candidate. Resolve it to an Apple Maps item when it has
  no identifier, the way the map does.
- **A web page:** read the name and address from the page's structured data (`schema.org` Restaurant,
  LocalBusiness or Place), then Open Graph, then the title. Then match it against Apple Maps with the logic list
  import already uses (ADR-0011, the "printed place" match). If nothing matches, the sheet shows the Apple Maps
  search with the page's name filled in, as list import's **Search Maps** does.
- **Then the map's add path:** `PlaceMapAction.resolve` against the household's places. **Already ours:** the sheet
  says "Already in Places", with its standing, and **Done**. **New:** the sheet shows the name (editable), the kind
  and the standing (To try by default), and **Add** saves it through `PlaceOperations.add`, as the map does. The
  shared URL isn't saved as the website.
- The sheet's layout follows jon-platform `ui-and-platforms.md` § Controls. Mine Galavant's `CaptureConfirmView`
  for its states (loading, matched, unmatched, error) but not its fields.

### D — Getting the write to CloudKit

- After `database.write` returns, wait for the pending change to be written (a bounded poll, about 2 seconds) before
  `completeRequest` (`persistence-and-sync.md` § The stopped engine is necessary but not sufficient).
- In the app: when the scene becomes active, the engine is running and there are pending changes, stop and start
  the engine so they're sent (§ …and a persisted pending row still won't upload). Gate it on the count, so it runs
  only after a share.

## Tests

- A's extraction, from fixtures.
- Reading a page: structured data first, then Open Graph, then the title, on invented HTML fixtures.
- Already ours or new: a shared candidate with the identifier of a saved place gives "Already in Places".
- The foreground drain runs only when the pending count is above zero (a pure decision).
- Every place, page and address in tests is invented: the repo is public.

## Not in this effort

- Listings from a shared page (ADR-0016 D3: still deferred).
- Opening the app from the extension.
- Pictures from the shared page (ADR-0012's website pictures can find them later from the place's website).

## Done when

- A has merged in jon-platform, and B to D are built on it.
- The tests above pass, the build is green through `quiet-run`, and SwiftLint is clean.
- No simulator driving and no screenshots. A share reaching the other device is the device gate's.

## Device gate (Jon)

On TestFlight:
1. On the iPhone, in Apple Maps, share a restaurant we don't have to Bright Lights. Add it. Within a minute or two
   of opening Bright Lights, it's on the iPad's map.
2. Share one we already have. The sheet says it's already in Places, and nothing is added.
3. In Safari, share a restaurant's own page, then an article about one place. Each finds the place, or offers the
   search with the name filled in.
4. Share a contact card with an address. It's added at that address.
5. Share with Bright Lights in the background, not quit. Bring it forward: the place syncs to the other device.
