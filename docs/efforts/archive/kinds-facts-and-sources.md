# Effort — Kinds, facts and sources put right

Status: Ready
Summary: Three bugs. The 113 places the FoodNYC import saved as Other get their real kind, after you look over the list in Settings. A place's price, status and booking link always show their own source, even when two devices edit the place at once. Merging a duplicate source keeps its start page and capture pages. No schema change.

Takes `docs/bugs.md` **chat-kind-repair**, **facts-sync-mixed** and the start-page half of
**source-merge-loses-reactions**. jon-platform's `sync-updates-first` fixes the other half, and its Bright Lights PR
deletes that line.

**Implements:** [ADR-0018 Amendment 2](../../decisions/0018-chat-refreshes-places.md) (D2) and jon-platform
`docs/ios/persistence-and-sync.md` law 3 (D3). One dispatch, one PR. Every fixture is invented.

- [ ] Dispatch 1 — D1 to D3

## What the data shows (the mini's Production snapshot, 2026-12-26)

- 116 of 365 places are Other. 113 were created on 2026-12-15 and never edited since; 111 are on the FoodNYC list. All
  113 have an Apple Maps identity.
- No place has a dossier yet, so nothing is mixed today.
- No source is duplicated today. Two have a start page and one has capture pages.
- Apple Maps answers a lookup by identifier with a category, in about 0.2 s (tried on the mini with three landmarks).

## Decisions

### D1 — chat-kind-repair

1. **Settings → About and debug → Debug → "Places saved as Other"**, beside Place facts, on every platform. It opens a
   screen that looks up each place whose kind is Other and that has a `mapItemIdentifier`.
2. **The lookup is a dependency**, `PlaceCategoryClient`, shaped like `PlaceTimeZoneClient`: an identifier in, the raw
   category or nil out, and it throws when the lookup fails. Live, it's `MKMapItem.Identifier(rawValue:)`, then
   `MKMapItemRequest(mapItemIdentifier:).mapItem`. The category becomes a kind through the existing
   `PlaceKind(pointOfInterestCategory:)`.
3. **One at a time, at `ListMatching`'s pace:** 1.5 s apart, and one retry after 30 s when Apple throttles. Share its
   constants and its throttle check. The screen shows "Looking up 12 of 113". Leaving it stops the lookups.
4. **The list** has a section per new kind, each row with its name, address and a toggle. A row starts on when
   `createdAt == updatedAt`. Otherwise it starts off and says "Edited since it was added", because an Other chosen by
   hand looks like that. A place Apple also calls Other isn't listed; one line counts them. Failed lookups get a count
   and **Try again**, which repeats only those.
5. **"Change N places"** is enabled once lookups stop. It's one write that reads each place again and changes `kind`
   and `updatedAt` only if it's still Other. Then the screen says how many changed.
6. **Nothing else changes.** Food, drink and coffee places then join the hours queue, which still reads at most 25 a night.

### D2 — facts-sync-mixed

1. **The stored `dossier` JSON also carries the values its sources describe:** status, price and booking link, in one
   optional `values` object. The three columns are still written. `version` stays 1.
2. **`values` exists only in the JSON.** `PlaceFacts` and `PlaceDossier` don't gain a second copy of a value. One function
   turns facts into the stored JSON, and one turns the stored columns into facts. `Place.facts`, `setFacts`, `removeFact` and
   `PlaceRefreshOperations.BeforePlace.facts` all use them; `BeforePlace` has its own version today.
3. **Reading, for each of the three:** no source reads as unknown, as now. Otherwise take the value from `values`, and
   fall back to the column when `values` doesn't have it (an older build wrote the row).
4. **Decode `values` leniently.** Status is read as a plain string and then mapped, so a status this build doesn't know
   reads as unknown and doesn't empty the whole dossier.
5. **Walk-in only wins over a booking rule.** When a row holds both, the facts have no booking rule. The rule keeps its
   own column, because it already carries its source.

### D3 — source-merge-loses-reactions, the start-page half

1. **`SourceRegistry.converge` fills the survivor's gaps** from the duplicates, oldest first, before it deletes them:
   - the start page, when the survivor has none;
   - capture pages, the survivor's first, then any others through `CapturePage.adding`;
   - the flag, its date and note together, when the survivor isn't flagged.
   Check history isn't merged; the next pass writes it.
2. **`converge` returns the survivor as saved, and `update` uses that.** `update` writes `startPageURL` from the row it's
   given, so the old copy would erase the page just filled in.
3. **A new registry source gets a derived ID**, from the household and registry ID, as `PlaceFacet.seededID` does it. Two
   devices that add the same source then write one record. Existing rows keep their IDs and still match by registry ID.

## Tests

- **Kinds:** which places are looked up; the starting toggles; a category that maps to Other isn't listed; a throttled
  lookup retries once, on a test clock; Try again repeats only failures; a place whose kind changed while the screen was
  open keeps it; a row turned off isn't changed.
- **Facts:** a row with one device's columns and another's `dossier` shows the dossier's value with its own quote, for each
  of the three; a dossier without `values` reads as today; an unknown status leaves the ratings readable; a row with both
  Walk-in only and a rule has no rule; Undo after a refresh still restores all three.
- **Sources:** `convergingADuplicateSourceKeepsJonsSourceFixes` from the
  [2026-12-24 bug hunt](../../reviews/2026-12-24-bug-hunt.md), seen failing first; the survivor's own start page wins; pages
  join without repeats; the flag moves with its note; two databases with the same household give a new source the same ID.
  Leave the hunt's `…OnTheOtherDevices` tests to jon-platform's PR.

**Known limit, not a bug to fix here:** when two devices change one place's facts before syncing, the later dossier wins
whole, so the earlier ratings and looked-up dates are lost. ADR-0018 Amendment 2 says why.

**Out of scope:** `StayCalendarSuggestions` and the sync test helpers, which jon-platform's `sync-updates-first` changes.

**Done when:** the tests pass, `scripts/verify` is green, and closeout (ADR-0005 D16).

## Device pass (Jon)

**kinds-facts-and-sources:** (risk) TestFlight, iPad. Settings → About and debug → Places saved as Other → wait about
three minutes → the list is mostly Food → turn off any that look wrong → Change → Places → Food shows about 100 more
places, on Wendy's phone too.
