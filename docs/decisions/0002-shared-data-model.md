# ADR-0002: One shared household; listings are synced rows, upserted only when they change

*Status: accepted — 2026-11-18 (PR #3). Summary: Everything descends from a single shared `Household` root, so inviting
Wendy is a share, not a migration. Listings sync like any other row. Writers change a row only when its content
changes, so nightly checks don't churn CloudKit.*

*Amended 2026-11-20 (Amendment 1, below) by ADR-0006: every listing is deleted 30 days after it ends, reacted or
not. What was decided about it lives on in the taste record.*

*Amended 2026-12-29 (Amendment 2, below, proposed): what counts as evidence that a listing is gone, and when two rows
without a shared key are the same show.*

*Amended 2026-12-30 (Amendment 3, below, proposed): a booking in a run remembers which night we're going.*

## Context

Jon curates now, and Wendy joins later as a full peer with no ceremony (BRAINSTORM, settled). jon-platform's
multi-user pattern requires one shared root record, no privacy flags, and attribution rather than ownership. Listings
are observations of public pages, written mostly by the Mac (ADR-0003) and sometimes by the browser (ADR-0005), and
they change constantly. The survey found about 1,500 future listings across the core sources.

## Decision

1. **`Household` is the shared root.** Every synced table descends from it.
2. **Tables (M1):**
   - **`Source`:** a followed venue, presenter or feed. Holds its method (`automated` or `manual`, with the adapter
     name), canonical URL, registered hosts for browser capture, cadence, and the outcome of its last check (when,
     success or failure, listing count). Seeded from `docs/sources/registry.json`.
   - **`Listing`:** something on at a source. Identity is a **stable key**: the source's canonical event URL or ID
     where the survey found one, otherwise a hash of source, normalized title, room and local start. Its time is an
     enum, never a pair of optional dates: `.performance(start)` or `.run(opens, closes)`. It also holds title,
     performers (names), room, ticket URL, on-sale date, a status enum (`listed`, `soldOut`, `cancelled`, `missing`),
     and provenance (which rung of ADR-0004 extracted it, and whether the Mac or the browser captured it).
   - **`Stay`:** an arrival date and a departure that's an enum: `.booked(date)`, `.tentative(date)` or `.open`.
   - **`Reaction`:** one per listing: `interested`, `booked`, `pass` or `went`, with an optional note and an
     attribution-only author.
3. **Upsert by stable key, and only on change.** A writer compares extracted content with the stored row and writes
   only if something differs. The time of each check lives on `Source`, never on every listing. A listing that
   disappears from its source becomes `missing` rather than being deleted. Past listings without a reaction are pruned
   30 days after they end. Listings with reactions are kept, because they're the history the taste work reads.
4. **Times are NYC wall-clock time.** Extracted local times are interpreted in `America/New_York`.
5. **Performers are names on the listing for now.** A `Performer` entity waits until the M2 taste work needs it.

## Considered and rejected

- **Listings as a snapshot file per source** (a CKAsset row), materialized into a local table on each device. That
  avoids row churn, but it adds a second persistence path and a merge policy for partial browser captures. The
  only-on-change upsert keeps churn low with plain observed rows.
- **Listings in iCloud Drive files**, as Vinyl Fever's listening log does. Wendy's devices can't read Jon's iCloud
  Drive, so this would break sharing.

## Consequences

- The CloudKit Development schema follows M1. Deploying to Production is permanent and additive, so it waits for
  TestFlight in M2, and every synced column added in M1 is named carefully (house schema hygiene).
- Inviting Wendy needs no data work: it's `share(record:)` on the household (jon-platform persistence-and-sync,
  "Creating and accepting the share").

## Amendment 1 — what's deleted, and when (2026-11-20)

ADR-0006 adds screening (`kept` and `cleared` reactions) and a `TasteRecord` that outlives its listing. Decision 3's
deletion rule changes:

- **Every listing is deleted 30 days after it ends** (`closesAt`, else `startsAt`), whether or not it has a
  reaction. Its reaction is deleted with it, by the existing cascade.
- **The taste record keeps the history.** "Listings with reactions are kept, because they're the history the taste
  work reads" no longer applies. The taste work reads `TasteRecord` instead (ADR-0006 decision 7).
- **Nothing is deleted before it ends.** A `missing` listing, and a `cleared` one, stay until 30 days after their
  date, as before. A cleared listing must stay, because it's what keeps the next capture from showing it again.
- Deletion still runs on the checking Mac after each run (`Listing.pruneExpired`), and the deletes sync.

## Amendment 2 — when a listing is missing, and when two are one (proposed 2026-12-29)

Decision 3 marks a listing `missing` when it disappears from its source, and a check counted as complete is trusted to
say so. In December that was wrong for about 180 listings. A feed that drains, a scroll that stopped early and a model that
skipped rows each looked like a complete check, and shows we'd kept read "No longer listed" while still on sale.

- **D1 — A big drop is a bad read, not news.** A complete check that would mark at least 5 listings, and more than a quarter
  of the source's live ones, marks none. The check says so in its note and its report. It never gives in after a
  second try: a wrong "still listed" ends on the show's date, and a wrong "missing" can cost us the show.
- **D2 — A check marks missing only what a check has found.** What Jon captured in the browser may be more than the feed ever
  carries, so its absence from the feed says nothing. Once a check has returned a listing, later checks may mark it.
- **D3 — The same title and start is the same show, when one side has no identity of its own.** Some keys are a hash,
  because the page gave no URL or ID. Such a row and an incoming listing at the same source with the same title and start are
  one listing, if the match is one to one. The row keeps its key, so its reaction and taste record stay with it.
  Two different URLs are never joined.

**Rejected:** marking only after two checks in a row agree, because Brooklyn Steel's feed was wrong for four weeks running;
and rewriting a joined row's key to the feed's, because the taste record's ID comes from the key.

## Amendment 3 — a booking has a night (proposed 2026-12-30)

A listing is a single performance or a run with an opening and a closing day. A reaction says we booked it, which is enough for a
performance. For a run it leaves out when. Jon has tickets to Bill Burr for Wed, Feb 24. The festival's page gives Feb 24–28, so the app
holds one run, and a booked run sits above the stay's days and never on one. A Broadway show or a museum's timed ticket is the same case.

- **D1 — The night is ours, so it's on the reaction,** as one optional synced date, `attendsAt`. The run's own dates stay what the page
  says, and the next check can't overwrite our night.
- **D2 — With a night, a booked run reads as a show on that night** everywhere: its day in the stay, the calendar match, the recap and the chat.
  Without one it's a booked run, as now.
- **D3 — Jon picks it, or the calendar says it.** Booked on a run asks which night. An event on the calendar that names the show inside its run
  already has the answer, and one tap takes it. Nothing is marked booked without a tap.
- **D4 — One night per run.** Going twice is rare, and a list of nights would need its own table.

**Rejected:** a new listing for our night, because the next check of the source wouldn't find it and could mark it missing; taking the night from the
calendar each time with nothing stored, because the chat and Wendy's phone can't always read that calendar; and reading Gmail for
ticket confirmations, because the app has no server or login and the shared calendar is where our bookings already go.
