# Effort — On several lists

**Status:** Ready · **Summary:** The first card in the Lists gallery is **On several lists**: the places on two or
more of our lists, the most lists first, then by where they sit on each. It opens the screen a list opens, with
the score, Not yet, Open and map mode, and each row says "On 3 lists: NYT 100 · #14, Michelin · ★, FoodNYC · 6×".
No schema change, no model.

**Implements:** [ADR-0011 Amendment 6](../../decisions/0011-place-lists.md#amendment-6--on-several-lists-proposed-2026-12-19).
Branch `effort/several-lists`. One PR.
**Model:** `PlaceListMembershipProjection` and `PlaceListMembership.badgeText`
(`BrightLightsPlaces/IncomingPlaces.swift`), `PlaceListScore`, `PlaceListSurvivors` and `NameOrder`
(`BrightLightsSchema`), `ListsView`'s `galleryContent`, `listGalleryCard` and `lensShelfDestination`, and the scoped
`PlaceListDetailView(list: nil, scopedPlaces:scopedTitle:scopedScore:)` a lens shelf already opens
(`BrightLights/ListsView.swift`), `ListsRoute` (`BrightLights/AppRouter.swift`), and `seedDossierUITestData`
(`BrightLights/BrightLightsApp.swift`), which already puts one place on several lists. For the chat:
`placeOutput` and `PlaceOutputContext` (`BrightLightsMCP/Sources/BrightLightsMCPServer/BrightLightsMCPServer.swift`).

## Why

Jon, 2026-12-02, quoted in the amendment: a grand tally across lists. Four lists are in now.

## Decisions pinned in this plan

1. **The projection, `PlaceListTally`,** pure, in `BrightLightsPlaces`:
   `PlaceListTally.make(lists: [PlaceList], entries: [PlaceListEntry], places: [Place]) -> [PlaceListTally.Row]`,
   where `Row` is `Identifiable` (by place ID) with `place: Place`, `memberships: [PlaceListMembership]` and
   `share: Double?`.
   - Memberships come from `PlaceListMembershipProjection.make(lists:entries:)`, so entries that have left and
     sync duplicates are already handled. A place counts when it has two or more memberships and is in `places`.
   - A list's length (D3) is `max(current entries on it, highest current rank on it)`, over the survivor's current
     entries (`PlaceListSurvivors.entriesBySurvivor`, `leftOn == nil`).
   - `share` is the mean of `rank / length` over memberships whose list has `coverage == nil` and whose `rank` is
     set. With none, it's `nil`.
   - Order (D2): membership count, descending. Then a non-nil `share` before `nil`, and a smaller share first. Then
     `NameOrder.areInIncreasingOrder` on the place's name, then place ID.
   - `Row.line`: `"On \(n) lists: "` plus each membership's `badgeText`, joined with ", ", in the projection's
     order (lists' order).
2. **The route.** `ListsRoute` gains `case severalLists`. `ListsView` opens it with the scoped
   `PlaceListDetailView`: `scopedPlaces` the rows' places in tally order, `scopedTitle` "On several lists",
   `scopedScore` `PlaceListScore(places:)` over them.
3. **The row line.** `PlaceDetailRow` gains `listsLine: String?`, default `nil`. The scoped detail takes it from a
   new optional `scopedLines: [Place.ID: String]`, which only the tally passes, so a lens shelf's rows are
   unchanged. `PlaceListRow` shows it under the name in the caption style, up to two lines, before the verdict.
   The leading rank column stays empty for these rows.
4. **The card.** `galleryContent`'s Lists section puts it first in the grid when `PlaceListTally.make` returns any
   row: the `GalleryMosaic` of its places, `PlaceScoreRing` of its score, the title "On several lists", and
   "\(been) of \(total)" as a list card's summary. It has no context menu. Its accessibility identifier is
   `several-lists-card`. With no rows, there's no card and nothing else changes.
5. **The chat** (ADR-0014 Amendment 1 D2 promised it once the tally exists). `find_places`' `PlaceOutput` gains
   `several_lists: Int?`, the place's 1-based position in `PlaceListTally.make` over the household's lists, entries
   and places, `nil` when it's on fewer than two. The tool's description adds one sentence: "`several_lists` is the
   place's position among places on two or more of our lists, most lists first."

## Tests

- `PlaceListTally`, in `BrightLightsPlacesTests`, with every list and place invented: a place on one list is left
  out; three lists come before two; at the same count, #5 of 38 comes before #14 of 100; a ranked place comes
  before one on unranked lists only; a crowd entry adds no share; a list's length uses its highest rank when that's
  larger than its entry count; an entry that has left doesn't count; two sync-duplicate lists count once; ties fall
  to filing order (The Four Horsemen under F); `line` reads "On 3 lists: …" in lists' order.
- A UI test in `NavigationAndReviewUITests`, on the dossier seed: Lists → `several-lists-card` is the first
  card → tap → the screen's title is "On several lists" and The Fable Room's row reads "On 2 lists: …".
  `testOneGalleryTapOpensOnlyTheSelectedList` still passes.
- In `BrightLightsMCPTests`: a place on two lists returns `several_lists: 1`, and a place on one returns none.

## Done when

The tests pass, `scripts/check-drift.sh` passes, and closeout (ADR-0005 D16) appends the device gate below.

## Device gate (Jon)

TestFlight, iPad → Lists → On several lists is the first card. Open it → the places at the top are on the most
lists, and each row names them with ranks and ratings. Not yet → only places you haven't tried. Map → the same
places. Tell the architect whether the order looks right, and whether any place is missing that you know is on two
lists (it may be two places that need **Same place as…**). After the next install on Phillips-Mini, ask the chat
"which places on several of our lists haven't we tried?" → it names the same places at the top.
