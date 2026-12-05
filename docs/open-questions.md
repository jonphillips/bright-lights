# Open questions — architect only

*Candidates, not commitments. The executor never reads this file.*

- **Theater runs as a listing type (device-pass-fixes, 2026-12-05).** Playwrights Horizons' homepage names a production and its run end date, but not individual performance times. This source is weekly manual until Bright Lights decides whether to model a production run as one listing or add a showtime schedule.
- **Editorial signal.** How does a critic's pick attach to a listing? For places, ADR-0011's lists answer it: a
  list Jon reads under his own subscription is imported from the in-app browser. Listings are still open.
- **Opening hours, booking windows, and menu and booking links (M9).** What turns a list into "which of these can we eat at during this
  stay, and when must we book". The direction from 2026-11-30, for its own ADR:
  - **Days open** need opening hours on a place, a permanent column. Galavant's `WeeklyHours`, stored as JSON text,
    is the model. Lists are the point where meals alone fall short, as the Places entry below foresaw.
  - **Booking windows** reuse Galavant ADR-0056's `BookingWindowRule` (days ahead, monthly, fixed date, any time;
    `GalavantSchema/BookingWindow.swift`): the model reads the rule with its source and quote, and code works out
    the date. A to-try food place with a rule, pinned to a stay's day, gives a deadline in Coming up beside ticket
    on-sales, and a local reminder on Jon's iPhone. Two apps would then carry the rule, so lifting it into
    jon-platform is that milestone's first slice (`SEAM-LEDGER.md` has the row).
  - **Filling them in** runs on the Mac mini at night (ADR-0003), only for places that are to try and food, with a
    source link and quote on each finding. A booking release time is the costly mistake, so a finding is accepted
    with a tap at first, as in Galavant ADR-0056 D6.
  - **A list's best filter** comes from both: "open while we're here, and bookable in time".
  - **A menu link and a booking link** (Jon, 2026-12-02) belong in the same ADR. The nightly pass that reads a
    place's website for hours can also record its menu page and its booking page (Resy, OpenTable, Tock, or its
    own), each with the page it was found on. The booking page is also where the booking rule is read, so both
    come from one fetch. They're permanent columns, so they're pinned together with hours.
- **A list survey, before any list-specific code** (2026-12-02). The import path has no Times-specific code: the
  page is read from the browser's DOM, then `ItemList` JSON-LD, then the model in chunks, then Apple Maps matching.
  Once the Times list passes end to end, Jon imports 3–4 lists of different shapes (one page with addresses, a
  guide paginated or filtered across pages, an unranked list) and records the rung, matched count, warnings and
  time for each, as `docs/sources/SURVEY.md` did for venues. Only generic fixes follow, never a per-site adapter
  unless ADR-0004's test is met. Likely ones, from reading the code:
  - **`ItemList` wins with thinner data.** That rung keeps only name, position, description and image, with no
    details line or address, so matching suffers. The same trap as ADR-0004 Amendment 1. A fix: take names and
    ranks from `ItemList`, details and addresses from the model.
  - **Lazy-loaded entries** aren't in the DOM until scrolled to. Rank gaps catch it on a ranked list, and nothing
    catches it on an unranked one. A fix: scroll to the end before reading.
  - **A list across several pages** comes in as fragments, since one URL is one list.
  - **Re-imports re-read every chunk.** A hash per chunk, as ADR-0004 D4 does for pages, would skip unchanged ones.
- **A grand tally across lists** (Jon, 2026-12-02): places on more than one list, ordered by how many lists name
  them, then by where they sit on each. It's a projection over `placeListEntries`, like ADR-0011 D4's score, so it
  needs no schema. A candidate ordering: mentions first, then the mean of each ranked entry's percentile
  (rank ÷ entries on that list, so #5 of 38 outranks #14 of 100), with unranked lists counting as a mention only.
  Entries that have left a list don't count. It could be a card first in the Lists gallery ("On 3 lists: NYT #14,
  Eater 38, Infatuation"), with the same Not yet filter and map mode as a list. It means nothing until a second
  list is in, so it follows the list survey. It's a small slice, and it could go after M6 without waiting for
  M7–M9.
- **A planning question: "where tonight?", "what's unvisited where we'll be?"** (Jon, 2026-12-02), with commentary
  on which lists each place is on. Most of it is already planned:
  - **The data side** is ADR-0013's Neighborhood facet (M6) plus Places' Not yet and On a list filters (M5). The map
    already shows list pins, so "unvisited near here" is a filter on the map today.
  - **The conversational side** is M7's chat, with no model calls paid by the app. ADR-0014 Amendment 1
    (proposed) adds the planning reads: `near` and `within` on `find_places`, `get_stay` and `find_listings`.
  - **"Tonight" needs hours (M9)** to be honest. Until then the chat can suggest places that are closed. Jon kept
    the order M7, M8, M9 on 2026-12-02, so M7's server instructions should tell the model it has no hours yet and
    must say so rather than vouch that a place is open.
  - **The strongest form** joins a booked show to dinner: "we're at the Bell House at 8, what's unvisited and on a
    list within a walk, open before then?" The stay plan (ADR-0008) already knows the booked show.
  - **In-app or in a chat?** M7 is in a chat (ChatGPT, Claude) through the mini. An in-app assistant would follow
    jon-platform `actionable-chat.md`. Start with M7 and decide after using it.
- **Lists due for a re-import.** The Times updates its list monthly. Should a list show in Capture's Due panel when
  its last import is over a month old, the way a manual source does? Decide after a few months of M5.
- **After M3: may the model pre-select or clear?** ADR-0010 D1 keeps every decision a person's tap. Once S3's
  agreement numbers in Settings → Taste cover a few weeks, Jon decides whether likely keeps may start selected, and
  whether likely clears may ever be cleared without Done. Revisit nightly ranking on the Mac (D8) at the same time.
- **A map callout with the cover picture.** M6 S2a dropped ADR-0012 D5's callout, since tapping a pin opens the
  detail. If browsing the map wants a glance before the detail opens, a callout or a picture marker is the
  candidate. Decide after using S2a's pictures.
- **Favorites list.** Opportunistic sources need one, so it needs a minimal home.
- **Places, after ADR-0007.** Settled: anything can be a place, one shared standing, venues stay out, a food filter
  by meal. Still open, none of it urgent:
  - **Opening hours and "open tonight."** Galavant's `WeeklyHours` is the model. It's a permanent column, so it
    waits until meals alone fall short.
  - **Meals from a place's website.** ADR-0007 D4 allows filling meals from website hours (Galavant's
    `HoursExtractor`). M4 fills them by hand. Revisit once S3's "no meals set" count shows whether hand entry keeps
    up.
  - **Progress by neighborhood** ("tried 11 of 27 in Williamsburg"). Needs a neighborhood per place, maybe from the
    Apple Maps address.
  - **Getting home** from places as well as listings, and **places in chat access**.
- **Stays.** Entered by hand at first. Calendar ingestion (Galavant ADR-0034) comes later. But suggesting when to
  go needs home commitments as a constraint, so it may pull calendar reading earlier.
- **Window scoring.** Is it computed in the app from predicted scores per listing, or does a chat model reason over
  the candidates through MCP tools? The survey's listing horizons decide how far ahead it can work at all.
- **Per-page hashes for the model ration (S3 review, PR #8).** The Stand reads 9 pages and New York Comedy Club 8,
  all model-rung, under one combined hash. Any change on any page re-extracts every page, so a normal night is
  about 17 model calls. A hash per page, with each unchanged page's listings carried forward, would cut that to
  the pages that changed. Decide it from the S3 live pass's model-call count and a week of the mini's logs. The
  check report now records it: the first reported pass (2026-11-22, 9 sources) made 15 calls, 9 of them The Stand's,
  and 6 of those 9 pages returned nothing usable.
  Some of those may have been replies cut off at the old 5,000-token limit, so recount after `source-health`.
- **Rows from a cut-off model reply (source-health review, PR #41).** A reply that hits the token limit is reported
  and the check counts as incomplete, but its JSON is cut off mid-array, so no row parses and the page yields
  nothing. Salvaging the complete rows before the cut would keep most of the page. Decide it if a check report
  shows "hit the token limit" at the 16,000 cap.
- **"Missing" on sources read one page deep (S3 review, PR #8).** On a complete check, a future listing that isn't
  returned is marked `missing`. On a source we read only one page of (Union Hall, and any whose first page is a
  window), a still-on-sale listing pushed off page 1 by newer ones gets marked `missing` too. Watch for it in S4's
  What's on. If it shows, treat a one-page source's check as incomplete for marking, or mark only listings dated
  inside the window the page covers.
