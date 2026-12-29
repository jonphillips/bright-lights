# ADR-0003: The app's Mac build on the always-on mini checks the automated sources

*Status: accepted — 2026-11-18 (PR #3). Summary: Bright Lights for Mac, running on Jon's always-on Mac mini, holds the
checking role. It checks each automated source on that source's cadence, runs the extraction engine, and upserts
listings into the shared database. It's Jon's own device running his own app, so it isn't a server.*

*Amended 2026-11-18 (Amendment 1, below) while planning M1 S3: the checker runs inside the app process, not as a
separate launchd agent, and the lease is three synced columns on `Household`.*

*Amended 2026-12-15 (Amendment 2, below, proposed): a calendar that lists events without their times can name each
event's own page, and the Mac reads those pages for the times, a capped number per pass, new and soon first. Items 7
to 9 added 2026-12-29 for Kings Theatre.*

## Context

Phone background refresh can't reliably check about 20 sites. Jon agreed the Mac mini (arriving late November 2026)
should do it. Vinyl Fever is the house precedent: since its M13 S3, the Vinyl Fever app itself polls on an
Apple-silicon Mac as a login item. One Mac holds a lease, and the setting moves between Macs. jon-platform's no-server
rule forbids a custom backend; the house reads a household app running on the household's Mac as within the rule.

## Decision

1. **The checking role lives in the Mac build of the app,** not a separate tool. It's a login-item agent, turned on by
   "Check sources on this Mac" in Settings. **One Mac holds the role**, using Vinyl Fever's lease pattern. Any Mac
   (Jon's laptop before the mini arrives) can take it.
2. **It writes like any other device:** SQLiteData rows in the household, synced by CloudKit (ADR-0002). There's no
   inbox file and no import step.
3. **Cadence per source:** `nightly` for comedy rooms and short-horizon venues, `weekly` for season sources. During a
   stay, every source runs nightly. Cadence lives on `Source`, so it can be tuned without a release.
4. **Politeness, as the survey practiced it:** honor robots.txt and crawl delays, wait at least a second between
   requests, follow only the pagination the survey recorded, never log in, and never get around a challenge or 403.
5. **Rendering:** a source the survey marked `rendered_scrape` uses `WebExtractorKit`'s `RenderedDOMFetcher` on the
   Mac. If it hits a challenge, the source is treated as failing (point 6).
6. **Failure falls back to a person.** After three failed checks in a row, or a check that returns no listings where
   it used to return many, the source shows in Rounds as needing a manual look (ADR-0005). The Mac keeps trying on
   its cadence.
7. **Model calls run on the Mac** through `LLMClientKit` with Jon's key from iCloud Keychain, and only when a page's
   content hash has changed since the last check (ADR-0004).

## Consequences

- Nothing happens while no Mac holds the role. The app shows the time of each source's last check, so this is visible.
- The mini's setup (jon-platform `always-on-mac.md`) gains a Bright Lights step: install, sign in, and turn on
  "Check sources on this Mac". That goes in `device-passes.md` when M1 S3 lands.

## Amendment 1 — one process, and a lease on the household (2026-11-18)

Planning M1 S3 showed that two parts of Vinyl Fever's pattern don't carry over.

1. **The checker runs in the app process** (replaces point 1's "login-item agent"). Vinyl Fever's poller is a
   separate launchd agent, the app binary run headless every hour, and it's safe because it writes files to iCloud
   Drive. Bright Lights writes SQLiteData rows. A headless agent would be a second process with its own `SyncEngine`
   over the same database. If it ran stopped, its writes wouldn't upload until the app next started. If it ran live
   alongside the open app, two engines would share one metadatabase. Instead, "Check sources on this Mac" registers
   the app itself as a login item (`SMAppService.mainApp`). On the Mac, the app stays running with no window while
   it holds the role, and an `NSBackgroundActivityScheduler` runs the passes. One process means one engine.
2. **The lease lives on `Household`,** not in a file. It's three nullable synced columns: `checkerDeviceID`,
   `checkerDeviceName` and `checkerClaimedAt`. The device ID is device-local, in `@Shared(.appStorage)` (law 4), and
   it alone decides who holds the role. A takeover writes all three in one update. If two Macs take over at once,
   CloudKit keeps the last write per field. The ID field then still names exactly one Mac, and the other Mac stops at
   its next pass.
3. **The Mac needs CloudKit pushes,** because the old holder should see a takeover promptly. The Mac build declares
   the macOS push entitlement, `com.apple.developer.aps-environment`. The iOS key doesn't apply on macOS (S2 review).
   Even without a push, the next pass still reads the lease before doing anything.

## Amendment 2 — Following an event's own page (proposed 2026-12-15)

### Context

Union Hall's check reads the Eventbrite organizer page, which embeds 12 of the room's upcoming events
(`upcomingEventsTotal` said 64 on 2026-12-15). The rest load from Eventbrite's `showmore` endpoint, which answers a
direct request with 403. So Bright Lights sees about two weeks ahead, and Jon missed March shows he'd have booked.

The venue's own calendar, `unionhallny.com/calendar`, lists every event: 16 cards in the page, then more as the
reader scrolls (a Spacecraft collection). Its robots.txt allows everything. But a card carries only the month, the
day and a link to the event's Eventbrite page, with no year and no time. A start without a time can't be a listing
(ADR-0004 drops date-only starts), and guessing a time would be inventing a fact. Each event's own Eventbrite page has
schema.org `Event` JSON-LD with the full start, the status and the same canonical URL the organizer page gives, and a
direct request with the app's user agent reads it.

### Decision

1. **An adapter can return event pages as well as listings.** For a calendar whose entries lack times, the adapter
   returns `EventPageLink`s: the page's canonical URL (query string removed), the day the calendar shows, and the
   title. The engine stays pure: it returns them and fetches nothing.
2. **The Mac follows them, politely.** The checker reads a linked page through the usual ladder (its JSON-LD rung),
   on hosts the source declares in `detail_hosts`, under point 4's rules: robots.txt, at least a second between
   requests, every page counted. Per pass it follows, in this order, up to the source's `max_per_pass`:
   - links that aren't yet a listing of the source;
   - links whose calendar day differs from the stored listing's New York day;
   - links in the next 7 days, so near shows pick up time changes and cancellations.

   Soonest first within each group. Links left over wait for the next pass, and the check's warnings count them.
3. **A link on the calendar counts as seen.** A listing whose link is on the calendar isn't marked missing because its
   page wasn't read this pass. The pass is complete (ADR-0002 Amendment 1) only when the calendar was read to its end.
4. **A listing read from its page keeps its identity.** Its stable key comes from the canonical event URL, as the
   organizer adapter's did, so reactions and taste records carry over when a source changes route.
5. **The Mac only.** The in-app browser doesn't follow links. Capturing an event's own page there still works through
   JSON-LD.
6. **Registry-owned, not synced.** `detail_pages` (hosts and `max_per_pass`), and a source's `capture_helper`, are
   read from the bundled registry by `registryID`, not stored on `Source`. `sources` is a synced table, and settings
   only the code reads don't need a CloudKit field. This narrows ADR-0005 Amendment 1 §1's `Source.captureHelper`.
7. **A calendar needs no capture helper** when its page already holds every entry (added 2026-12-29).
8. **A listing never read from its event page is read** as if it were new, ahead of point 2's other groups. When a source
   moves to this route, its old rows get their real times on the first pass (added 2026-12-29). Union Hall's organizer
   rows are the exception: Eventbrite gave them real times, so they aren't read again.
9. **When the calendar prints a first and a last day, the listing is a run over those days.** The event page may name
   only the first day's performances (added 2026-12-29).

### Consequences

- Union Hall's first pass after the change reads about 50 event pages over two nights, then a handful a night.
- A time change on a show more than a week out is missed until it comes within 7 days, unless the date also changes.
- Other venues whose calendars list without times (comedy rooms often do) can use the same route with a new adapter
  and a registry change.

