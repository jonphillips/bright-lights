# Open questions — architect only

*Candidates, not commitments. The executor never reads this file.*

- **Artist interest from Vinyl Fever** (Jon, 2026-12-16: "how we could incorporate artist interest with Vinyl Fever
  behavior without using 1,000,000 tokens"). The candidate needs no model: Vinyl Fever writes a small artist file
  from evidence it already holds (the listening log, Jon's Selections, Replay): name, normalized key, plays in the
  last 12 months and all time, on Selections or Replay. Bright Lights matches a listing's performers to it by exact
  normalized name, with a play floor for one-word names, shows "Played Big Thief 214×" on the row, and lets it lift
  ADR-0010's likely-first order. The open part is the handoff: Vinyl Fever's logs are in Jon's iCloud Drive, which
  Wendy's devices can't read, so the checking Mac would read the file and store only the matched line on the
  listing. Settle which Mac runs Vinyl Fever's poller, then write it as an ADR here with the matching change in
  Vinyl Fever, and a `SEAM-LEDGER.md` row for the cross-app file.
- **Theater runs as a listing type (device-pass-fixes, 2026-12-05).** Playwrights Horizons' homepage names a production and its run end date, but not individual performance times. This source is weekly manual until Bright Lights decides whether to model a production run as one listing or add a showtime schedule.
- **Interested in a listing we'll be away for** (Jon, 2026-12-09). For now: keep it in Events to Review if we'd go were we in
  town. It's a real taste signal, and it feeds "When should we come next?". Coming up shows only what falls inside a
  stay once the next stay is entered, so it drops out without a reaction. Pass is wrong for it, since pass records
  a no. If these still linger, the candidate is a "Would go, but away" reaction that hides like pass and counts
  like a keep. Decide after a month of real stays.
  - **Asked again 2026-12-10,** with "I also want it to go away." Same answer: keep it, or mark it Interested.
    It leaves Coming up once the next stay is entered. One place it can still linger is the deadlines (on sale
    soon, closing soon), which show any listing not passed or cleared, whatever the stays. If that's where it
    nags, the fix is to drop picked listings that fall outside every stay from the deadlines, with no new
    reaction. Jon says where it lingers, and that decides it.
- **Editorial signal.** How does a critic's pick attach to a listing? For places, ADR-0011's lists answer it: a
  list Jon reads under his own subscription is imported from the in-app browser. Listings are still open.
- **Booking windows, and menu and booking links** moved into M10, chat refresh and booking (ADR-0018, 2026-12-07):
  a chat finds them, and an opening for a pinned place goes on a calendar. Still open from the earlier direction:
  - **A list's best filter**: "open while we're here, and bookable in time", from hours and booking rules together.
    Decide after M10 has run, with M8's lenses.
  - **Bookable rules Galavant doesn't have,** such as "Sundays at noon for the next week". Add a case to
    `BookingWindowKit` when a real place needs one, not before.
- **A list survey, before any list-specific code** (2026-12-02). The import path has no Times-specific code: the
  page is read from the browser's DOM, then `ItemList` JSON-LD, then the model in chunks, then Apple Maps matching.
  Once the Times list passes end to end, Jon imports 3–4 lists of different shapes (one page with addresses, a
  guide paginated or filtered across pages, an unranked list) and records the rung, matched count, warnings and
  time for each, as `docs/sources/SURVEY.md` did for venues. Only generic fixes follow, never a per-site adapter
  unless ADR-0004's test is met. Likely ones, from reading the code:
  - **`ItemList` wins with thinner data.** That rung keeps only name, position, description and image, with no
    details line or address, so matching suffers. The same trap as ADR-0004 Amendment 1. A fix: take names and
    ranks from `ItemList`, details and addresses from the model. ADR-0011 Amendment 2 settles ratings (from the
    text when `ItemList` has none), and addresses and coordinates (from `ItemList` when it has them). The details
    line is still open.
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
  - **"Tonight" needs hours** to be honest. M9 (ADR-0017) brings them, ahead of M7 S3 and M8 (Jon, 2026-12-06).
    Until its S3, M7's server instructions tell the model it has no hours.
  - **The strongest form** joins a booked show to dinner: "we're at the Bell House at 8, what's unvisited and on a
    list within a walk, open before then?" The stay plan (ADR-0008) already knows the booked show.
  - **In-app or in a chat?** M7 is in a chat (ChatGPT, Claude) through the mini. An in-app assistant would follow
    jon-platform `actionable-chat.md`. Start with M7 and decide after using it.
- **Lenses in a chat** (M8 plan, 2026-12-08). `find_places` runs on M8 S1's `PlaceQuery`, so a `lens` argument
  ("what's on our Chinese takeout lens near the Bell House?") and lenses in `list_lists` would be small. Decide after
  using S2's lenses in the app for a stay.
- **A list's next edition** (Jon, 2026-12-10: "the Times will come out with a best restaurants of 2027"). ADR-0011
  D1 identifies a list by its page URL, and its rejected "one list per edition" assumed the Times updates one page
  monthly. If the 2027 list has its own URL (the Times' interactive URLs usually carry the year), importing it makes a second
  list, which works today. Its places link to the same places, check marks carry over, and both lists keep their
  own score. Two loose ends, to settle when it lands: both derive the short name "NYT 100", so rename the old one
  ("NYT '26"); and the old edition still counts in On a list and in a tally across lists. The candidate is
  **Retire list** (a nullable `retiredAt`, so it leaves the filters and the gallery's front but keeps its score),
  a schema change that waits for a real second edition. The trap is the other case: if the Times reuses the same
  URL, **Update list** reads a new edition as churn, with most entries leaving and arriving at once. Then the
  review should offer **Import as a new list**. Check the URL the day it publishes.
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
  - **Meals from a place's website.** ADR-0007 D4 allows filling meals from website hours. M4 fills them by hand.
    Revisit once M9 has run for a while: its hours may be enough to fill meals.
  - **Progress by neighborhood** ("tried 11 of 27 in Williamsburg"). Needs a neighborhood per place, maybe from the
    Apple Maps address.
  - **Getting home** from places as well as listings, and **places in chat access**.
- **Stays.** M11 reads one chosen calendar into stays (ADR-0019), and M12 suggests when to come next (ADR-0020).
  After M12 has run for a couple of months: if home commitments live on another calendar, a second choice ("Rule
  out weeks from"); and whether the chat should read the candidate weeks through a tool.
- **Recaps, past the first one** (Jon, 2026-12-11: "à la Spotify Wrapped or Beli reports"). The stay recap effort
  is the placeholder. Ideas for later:
  - **A quarter or a year:** top venue, neighborhood and cuisine; the mix of what we saw ("40% stand-up"); the
    busiest stay; places we keep going back to against one-and-done.
  - **Neighborhoods as a map that fills in**, a first visit unlocking each.
  - **Caught it in time:** a seasonal place seen before it closed; a table booked the minute booking opened.
  - **How picky we were:** cleared, kept, went.
  - **Shared as an image**, with place pictures.
- **Ranking what we've tried, Beli-style** (Jon, 2026-12-11: "something we want to do"). Quick "this one or that
  one?" picks build a ranked list. Jon's conditions: **don't rank a smashburger against Le Bernardin**, so
  comparisons stay within a kind (a cuisine, a price level, casual against special occasion, or a kind we define);
  and **Jon and Wendy could each rank and compare**, which is fun. That second part is a real decision: PRODUCT
  says no voting or private items, and ADR-0007 gives a place one shared standing, so per-person rankings need an
  ADR. The picks would also be good taste data for M3.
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
