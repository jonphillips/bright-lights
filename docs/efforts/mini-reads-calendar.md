# Effort — The app says the mini reads Union Hall, and says it legibly

**Status:** Dispatched · **Summary:** In the in-app browser, Union Hall's calendar reads as "no listings on this
page" and costs a model call, when the truth is that the mini reads it: the calendar has no times, and only the Mac
follows each show's Eventbrite page ([union-hall-calendar](archive/union-hall-calendar.md)). The capture now says
"the mini reads Union Hall", with no model key or call. The capture status line, where this and Eventbrite's
"skipped: the mini reads Union Hall" appear, moves up from caption size and stops cutting off. No schema change.

**Implements:** [ADR-0005](../decisions/0005-rounds-and-browser-capture.md) (browser capture) after
[ADR-0003 Amendment 2](../decisions/0003-the-mac-checks-the-sources.md#amendment-2--following-an-events-own-page-proposed-2026-12-15).
Branch `effort/mini-reads-calendar`.
**Model:** `BrowserCapture.capture` and `filterCoveredListings` (`BrightLightsChecking/BrowserCapture.swift`), the
covered-venue wording in `CaptureScreen.captureStatus` and `capturePageOutcome`.

## Why

What Jon saw on 2026-12-16, and what the code does:

- `unionhallny.com/calendar` → "Union Hall · no listings on this page". `ExtractionEngine.extract` returns the
  `spacecraftEvents` adapter's event-page links and no listings, by design. But `hasDeterministicRung` is false for
  that page, so the capture also demands a model key and reports a model call it never made.
- Eventbrite → "… skipped: the mini reads Union Hall", in a one-line `.caption` status that truncates the venue
  names first.

## The work

1. **A calendar the Mac follows needs no model.** `hasDeterministicRung` is true for a page the `spacecraftEvents`
   adapter reads (it has cards), so the capture needs no key and reports `modelCalls: 0`.
2. **The report says the mini reads it.** `BrowserCaptureReport` gains `readByMac: Bool`, true when the extraction
   returned event-page links and no listings. Nothing is written, and the source's check fields are untouched.
3. **The words.** The status line reads "Union Hall · the mini reads this calendar". In a MultiCapture walk, such a
   page is a success, "✓ the mini reads this calendar" (a `CapturePageOutcome` case), not "✗ No listings on this
   page".
4. **Bigger.** The capture status line (button and text forms) goes from `.caption` to `.subheadline`, still
   secondary, with `lineLimit(2)` so the venue names show. The walk's page rows stay `.caption`.

## Tests

- `RoundsAndBrowserCaptureTests`, with an invented calendar fixture on a `spacecraftEvents` source and no model key:
  the capture succeeds with `readByMac`, no listings, `modelCalls == 0`, and no rows written.
- A regular venue page still captures as before, and an aggregator page still skips covered venues.

## Done when

The tests pass, `scripts/check-drift.sh` passes, and closeout (ADR-0005 D16) appends the device gate below.

## Device gate (Jon)

TestFlight, iPad → Capture → open `unionhallny.com/calendar` → the status line reads "Union Hall · the mini reads this
calendar", at a size you can read without leaning in. Open Union Hall on Eventbrite → "skipped: the mini reads Union
Hall" shows in full.
