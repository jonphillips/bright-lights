# Effort — One review, and a round that walks

**Status:** Ready · **Summary:** Events to Review becomes one screen of every new listing, across sources, in
sections by stay, each row naming its source, with one Done. In Capture, Next walks Needs you in order and skips
what this round already opened, Review no longer stands in front of Next, Done becomes Mark checked in the source's
menu, the iPad's empty page is a summary rather than a second copy of the list, and healthy rows say nothing. No
schema change, no model change.

**Implements:** [ADR-0006 Amendment 1](../../decisions/0006-screening-and-the-taste-record.md#amendment-1--one-review-across-sources-proposed-2026-12-19)
and [ADR-0005 Amendment 6](../../decisions/0005-rounds-and-browser-capture.md#amendment-6--next-look-next-proposed-2026-12-19).
Branch `effort/one-review`. One PR.
**Model:** `NewProjection` and `NewSourceGroup` (`BrightLightsSchema/NewProjection.swift`), `StayWindows`
(`BrightLightsSchema/StayWindows.swift`), `TasteCounts.sorted` and `TastePrompt.batches` (`BrightLightsTaste`),
`RoundsProjection` (`BrightLightsChecking/RoundsProjection.swift`), `SourceStatus` and `SourceFacts.line`
(`BrightLightsChecking`), `ScreenList` (`BrightLights/ScreenList.swift`), `NewScreen` and the `.new` stack
(`BrightLights/AppContainer.swift`), `AppRouter.newPath`, `selectSource` and `inspectorPresented`
(`BrightLights/AppRouter.swift`), `BrowserModel.open(_:)` and `markChecked(_:)`, `CaptureScreen`'s
`captureAccessory`, `captureSteps`, `captureStatus` and `sourceActionItems`, and `RoundsList`, `SourceRoundRow` and
`SourceStatusDetails` (`BrightLights/RoundsList.swift`).

## Why

Jon, 2026-12-19, quoted in both amendments: review events rather than places, and make a round Next → Next → Next.
He settled that everything new is reviewed (not only listings in a stay), and that Next stays manual.

## Decisions pinned in this plan

### Events to Review: one screen

1. **`ReviewProjection`,** pure, in `BrightLightsSchema` beside `NewProjection`:
   `ReviewProjection.make(groups: [NewSourceGroup], stays: [Stay], calendar: Calendar) -> [ReviewSection]`.
   - `ReviewRow: Identifiable, Sendable` has `listing: Listing` and `source: Source`. Its ID is the listing's.
   - `ReviewSection: Identifiable, Sendable` has `id: Kind` (`enum Kind: Hashable { case stay(Stay.ID), notDuringAStay }`),
     `title: String` and `rows: [ReviewRow]`.
   - Placement is `StayWindows.placement(of: listing.startsAt, in: stays, calendar:)`. `.inStay(stay)` goes to that
     stay's section, titled `StayWindows.title(stay, calendar:)`. `.away` and `.unplanned` go to **Not during a
     stay**.
   - Stay sections come in `StayWindows`' stay order, and Not during a stay comes last. An empty section is left out.
     Rows in a section come in date order, then listing ID.
2. **Sorting across sources.** `TasteCounts.sorted` gains the form
   `sorted(_:sourceRegistryID: (Listing) -> String, likelyFirst:verdicts:artistKeys:titleArtistKeys:)`. The
   existing form calls it with a constant closure, so its callers and tests don't change.
3. **`ScreenList` takes what it screens as an enum,** not a single source:
   `enum ScreenContent { case source(Source, [Listing]); case everything([ReviewSection]) }`, with
   `householdID` read from the first row's source.
   - `.source` is today's screen, unchanged: header with Back, the source's name and the sort menu, the ribbon, each
     row's stay tag, and the event-page button where it was shown before.
   - `.everything` shows a `Section` per `ReviewSection`, its title as the header, rows sorted within it by the
     sort mode. Each row's date line starts with its source's name ("Union Hall · Fri, Jan 9, 7:00 PM · Main room").
     Rows have no stay tag, since the section says it. The event-page button is on. The header row reads "M to
     review" with the sort menu, then the ribbon.
   - Taste evidence, `eventPageURL`'s fallback and the artist line use each row's own source.
   - Suggestions: rows are grouped by source and each group goes through `TastePrompt.batches` with its own source,
     as today. The cache is unchanged.
   - Done's title, rule and write are unchanged (`Reaction.screen(kept:cleared:…)`), over every row on the screen.
4. **`NewScreen`** shows `ScreenList(.everything(…))` directly, built from `ReviewProjection` over its
   `NewProjection.groups`. With no rows it shows today's "Nothing new". It keeps its navigation title and the
   Taste notes toolbar button, and drops its own ribbon inset, since `ScreenList` draws one. The `[Source.ID]` path
   goes: `AppRouter.newPath`, its reset in `selection`'s setter, and `NavigationStack(path:)` for `.new` (a plain
   `NavigationStack`, still holding the Taste notes push).

### Capture: the round

5. **`RoundsProjection.next(after current: Source.ID?, opened: Set<Source.ID>) -> Source?`** returns the first
   source in `due + notReadingAutomatically`, in that order, that is neither `current` nor in `opened`. The old
   `next(after:)` goes. `NextStep` and `nextStep(isReading:unscreenedCount:sourceIsChecked:)` go too: nothing
   chooses a prominent step any more.
6. **The round's memory,** in `BrowserModel`: `private(set) var roundOpened: Set<Source.ID>`. `open(_:)` inserts
   the source. `startRound()` empties it. It isn't stored or synced.
7. **The bar with a source open,** in order:
   - **Capture** or **MultiCapture**, as today, never prominent.
   - **Review N**, only when the open source has N > 0 new listings. Not prominent. It opens that source's screen
     as today.
   - **Next**, always `.borderedProminent` when nothing is reading. Label "Next: \(name)" where it fits, else
     "Next", else the icon (today's `ViewThatFits` ladder). With no next source, it reads **Round done** and is
     disabled. `.keyboardShortcut(.rightArrow, modifiers: [.command, .option])`. Identifier `capture-next`.
   - **The source's menu** (`ellipsis.circle`, replacing the gear), holding, in order: **Mark checked**
     (`model.markChecked`, manual sources that aren't up to date), **Import list** or **Update list** and their
     items, **Use as start page**, **Flag…** or **Unflag**, and **Source settings…** (today's gear sheet).
   - The Done step goes from the bar.
8. **The bar with nothing open:** **Import list** (as today, when a page is open that isn't a source's) and one
   button, **Start round · N**, with N the Needs you count, prominent. It calls `startRound()` and opens
   `next(after: nil, opened: [])`. With Needs you empty, it reads **Nothing needs you**, disabled. Identifier
   `capture-start-round`. The status line, when there's no report or other message, reads
   "N sources need you · M events to review" (either half left out when 0; "Nothing needs you" when both are 0).
9. **The empty page.** When `router.isRegularWidth && router.inspectorPresented`, `WebBrowserView`'s `home` shows
   `CaptureSummary`: the `StayRibbonView`, the line from 8, **Start round · N** (the same action) and **Review M**,
   which sets `router.selection = .new` (hidden when M is 0). Identifier `capture-summary`. Otherwise `home` shows
   `RoundsList`, as today.
10. **`RoundsList`:**
    - Ready to review becomes one row at the top, after the ribbon: "M events to review" with a chevron, opening
      Events to Review (`router.selection = .new`). Identifier `capture-review-all`. Hidden when M is 0.
    - Its sources go back to their own sections: Needs you, Up to date and the mini's no longer filter out
      `readyIDs`. The "N to review" pill and `onReview` go.
    - A row whose status is `SourceStatus.reading` has no status line, only its facts. `SourceStatusDetails` gains
      `quietWhenReading: Bool`, `true` from `RoundsList` and `false` from Settings → Sources.
11. **`SourceFacts.line`** leaves out the stay part when its count is 0, on both screens.

## Tests

- `ReviewProjection`, in `BrightLightsSchemaTests`, with invented sources and stays: two stays and listings in
  each come in stay order; a listing between stays and one after the last both land in Not during a stay, which is
  last; a listing on a stay's last day is in that stay; an empty stay has no section; rows carry their source; a
  tentative stay's title ends in "?".
- `TasteCounts.sorted` with a per-listing registry ID: two sources' listings sort by each one's own source rate,
  and the constant form gives the same order as before.
- `RoundsProjection.next(after:opened:)`, replacing the `next(after:)` expectations in
  `RoundsAndBrowserCaptureTests` and `SourceStatusTests`: with A, B and C due and none checked, A → B → C, then
  `nil`; a source opened from the list mid-round is skipped; a failing automated source comes after the manual ones;
  a source checked mid-round leaves the list. The `nextStep` expectations go.
- `SourceFacts.line`: no "0 in" with no listings in the stay; "3 in Jan 3–8?" with three.
- `Reaction.screen` with kept and cleared IDs from two sources: both get reactions and taste records under their
  own source.
- UI tests in `NavigationAndReviewUITests`, on the existing seeds plus invented sources as needed:
  - `testCaptureReadyToReviewRowOpensScreening` becomes: Capture → `capture-review-all` → Events to Review shows
    two sources' listings on one screen, each naming its source → select one → Done → "Nothing new".
  - A new test: with three due manual sources, Capture → `capture-start-round` opens the first → `capture-next`
    opens the second → the third → `capture-next` reads Round done.
  - `testCaptureCurrentSourceActionsOpenSettings` opens settings through the source's menu.
  - `testCaptureAndSettingsDescribeEverySource` still passes, with a reading source's row in Capture showing no
    status line and its Settings row showing one.

## Done when

The tests pass, `scripts/check-drift.sh` passes, and closeout (ADR-0005 D16) appends the device gate below.

## Device gate (Jon)

**one-review (feel):** TestFlight, iPad, panel open, no page → the empty page is a summary with Start round and
Review, not a second list, and the mini's rows show only their facts. Start round → each Needs you source opens once
in order with Next (or ⌥⌘→ on the keyboard) → Round done. Review → Events to Review is one screen in stay sections,
each row naming its source → keep a few → Done → it's empty and the badge is gone. Tell the architect whether the
stay sections help and whether anything on the bar is missed.
