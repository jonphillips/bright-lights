# Effort — Stays in view while screening

**Status:** Ready · **Summary:** Events to Review, the Capture list and a source's screen get a ribbon naming the
stay we're in and the next ones ("Here now · Jan 8–15 · Next · Feb 5–12 · Mar 12–19?"), and each listing being
screened says "Jan 8–15 stay" or "Away". One pure function in the library decides both, and What's on moves onto
it. No schema change, no model.

**Implements:** [ADR-0008 Amendment 1](../../decisions/0008-the-stay-plan.md#amendment-1--the-next-stays-where-jon-screens-proposed-2026-12-16).
Branch `effort/stays-in-view`.
**Model:** `WhatsOnProjection` (`BrightLightsSchema/WhatsOnProjection.swift`: `currentStay`, `endDate`, `stayTitle`),
`StayRules.departureDate`, `ScreenList` (`BrightLights/ScreenList.swift`), `NewScreen` (`BrightLights/AppContainer.swift`),
`RoundsList` (`BrightLights/RoundsList.swift`).

## Why

Jon, 2026-12-16, quoted in the amendment. Today only What's on knows about stays. Its stay arithmetic is private
(`WhatsOnProjection.endDate`, `stayTitle`), and `stayTitle` prints a stay that crosses a month as "Jan 29–3".

## Decisions pinned in this plan

1. **`StayWindows`, pure, in `BrightLightsSchema`**, taking a `Calendar` it sets to America/New_York as
   `WhatsOnProjection` does:
   - `lastDay(of:calendar:) -> Date`: `WhatsOnProjection.endDate` moved here (start of the departure day; an open
     departure is arrival + 7 days). `WhatsOnProjection` calls it.
   - `placement(of date: Date, in stays: [Stay], calendar:) -> StayPlacement`, where `StayPlacement` is an enum:
     `.inStay(Stay)` when the date's New York day is from arrival through `lastDay`, inclusive; `.away` when it's
     inside no stay but on or before the latest `lastDay` of all stays; `.unplanned` after that, or when there are no
     stays. Overlapping stays can't exist (`StayRules.validate`), but if two match, the earlier arrival wins.
   - `ribbon(stays:now:calendar:) -> StayRibbon`, a struct: `current: Stay?` (as `WhatsOnProjection.currentStay`),
     and `upcoming: [Stay]`, up to 3 stays arriving after today and no more than 120 days after it, by arrival.
   - `title(_ stay:calendar:) -> String`: "Jan 8–15"; across a month, "Jan 29–Feb 3"; a tentative departure adds
     "?" ("Mar 12–19?"); an open one reads "Mar 12 →". `WhatsOnProjection`'s stay groups use it too, so Coming up
     gains the month fix, the "?" and the arrow. Its week groups keep their own titles.
2. **The ribbon, `StayRibbon` view**, one line at `.subheadline`, wrapping to two at most:
   - With a current stay: "**Here now** · Jan 8–15", the label in the accent color, then " · Next · " and the
     upcoming titles joined with " · ", when there are any.
   - Without: "**Next** · Feb 5–12 · Mar 12–19?".
   - With neither: "No stay planned", secondary, and an **Add a stay** button.
   - The household's stays, from `@FetchAll(Stay.order(by: \.arrivesOn))`.
3. **Where it goes.**
   - **Events to Review:** a `.safeAreaInset(edge: .top)` on `NewScreen`'s list, on `.bar`, shown when the list is
     empty too. Tapping it, or Add a stay, sets `router.selection = .stays`.
   - **The Capture list:** the first row of `RoundsList`, above Ready to review, with the same tap.
   - **A source's screen (`ScreenList`):** a second line in the existing top inset, under the source's name. Not
     tappable here: leaving mid-screen would drop the selections.
4. **The row tag.** In `ScreenList.listingSelectionLabel`, after the metadata line, the listing's `startsAt`
   placement: `.inStay(stay)` shows "\(title) stay" as a small capsule in the accent color; `.away` shows "Away" in
   secondary; `.unplanned` shows nothing. VoiceOver reads "In the Jan 8–15 stay" or "Away".

## Tests

`StayWindowsTests`, with invented stays:
- `title`: same month, across a month, tentative, open.
- `placement`: a stay's first and last day are inside; the day after an open stay's seventh day is not; a listing
  at 11:30 PM New York (the next day in UTC) lands on its New York day; between two stays is `.away`; after the
  last is `.unplanned`; no stays is `.unplanned`.
- `ribbon`: a current stay and three more; a fourth upcoming one left out; one arriving 121 days out left out; none.
- `WhatsOnProjectionTests` still pass, with stay titles updated to the new form.

## Done when

The tests pass, `scripts/check-drift.sh` passes, and closeout (ADR-0005 D16) appends the device gate below.

## Device gate (Jon)

TestFlight, iPad:
1. Events to Review: the ribbon names the next stays. Tap it and Stays opens.
2. Open a source with new listings: the ribbon is under its name, and each row says "… stay" or "Away" correctly
   against your real stays.
3. Capture: the ribbon is the list's first row.
4. Coming up: a stay's title reads as on the ribbon.
