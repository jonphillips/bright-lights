# Effort — Sources keep their shows

Status: Ready
Summary: Shows that are still on stop reading "No longer listed". A check that finds only a few of the shows it knows no longer marks the rest missing, Brooklyn Steel is read from its full list and not its Just Announced strip, and Kings Theatre's shows are all read, with their times. Shows already kept or cleared don't come back for review. No schema change.

**Implements:** [ADR-0002 Amendment 2](../../decisions/0002-shared-data-model.md) (S1) and
[ADR-0003 Amendment 2](../../decisions/0003-the-mac-checks-the-sources.md), items 7 to 9 (S2). Each slice is one dispatch and
one PR, in this order. S1's PR sets `NEXT_UP.md` to S2. Every fixture is invented.

- [x] **S1** — What counts as missing, and Brooklyn Steel
- [ ] **S2** — Kings Theatre

## What the data shows (the mini's check reports and snapshot, 2026-12-29)

- **Brooklyn Steel:** 57 of its 59 future shows are marked missing. The registry's feed fills the page's **Just
  Announced** strip, so it drains: 8 shows, then 4, 3 and 2, and 0 on 2026-12-29. On 2026-12-23 a check that found 2
  marked 46 missing, 45 of them captured in the browser on 2026-12-17. Some were kept.
- **The page's All Shows list** reads `https://aegwebprod.blob.core.windows.net/json/events/59/events.json`: the same
  format, 642 events, 43 at Brooklyn Steel, through June.
- **Those 43 against the stored rows:** 14 match by key and 29 only by title and start, because the browser capture had no
  URL to key on. 13 of the 14 also have a browser twin. None is unmatched. So a new feed address alone would send 29 shows
  back to Events to Review.
- **Union Hall:** on 2026-12-27 the scroll stopped at 32 cards of about 77, reported `done`, and 46 shows were marked
  missing until the next night. The counts fit the helper's "nothing loaded twice in a row" exit.
- **Kings Theatre:** the page has 22 cards in its HTML. The check found 8. A card prints a date and no time, and the
  prompt calls a date without a time invalid, so the model leaves out a different few each week.

## S1 — What counts as missing, and Brooklyn Steel

**Where:** `Listing.reconcile` in `ListingOperations.swift`, `SourceChecker.swift`, `SourceChecker+EventPages.swift`,
`CaptureHelper.swift`, `scripts/check-report`, and both copies of `registry.json`.

1. **The guard** (ADR-0002 A2 D1), in `reconcile`, so both check paths have it. Work out which rows a complete check would
   mark. If that's at least 5 and more than a quarter of the source's live future rows that a check has found, mark none.
   `ListingReconcileCounts` gains the number held back.
   - The check still succeeds. Its note starts "Found 2 of about 48 known shows; none marked missing", ahead of other
     warnings, since the note is cut to a length.
   - `SourceCheckReport` and the check report's JSON gain `heldBack`, optional when decoding.
   - Constants are named, with the backtest in a comment: since 2026-11-26 it would have stopped 9 checks, and none of them
     should have marked anything. The largest honest change was 13% of 445.
2. **A check marks only what a check has found** (D2). Rows with `capturedBy == .browser` are neither marked nor counted in
   the guard. When a check returns a browser row, it writes `capturedBy = .mac` once, even if nothing else changed. A
   browser capture never changes `.mac` to `.browser` unless it's bringing a missing row back.
3. **Same show, no identity of its own** (D3). An extracted item with no row under its key takes the source's row with the
   same title (normalized, ignoring case) and the same start, when **one of the two keys is a hash** and exactly one item and
   one row fit.
   - The row keeps its `id` and `stableKey`, as Union Hall's `originalKeys` rows do, and its key counts as returned.
   - When the item has a row under its key **and** a twin that fits, the twin folds in through the loop that already merges
     duplicates: update the reaction first, then delete. If both have a reaction, the later `updatedAt` stays.
   - Whether a key is a hash is one pure function beside `ExtractedListingFactory`: 64 hex digits after the source's prefix.
   - Two rows with different URLs are never joined, whatever their titles: New York Comedy Club runs same-named shows at
     the same time in different rooms.
4. **Brooklyn Steel's `feed_url`** becomes the All Shows address, and `registry_version` goes up. The file is 8.9 MB, so
   `SourceChecker` hashes a page's text only when the model is needed, which is the only time the hash is used.
5. **Union Hall's scroll cap** goes from 5 steps to 8. At 78 cards it needs 6, and it has read `limit` on every night but
   one since 2026-12-16. The guard covers an early stop.
6. **`check-report`:**
   - "Dropping" compares a source's latest check in the window with its earlier ones **from any date**. A weekly source has
     one check in seven days, so today it can never show.
   - It prints a held-back check on its own line.
   - A month file it can't read is named in the output and skipped, and the rest is reported. On 2026-12-29 a November
     file that iCloud had evicted stopped the whole report.

**Tests.** Package, each seen failing first where it's a bug:

- the guard: 46 of 48 is held back, 57 of 445 is marked, 4 of 5 is marked (under the floor); the calendar path too;
- a browser row survives a complete check that doesn't return it; after a check returns it once, a later one can mark it;
- an adapter item takes a cleared browser row: no new row, same `id`, still cleared; a kept twin and its keyed row become
  one row, still kept; two reactions leave the later one;
- not joined: two URL keys with one title and start; two candidates for one item; same title, different start;
- a missing row the new feed returns is listed again;
- the 5 and 8 step counts in `CaptureHelperTests`; an adapter source's text isn't hashed;
- `check-report`'s fixture: a weekly source that drops, a held-back check, an unreadable file.

**Done when:** those pass, `scripts/verify` is green, and closeout has run.

**Device pass:** none for Jon. After the mini's next install, the architect reads the check report and the snapshot:
Brooklyn Steel found about 43, none of its kept shows is missing, and no show already decided has a second row.

## S2 — Kings Theatre

**First, before any code:** with the app's own client and user agent (`SourceCheckClient`, in an opt-in live test that
`check-drift` never runs), fetch `robots.txt` and one event page from `us.atgtickets.com`. The app's checks have read the
listing page weekly without trouble, but nothing has shown that it may read an event page, and this site sits behind Cloudflare.
**If either is refused, stop and ask in the PR.** Don't change the user agent, and don't render the page to get past it.

**Where:** a new `ExtractionEngine+ATG.swift` beside `ExtractionEngine+Spacecraft.swift`, `SourceDescriptor.Adapter`,
`SourceChecker+EventPages.swift`, and both copies of `registry.json`.

1. **The adapter, `atgWhatsOn`,** returns an `EventPageLink` for each `data-testid="showCard"`: the More info link made
   absolute, the title, and the printed date. "Fri, Feb 19, 2027" is one day. "Fri, May 7 - Sat, May 8, 2027" is a first and
   a last day; the year is printed once, so a December to January range starts the year before. A card whose last day
   has passed is skipped and isn't an error. Any other card it can't read is counted, and the check is incomplete, as for
   Union Hall.
2. **`EventPageLink` gains an optional last day.** With one, the listing is a run from the card's first day to its last,
   whatever the event page says: a sample two-day page listed only its first day's shows.
3. **The calendar path stops assuming Union Hall.** "Returns event pages" becomes a property of the adapter, used
   everywhere `.spacecraftEvents` is compared today: `SourceChecker.check`, `extract` and `hasDeterministicRung`. The scroll
   helper is optional: without one, the page is fetched as the source's `method` says, and the check is complete when every
   card was read.
4. **A row that was never read from its event page is read now** (A2 item 8): in `selectedEventPages`, a stored row whose
   `rung` isn't `jsonLD` ranks with the links that have no row. Without this, today's Kings Theatre rows would keep
   their midnight starts until the week of the show.
5. **Registry:** `adapter: "atgWhatsOn"`, `detail_pages` with host `us.atgtickets.com` and `max_per_pass` 30, and a higher
   `registry_version`. The link's canonical URL is the key those rows already have, so reactions carry over.

**Tests.** Package: one-day, range and December to January cards; a past card; an unreadable card makes the check incomplete; a
page with no cards falls through to the ladder; a stored model row at midnight gets its time from the event page and keeps
its `id` and reaction; a run keeps the card's last day; a calendar with no helper is complete; Union Hall's tests pass
unchanged. The browser: capturing the page still says the mini reads this calendar.

**Done when:** those pass, `scripts/verify` is green, and closeout has run.

**Device pass:** none for Jon. The architect checks the snapshot after the next weekly check: about 21 shows, with times, and
none decided already is back in Events to Review.

## Out of scope

- Other sources whose model rows start at midnight: `docs/bugs.md`, **model-midnight**.
- Taking a sold-out status from the AEG feed.
- Giving a joined row the feed's key. If such a show's time changes, it arrives as a new show; Union Hall's rows have
  the same limit.
- New York Comedy Club's placeholder nights, which become new listings when a lineup is announced.
