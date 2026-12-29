# Bugs

Open bugs, one line each, until a fix or a brief takes them (jon-platform `docs/agent-collaboration.md` § Conventions, "A found bug has one home").

## Open

- **model-midnight:** Some shows the model reads are stored at 12:00 AM, a time their page may never have printed. On 2026-12-29 the mini's snapshot had 15 future ones at 92NY and the Strand. The prompt asks for a clock time, so a model that finds none can write `T00:00:00`, and `ExtractionEngine.modelListing` accepts it, though ADR-0004 Amendment 1 item 6 says a missing time is never treated as midnight. Dropping those rows would lose the shows, so the fix is to read their event pages (ADR-0003 Amendment 2) or to say the time is unknown. By reading, no test. Kings Theatre's are fixed by `sources-keep-their-shows` S2.
- **event-page-twin:** Capturing a Kings Theatre event page in the browser can add the show twice. On 2026-12-29 the live page's JSON-LD named one show in two `Event`s with the same title and start, one with a `url` and one without, so one row is keyed by the URL and one by a hash. `Listing.reconcile` joins a hash to a stored row, never to another item in the same capture, and `ExtractionEngine.deduplicated` compares keys only. The Mac's check isn't affected: it takes the item whose key matches the link. Reproduced through `BrowserCapture` with an invented page; no test kept.
