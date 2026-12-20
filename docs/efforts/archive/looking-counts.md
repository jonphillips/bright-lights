# Effort — Looking counts

**Status:** Ready · **Summary:** In a Capture round, leaving a manual source with Next or Round done marks it
checked, and Round done becomes a button. Capture always reads the page on screen, with MultiCapture as its own step
beside it, and the source's menu can add the page to MultiCapture. A model row that names only artists keeps them as
its title, so Oh My Rockness's list pages capture, and a capture that finds nothing says why. No schema change.

**Implements:** [ADR-0005 Amendment 7](../../decisions/0005-rounds-and-browser-capture.md#amendment-7--looking-counts-proposed-2026-12-20).
Branch `effort/looking-counts`. One PR.
**Model:** `ExtractionEngine.modelListing(from:sourceURL:source:)` and the model's `system` instructions
(`BrightLightsExtraction/ExtractionEngine.swift`), `RoundsProjection` (`BrightLightsChecking/RoundsProjection.swift`),
`BrowserModel.markChecked(_:)` (`BrightLights/BrowserModel.swift`), and `CaptureScreen`'s `captureSteps`,
`captureStatus`, `startRound`, `selectSource` and `capturePage(for:source:)` (`BrightLights/CaptureScreen.swift`).
`CapturePage.adding(_:to:)` and `sourceFixes.updateCapturePages(_:for:)` already do the add.

## Why

Jon's round on 2026-12-20, quoted in the amendment: he couldn't capture the page on screen on a MultiCapture
source, Oh My Rockness's Popular page captured nothing, and the sources he looked at and passed still read "Due".

## Decisions pinned in this plan

### Artists as a title

1. **`modelListing`:** when `string(row["title"])` is nil and `row["performers"]` holds at least one non-empty
   string after trimming, the title is those strings joined with ", ", in order. Only a row with neither is
   `.dropped(.missingTitle)`. Identity is unchanged (`eventURL ?? ticketURL`), so a listing captured before keeps
   its row.
2. **The instructions** gain one sentence after "Only return facts present in the page; …": "When a listing names
   only its artists, as a music calendar's rows do, put them in performers in the page's order and use them, joined
   with ', ', as the title."
2a. **`ExtractionEngine.modelExtractionVersion` goes to "3"**, since 1 and 2 change the prompt and model-row parsing
   (its comment: "Bump when the prompt, output schema, or model-row parsing changes"). So the mini reads unchanged
   automated pages again.

### The round

3. **`RoundsProjection.marksWhenLeft(_ source: Source) -> Bool`**, pure: true when `source.mode == .manual` and
   `due` contains it. An automated source in `notReadingAutomatically` is false.
4. **`BrowserModel.markChecked(_:note:)`** takes the note, defaulting to "Marked checked". The source menu's Mark
   checked keeps the default.
5. **Next:** before `selectSource(next)`, if the open source passes `marksWhenLeft`, call
   `model.markChecked(current, note: "Looked in a round")`. Read the source from the live `sources` row, as
   `captureAccessory` does.
6. **Round done:** with a source open and `next == nil`, the step reads **Round done**
   (`checkmark.circle`), prominent, enabled unless something is reading. Tapping it marks the open source by the
   rule in 5 and sets `roundFinished = true` on `BrowserModel` (in memory). While `roundFinished`, the step shows
   **Round done** disabled and the status line, when nothing else is showing, reads "Round done". `startRound()`
   and opening a source from the list or Sources clear it. Identifier `capture-next` stays on the step.

### The bar

7. **Capture is always there.** With a source open, the bar's first step is **Capture** (`plus.circle`, label
   "Capture this page", identifier `capture-page`), running `model.capture(page:sources:)` with no
   `assignedSource`. The matcher already prefers the open rounds source when the page is on one of its hosts. On a
   host no source registers, the source picker opens with the open source first, so ADR-0005 D4 (capture on an
   unregistered host waits for Jon to assign it) still holds. `capture(page:sources:assignedSource:)` returns early
   when `isReading` or `isWalkingCapture` is true, and sets `isReading` before `currentDOM()`, so a second tap or Round
   done can't start during the DOM read.
   When the source has capture pages, **MultiCapture** (`square.stack.3d.down.right`, label "MultiCapture, N pages",
   identifier `capture-multi`) follows it and runs `model.captureAll(source:)`. Neither is prominent. The
   MultiCapture step's `contextMenu` goes. Both read "Reading…" with `hourglass` while their run is going, and both
   are disabled while either is. In the compact rung of the `ViewThatFits` ladder, both are icon-only.
8. **The status line** for a MultiCapture source with no report says "*Source* · Capture reads this page,
   MultiCapture its N pages". Other wording is unchanged.
9. **The source's menu** gains **Add this page to MultiCapture** (`plus.rectangle.on.rectangle`), after Mark
   checked, when `capturePage(for: page, source: current)` is non-nil and its URL isn't already in the source's list
   (the same canonical comparison `SourceDetailView` uses). It calls
   `sourceFixes.updateCapturePages(CapturePage.adding(…), for: current)` and shows the confirmation the way
   `sourceFixes` already does, in the status line: "Added to *Source* · N pages" ("1 page" when N is 1). It calls
   `model.dismissCaptureWalk()` first, so a finished MultiCapture summary, which outlasts navigation, doesn't cover
   it.

### A capture that finds nothing

10. **`captureStatus`:** when `report.listings.isEmpty`, `report.readByMac` is false and `report.skippedCovered` is
    0, append " · \(first warning)" when `report.warnings` has one. The cached report a repeat capture returns
    keeps its warnings, so a second tap says the same thing.

## Tests

- `ExtractionEngineTests`, with an invented model reply: a row with an empty title and performers ["Band A",
  "Band B"] becomes a listing titled "Band A, Band B" with those performers; a row with an empty title and empty
  performers is dropped and counted in "Dropped 1 model listings with no title"; a titled row is unchanged.
- `RoundsProjection.marksWhenLeft`, in the rounds tests: a due manual source → true; an up-to-date manual source →
  false; a failing automated source → false.
- UI tests in `NavigationAndReviewUITests`, on invented sources:
  - The round test from one-review (three due manual sources) continues: on the third, `capture-next` reads Round
    done and is enabled → tap it → it's disabled → the Capture list shows all three under Up to date.
  - A source with capture pages (the settings fixture's two will do), opened from Capture: `capture-page` and `capture-multi` both exist.

## Done when

The tests pass, verification lines 1 and 2 pass ([verification.md](../../verification.md)), and closeout (ADR-0005
D16) appends the device gate below.

## Device gate (Jon)

**looking-counts:** (risk) TestFlight, iPad. Capture → Start round. On Oh My Rockness → open Popular → Capture →
the shows arrive with their artists as titles, or the status line says why not → the source's menu → Add this page
to MultiCapture → "Added to Oh My Rockness NYC · N pages". On Comedy Cellar → the bar shows Capture and MultiCapture
→ pick a day of the next stay → Capture → that day's shows arrive. Next through the rest without capturing → on the
last, Round done → every manual source you passed reads Up to date.
