# Effort — Union Hall's whole calendar

**Status:** Ready · **Summary:** Union Hall's check switches from Eventbrite's organizer page, which embeds only
the next 12 of 64 events (about two weeks), to the venue's own calendar. The Mac renders it, and the first capture
helper scrolls until every event has loaded. The calendar's cards have no times, so the Mac reads each new event's
Eventbrite page for its time: up to 30 a pass, new and soon first. No schema change: the new settings stay in the bundled registry.

**Implements:** [ADR-0003 Amendment 2](../decisions/0003-the-mac-checks-the-sources.md#amendment-2--following-an-events-own-page-proposed-2026-12-15)
(following an event's own page) and
[ADR-0005 Amendment 1](../decisions/0005-rounds-and-browser-capture.md#amendment-1--capture-helpers-2026-11-19)
(capture helpers, designed and never built). Branch `effort/union-hall-calendar`. Queued after
[names-and-the-dossier](archive/names-and-the-dossier.md).
**Model:** `eventbriteOrganizerListings` (`ExtractionEngine+Helpers.swift`) for an adapter, `SourceChecker`'s
pagination and `pacedFetch` for paced fetches, and `RenderedDOMFetcher` (jon-platform `WebExtractorKit`).

## Why

What the architect saw on 2026-12-15:

| Route | What it shows |
| --- | --- |
| `eventbrite.com/o/union-hall-17899496497` (today's route) | `upcomingEvents`: 12 events, Dec 15 to Dec 28; `upcomingEventsTotal`: 64 |
| Eventbrite's `/org/17899496497/showmore/` | 403 to a direct request. Off limits. |
| `unionhallny.com/calendar` | 16 cards in the page, then endless scroll through a signed `POST /__/…` the page makes. robots.txt: `Disallow:` (nothing) |
| A card | `eventColl-month` "Dec", `eventColl-date` "15", title, `eventColl-artistNames`, a link to `eventbrite.com/e/…-tickets-<id>?aff=odwdwdspacecraft`, `data-event-status` `onsale` or `notonsale`. No year, no time. |
| An event's Eventbrite page, without the query | 200 with the app's user agent. schema.org `Event` JSON-LD: `startDate` with time and offset, `eventStatus`, and `url` equal to the organizer page's URL for the same event |

## The work

### A — The after-load script (jon-platform PR, first)

ADR-0005 Amendment 1 §7: `RenderedDOMFetcher.Options` gains `afterLoadScript: String?`. When it's set, the fetcher
runs it with `callAsyncJavaScript` after the page loads and returns its result on `Document` as
`scriptResult: String?`, alongside `html` read after the script finishes. A throw or a 10-second timeout leaves
`scriptResult` nil and still returns the document. Domain-free: the package knows nothing about helpers. Test it in
the package with a local fixture page whose script appends an element. The jon-platform PR's title names this effort,
and it merges before B lands.

### B — The first capture helper (`BrightLightsLibrary`)

1. **Helpers are bundled `.js` files**, one per name, in a `BrightLightsChecking` resource folder. Registry
   `capture_helper` is read from the bundled registry by the source's `registryID` (a public lookup beside
   `SourceRegistry`'s private `RegistrySource`), not stored on `Source`: `sources` is a synced table, and this needs no
   schema change (ADR-0003 A2 §6).
2. **`spacecraftScroll.js`, a reveal helper.** It counts `.eventColl-item` cards, then repeats: scroll the last card
   into view, wait up to 4 seconds (at least 1) for the count to grow. It stops at:
   - `done` when `.paginationNoneLeft` loses `scHidden`, or two steps add nothing after the first growth;
   - `noGrowth` when the first step adds nothing;
   - `limit` after 5 steps (16 + 5 × 16 covers 64; the registry can lower it, never raise it);
   - `challenge` on a reCAPTCHA, hCaptcha or Turnstile frame, or a Cloudflare challenge page;
   - `noControl` when there are no cards.

   It returns `{"stop": "...", "steps": n, "items": n}`. It only scrolls and waits: no `fetch`, no navigation, no
   storage (ADR-0005 A1 §3).
3. **The checker runs it** on a `rendered_scrape` source with a helper, through A's seam. Each step counts as a
   request for pacing. The stop reason and step count go into the check's warnings and log. `challenge` counts as a
   failed check. Any other stop extracts what loaded. A helper failure falls back to the plain rendered page (A1 §6).

### C — The adapter

`SourceDescriptor.Adapter.spacecraftEvents`: for each `.eventColl-item`, an `EventPageLink` with
- `url`: the card's `eventbrite.com/e/…` link with its query string removed;
- `day`: month and day, with the year that puts the date nearest the check's `now` (the model rung's rule, made
  deterministic). The date can't be more than a month in the past;
- `title`, whitespace collapsed.

`ExtractionResult` gains `eventPages: [EventPageLink]` (ADR-0003 A2 §1), empty for every other adapter. The adapter
returns no listings.

### D — Following the pages (`SourceChecker`)

1. Registry `detail_pages: {"hosts": ["eventbrite.com"], "max_per_pass": 30}` is read by the same lookup as
   `capture_helper`. A link on a host not in `hosts` is dropped with a warning.
2. Choose up to `max_per_pass` links in ADR-0003 A2 §2's order: not yet a listing, day changed, within 7 days. Soonest
   first in each group. Fetch each with `pacedFetch`, robots.txt included, and run it through the engine with the
   source's descriptor but no adapter, so the JSON-LD rung reads it.
3. Upsert the listings read from those pages. For completeness (ADR-0003 A2 §3), the keys of every link on the
   calendar count as returned, read or not. The pass is complete only when the helper stopped at `done`.
4. Warnings: "N event pages left for the next pass" when the cap bit, and the count of linked pages that yielded no
   listing.
5. A followed page's listing must have the stable key the organizer adapter gave the same event. Check what
   `ExtractedListingFactory` keys on for each rung, and make them agree on the canonical URL.

### E — The registry

In `docs/sources/registry.json`, then copied to the bundle (`check-drift` compares them), Union Hall becomes:
`listing_url` `https://unionhallny.com/calendar`, `method` `rendered_scrape`, `adapter` `spacecraftEvents`,
`capture_helper` `spacecraftScroll`, `detail_pages` as in D1, `registered_hosts` unchanged, `cadence` nightly.
Bump `registry_version` so the new route reaches the household (ADR-0009). Update `horizon_days_observed` from the live run, and Union Hall's rows in `docs/sources/SURVEY.md` (the horizon
table, and "Union Hall (Eventbrite)" in the method tables).

## Tests

- Package, fixtures invented as every fixture in this repo is:
  - A's script seam in `WebExtractorKit`: a result, a throw, a timeout.
  - The helper, loaded in a `WebPage` against a fixture calendar: it grows and stops at `done`; with the control gone,
    `noControl`; with a challenge frame added, `challenge`; with a page that never grows, `noGrowth`; at 5 steps,
    `limit`.
  - The adapter: a fixture calendar with cards in December and March reads March as next year; the query string is
    gone; a card in the past month keeps this year.
  - The checker, with a stubbed fetch: new links are read first, then changed days, then the next 7 days; the cap
    leaves the rest and warns; a known listing whose page wasn't read isn't marked missing; a pass whose helper
    stopped at `limit` marks nothing missing; a link on an undeclared host is dropped.
  - Identity: an event read from its page has the same stable key as the same event from the organizer fixture, so a
    reaction on it survives the switch.
- **Live check (executor, opt-in, not in `check-drift`):** run Union Hall once on the Mac and put in the PR the stop
  reason, the card count, the pages read, the furthest date, and the listing count. If the helper can't grow the page
  headless, say so and stop there: the source then keeps 16 cards, and the architect decides.

## Done when

The tests pass, the live check is in the PR, `scripts/check-drift.sh` passes, and the jon-platform PR has merged.
Then closeout (ADR-0005 D16), appending the device gate below.

## Device gate (Jon)

On the mini, once Union Hall's check no longer warns of pages left for the next pass (64 events at 30 a pass, so about the third nightly pass):

1. What's on → Union Hall shows shows into March, with times.
2. A show you'd reacted to before the switch still has your reaction.
3. Sources → Union Hall's last check has no failure.
