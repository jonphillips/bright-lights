# Effort — Merges keep everything on your other devices

Status: Ready
Summary: Tests prove that merging duplicate sources or households no longer costs your other devices the reactions and visits under them, now that jon-platform #403 has fixed the cause. A stay suggested from an all-day calendar event leaves on the event's last day, not the day after. No schema change.

Takes `docs/bugs.md` **source-merge-loses-reactions** (what's left of it) and **stay-span-day-late**, which jon-platform's
[sync-updates-first](https://github.com/jonphillips/jon-platform/blob/main/docs/efforts/archive/sync-updates-first.md)
took (its D6) and never finished here.
Related: [2026-12-24 bug hunt](../../reviews/2026-12-24-bug-hunt.md) (the tests), jon-platform
`docs/ios/persistence-and-sync.md` law 3. One dispatch, one PR.

- [ ] Dispatch 1 — D1 and D2

## Decisions

### D1 — The merge tests, in the order the library now uses

1. **Copy two tests** from the review's `SyncSafetyHuntTests`: `convergingADuplicateSourceKeepsReactionsOnTheOtherDevices`
   and `mergingTwoPrivateHouseholdsKeepsVisitsOnTheOtherDevices`. Put them, with the helpers they use, in
   `BrightLightsSchemaTests/MergeOnOtherDevicesTests.swift`. Leave the file's other tests behind.
2. **Swap the two loops in `receive`:** saves first, parents before children; then deletions, children before parents. The
   helper replays a batch by hand and doesn't run the sync engine, so it fails on any library until its order matches
   #403's. Correct the suite's comment, which still says deletions come first.
3. **No app change.** jon-platform's `RepointAndDeleteTests` covers the engine. These tests cover that the app's own merge
   writes send enough for the other device to keep everything.

### D2 — A suggested stay leaves on the event's last day

1. In `StayCalendarSuggestions.staySpan`, the departure is `endExclusive.adding(days: -1)`, then its date.
2. **Leave the `dayOffset >= 3` guard alone.** `dayNumber(since:)` counts from 1, so a one-day event is still never offered
   and a two-day one still is.

## What the architect checked (2026-12-26)

On a scratch copy of `main` at aa6b455, with jon-platform at 1260ef4 (#403 merged):

- With the loops swapped, both D1 tests pass with no app change.
- With D2's line changed and its test corrected as below, all nine `StayCalendarSuggestionsTests` pass.
- Not run: the full `scripts/verify`.

## Tests

- D1's two.
- `namedMultidayAllDayEvent…` changes meaning: the March 12–14 event now departs on the 14th (was the 15th), and the
  two-day event on the 13th (was the 14th).

**Done when:** the tests pass, `scripts/verify` is green, and closeout (ADR-0005 D16). If a D1 test fails on the merged
library, ask in the PR (`question-for-architect`). Don't work around it in the app.

**Device pass:** none. The sync half is covered by jon-platform's **sync-updates-first** gate.
