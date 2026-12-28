# Effort — Rounds don't wait, and deleting a page doesn't crash

Status: Ready
Summary: Deleting MultiCapture pages no longer crashes or brings a deleted page back. In a round, Next and Round done work while a page is being read, a read keeps going after you leave its page, and coming back doesn't read it again. No schema change.

**Implements:** [ADR-0005 Amendment 8](../../decisions/0005-rounds-and-browser-capture.md), and a crash Jon hit on 2026-12-28
(build 250, iPad). One dispatch, one PR. Do D1 first.

- [ ] Dispatch 1 — D1 and D2

## D1 — Deleting a capture page

**What happens.** `SourceFixesModel.updateCapturePages` saves the **whole list as the screen had it**, in a background task.
SwiftUI takes the row out at the swipe. Delete a second page before the first save has come back, and the second save writes the
first page in again. The list then disagrees with what SwiftUI removed, and UIKit stops the app with "Invalid number of
items in section".

1. **Every change to the list reads it fresh.** One method on `SourceFixesModel` takes the source and a change to its pages
   (`([CapturePage]) -> [CapturePage]`), and in one transaction reads the stored list, applies the change and saves. Delete, rename,
   move and both adds go through it. Delete and rename name the page by its `id`, not its index. `renamingCapturePage` holds
   that `id`.
2. **Delete and move write synchronously** on the main actor, as `PlacePictureControlOperations` does and for its reason: the
   row and the fetch agree within the gesture.
3. **The same swipe elsewhere:** `deleteVisit` (`PlacesView.swift`), `delete(_:)` (`TasteNotesView.swift`) and `removeShelf`
   (`PlaceLensViews.swift`) also remove a row now and save later. Make those writes synchronous too.
4. **Swipes that only ask first** (Delete on a place row, Delete on a label row) lose `role: .destructive` and get
   `.tint(.red)`. The role tells SwiftUI the row is going, and it isn't until the dialog is answered.

## D2 — Reading never holds up a round

**Where:** `BrowserCapture.swift`, `BrowserModel.swift`, and the bar in `CaptureScreen.swift`.

1. **`BrowserCapture` owns the read.** `capture` starts an unstructured task per cache key and keeps it while it runs. A
   second call for the same key awaits the same task. Cancelling a caller doesn't cancel the read. A failed read isn't
   cached, so the next request tries again.
2. **`BrowserModel` tracks reads by page,** keyed by source and URL without its fragment, in place of the one `isReading`
   flag: reading, finished (report and time), or failed. The view asks whether **the page on screen** is being read, and how
   many reads are running. No stored boolean beside that.
3. **Passive capture** skips a page that's being read, or that finished within the last 30 minutes, and shows that result. A
   failed page is read again. Use the injected clock and date. Navigation still cancels the one-second wait before the page
   text is taken: with no text there's nothing to keep.
4. **`report` and `captureError` belong to the page on screen.** On navigation they come from the new page's entry, if it has one.
5. **The bar:** Capture and MultiCapture are disabled while the page on screen is being read; Next and Round done aren't.
   All of them, and Start round, are still disabled during a MultiCapture walk. Capture keeps its "Reading…" title.
6. **Status line:** after Round done with reads running, "Round done · still reading 2 pages" ("1 page"). A read that fails
   off screen shows "*Source* · *reason*" until the next navigation or the next result.
7. **The page picker** (`pendingPage`, a page no source claims) works as today, and its read follows the same rules.

**Out of scope:** making the read itself faster; whether a show's own page should be read; a limit on reads at once.

## What the architect checked (2026-12-28)

In a scratch copy of `main` at e430313, on the iPad simulator, from Capture → Source settings…, with three pages and the save
slowed so the second delete comes first:

- **Two deletes in a row:** crashed in both orders with the save slowed by 2.5 s, at the same UIKit assertion as Jon's report.
  Slowed by 5 s it didn't crash, and a deleted page came back.
- **One delete at a time never crashed:** tap or full swipe, first, middle, last or only page, the page on screen, and with
  another database write landing first. So Jon's crash is most likely this one, but his report can't show that he deleted two.
- **With delete reading fresh by `id` and writing synchronously:** both orders, a full swipe, and deleting all three pages pass.
- D1 items 3 and 4 and all of D2 come from reading the code. They weren't run.

## Tests

- **D1, `BrightLightsTests`:** two deletes made from the same stale `Source` value leave only the third page; a rename and a
  move after a delete, from the same stale value, don't bring the page back.
- **D1, `CaptureAndResponsivenessUITests`:** from the Capture sheet, delete two of three pages one after the other → one is left
  and the app is still running. Add a third page to the seeded settings source, and correct the page counts in the tests that
  use it.
- **D2, package:** two calls for one page make one model call; cancelling the caller still saves the listings; a failure isn't
  cached.
- **D2, `BrightLightsTests`:** leave a page mid-read, come back → no second read, and its result shows; a page is read again after
  30 minutes; a new page's read finishing doesn't end the first's; Next is available mid-read and not during a walk; an
  off-screen failure names its source.

**Done when:** those pass, `scripts/verify` is green, and closeout has run (ADR-0005 D16).

## Device pass

- **rounds-dont-wait:** (risk) TestFlight, iPad. Capture → Upright Citizens Brigade → before Reading… ends, tap a show, then Back → it isn't read from the start, and its count appears. Start round → tap Next while a page says Reading… → the next source opens, and the first one's shows turn up in Events to Review. Source settings → swipe two MultiCapture pages away, one right after the other → both go and stay gone.
