# Effort — Every source in Capture, and what state it's in

**Status:** Ready · **Summary:** Capture lists every source. The ones the mini reads come last, under a header saying
when the mini last read anything, which turns orange if that's more than two days ago. Each row's first line says
in words what state the source is in (up to date, due, behind, failing, empty), and its second gives the facts:
last read, upcoming shows, how far ahead, and how many fall in the next stay. Settings → Sources uses the same rows.
No schema change.

**Implements:** [ADR-0005 Amendment 5](../decisions/0005-rounds-and-browser-capture.md#amendment-5--every-source-and-what-state-its-in-proposed-2026-12-16).
Branch `effort/every-source`. Queued after [stays-in-view](archive/stays-in-view.md), whose `StayWindows` it uses.
**Model:** `RoundsProjection` (`BrightLightsChecking`), `SourceCadence.interval`, `CoveredListing.isCovered`,
`RoundsList` and `SourceRoundRow` (`BrightLights/RoundsList.swift`), `SourcesView`'s row (`BrightLights/SourcesView.swift`).

## Why

`RoundsProjection` builds Due, Not reading automatically and Up to date, and Up to date is manual sources only. An
automated source that works never appears in Capture. Jon can't see what the mini covers, and if the mini stopped,
nothing would say so. The amendment has Jon's words.

## Decisions pinned in this plan

1. **`SourceStatus`, pure, in `BrightLightsChecking`**, an enum, from `(source, stays, now)`:
   - Manual: `.due(lastCapturedAt: Date?)` when `RoundsProjection` counts it due today, else
     `.upToDate(lastCapturedAt: Date, nextDueAt: Date)`, where `nextDueAt` is `lastCheckedAt` +
     `SourceCadence.interval`.
   - Automated, first match wins:
     1. `.failing(failures: Int, note: String?)` when `needsManualLook`.
     2. `.behind(lastReadAt: Date?)` when never read, or read longer ago than twice `SourceCadence.interval`.
     3. `.retrying(failures: Int, note: String?)` when `consecutiveFailures` is 1 or 2.
     4. `.empty(lastReadAt: Date)` when the last check succeeded with `lastListingCount == 0`.
     5. `.reading(lastReadAt: Date)` otherwise.
2. **The words**, a `statusLine` on the enum, with a `tone` of `.normal` or `.warning` (orange):

   | Case | Line | Tone |
   | --- | --- | --- |
   | due | "Due · last captured 9 days ago" (or "never captured") | warning |
   | upToDate | "Up to date · next due Mon" | normal |
   | failing | "The mini can't read this · failed 3 times" then the note in full on its own line | warning |
   | behind | "Not read in 4 days · it checks nightly" (or "Not read yet") | warning |
   | retrying | "Last read failed · trying again" | normal |
   | empty | "Read 3 h ago, but no shows were on the page" | warning |
   | reading | "✓ The mini reads this · nightly" (or weekly) | normal |

   Relative times use `.relative(presentation: .named)`; "next due" uses the weekday within a week, else "Jan 12".
3. **`SourceFacts`, pure, in `BrightLightsChecking`**: `make(listings:sources:stays:now:) -> [Source.ID: SourceFacts]`,
   one pass over the listings. For each source: `upcoming`, its listings whose New York day is today or later, with
   status `listed` or `soldOut`, and not `CoveredListing.isCovered`; `throughDate`, the latest of their `startsAt`;
   and `inStay: (stay: Stay, count: Int)?`, the upcoming listings whose placement is the ribbon's current stay, or
   else its first upcoming one (`StayWindows`). The facts line: "Read 3 h ago · 42 shows through Oct 2027 · 6 in Jan
   8–15" ("Captured" for manual sources). The through date shows month and year when it's more than six months out,
   else "Mar 3". No upcoming shows reads "No upcoming shows", and a nil `inStay` drops its part.
4. **`RoundsProjection` gains `miniReads`**: active automated sources not `needsManualLook`, by `NameOrder`, and
   `lastMiniRead: Date?`, the latest `lastCheckedAt` among active automated sources. `due`,
   `notReadingAutomatically`, `upToDate`, `next(after:)` and `badgeCount` don't change.
5. **The Capture list's sections**, in `RoundsList`: Ready to review; **Needs you** (`due` then
   `notReadingAutomatically`, as before but under one header); **Up to date**; **The mini reads these**. A source
   in Ready to review isn't repeated below, as today. The last header reads "The mini reads these · 19 · last read
   3:10 AM" (the time relative within a day, else weekday and time). When `lastMiniRead` is nil or more than 48
   hours ago, the header is orange: "Nothing read since Mon 3:10 AM. Is the mini running?" (or "The mini hasn't read
   anything yet").
6. **The row** (`SourceRoundRow`): the name line as today (flag, current, "n to review"); the status line at
   `.subheadline`, orange when its tone is warning; the facts line at `.caption`, secondary. No `lineLimit` on
   the failing note. Tapping a mini row opens its page as other rows do. **Mark as checked** swipes only on manual
   rows: it would fake an automated source's last read.
7. **Settings → Sources' rows** keep the name and "area · method" lines, then show the same status and facts lines,
   replacing "Checks … · succeeded", "Checked … ago" and "Needs a manual look". The source's detail screen is
   unchanged.

## Tests

- `SourceStatusTests`, invented sources: each case, and the precedence (three failures and stale is `.failing`;
  stale with one failure is `.behind`). Behind's threshold: a nightly source at 39 and 41 hours; a weekly one at
  just under and over 13 days 16 hours; a weekly source during a stay uses the nightly interval. A never-read
  automated source is `.behind(nil)`. Manual due and up to date with `nextDueAt`. The status lines for each case.
- `SourceFactsTests`: past, cancelled, missing and covered listings aren't counted; through date and its two
  formats; in-stay counts against a current stay, against the next one, and nil with no stays.
- `RoundsProjectionTests`: `miniReads` holds reading, behind, retrying and empty sources, and leaves out failing,
  manual and retired ones; `lastMiniRead`; `next(after:)` and `badgeCount` unchanged.
- A UI test, seeded with one manual and two automated invented sources: Capture's list shows Needs you, Up to date
  and The mini reads these with both automated sources.

## Done when

The tests pass, `scripts/check-drift.sh` passes, and closeout (ADR-0005 D16) appends the device gate below.

## Device gate (Jon)

TestFlight, iPad, after the mini has run a nightly pass:
1. Capture: every source is listed. The mini reads these is last, with its count and a last-read time from
   overnight, and Brooklyn Steel is in it with its shows, how far ahead they go, and the count in the next stay.
2. A manual source says Due or Up to date with when it's next due.
3. Settings → Sources: the rows say the same as Capture.

The orange header needs the mini off for two days, so the unit tests cover it, not this gate.
