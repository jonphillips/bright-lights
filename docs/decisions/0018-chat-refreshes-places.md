# ADR-0018: Chat refreshes places — a chat reads which places are due, stages what it finds, and Jon accepts a diff

*Status: proposed — 2026-12-07. Summary: From time to time, Jon asks a chat in ChatGPT (or Claude) to refresh Bright
Lights. The chat asks the helper on the mini which places are due, looks each one up on the web (the place's own
site first, then sources like Tripadvisor), and stages what it finds: hours, whether it's still open, its website,
price, what it's known for, and ratings, each with the page and the words it came from. Nothing is written until
Jon reviews it. The review is a **diff built for hundreds of places**: a summary of counts, red flags first and
off until tapped, ordinary additions and changes on by default, unchanged places folded away, and one **Accept**
button. A refresh can be undone. The chat never clears a value, and the app makes no model calls for any of it.*

## Context

Jon, 2026-12-07, on M9's nightly hours read: "I actually have spare tokens currently in the ChatGPT world. And it
could be fun to not only get hours and things, but also to have Chat do a web search and look at TripAdvisor … and
supplement information about these places." And on reviewing it: "I don't want to sweat the small changes of a
place when I have 300 of them. So I want to be able to scan some things and then say 'accept all' … or perhaps even
see a human-friendly 'diff' … so I can just see if I think there are any red flags (deleting something that should
not be deleted, etc.)"

What exists:

- **ADR-0014 Amendment 1-D1** already set the direction: reasoning runs in the chat's subscription, and the app's
  own model calls stay with the jobs only the app can do.
- **The helper and the inbox** (ADR-0014, M7 S1 and S2): `brightlights-mcp` on the mini reads the database and
  stages files into Bright Lights' iCloud Drive inbox through `ChatAccessKit`. M7 S3 puts that inbox on the iPad and
  iPhone, behind a **From Chat** banner.
- **jon-platform ADR-0007 D3:** a chat only stages, and a person's tap is the only write.
- **Hours** (ADR-0017, M9): `WeeklyHours` on a place, with its page and words, and a hand edit the Mac never
  overwrites. Amendment 1 there, written with this ADR, takes the model out of the Mac's nightly read, so places
  whose sites don't publish structured hours are left for this refresh.
- **The Mac's fetching is polite** (AGENTS.md, ADR-0003 D4): robots.txt, no logins, low rates. Sites like
  Tripadvisor and Yelp generally don't allow automated reading, so the Mac never goes there. A chat's own web
  search, read on Jon's behalf, is a different posture, and it's the one this ADR uses.

## Decision

1. **A refresh is a conversation Jon starts.** No schedule and no app model call. Jon says "refresh Bright Lights"
   (or "refresh the Williamsburg places") in a chat that has the Bright Lights connector. The chat works in batches,
   reads what's due, searches, stages, and offers the next batch.

2. **A read tool, `places_to_refresh`,** returns up to 10 places by default, and at most 25:
   - **Which places:** any kind, not Not for us. First, places never refreshed. Then places whose hours are still
     unknown after the Mac tried. Then the oldest refresh. A place refreshed in the last 60 days is skipped.
   - **Filters:** optional `area` (a Neighborhood label or free text), `list`, and `kind`, as `find_places` takes
     them.
   - **For each place:** a `ref`, the name, address, website, kind, and **what we know now**, each value with its
     source and date: hours (the seven days' display strings), status, price, what it's known for, dishes, and
     ratings. It also returns what Jon has declined before (D6), so the chat doesn't propose it again.
   - **`ref` is opaque:** eight characters derived from the place's ID, which the review resolves. It isn't the
     row's ID, so ADR-0014 D3's rule (no internal IDs cross) holds.

3. **A write tool, `stage_place_updates(text)`,** where `text` is a **`BL-REFRESH`** contract, version 1:

   ```json
   {"places": [{"ref": "k3f9a2c1", "name": "…",
     "status":    {"value": "open", "source": "https://…", "quote": "…"},
     "hours":     {"lines": ["Tu-Th 17:30-22:00", "Fr-Sa 17:30-23:00", "Mo closed"], "source": "…", "quote": "…"},
     "website":   {"value": "https://…", "source": "…"},
     "price":     {"value": 2, "source": "…", "quote": "$$"},
     "known_for": {"value": "…", "dishes": ["…"], "source": "…"},
     "ratings":   [{"site": "Tripadvisor", "value": 4.5, "scale": 5, "count": 1203, "url": "https://…"}],
     "nothing_found": false}]}
   ```

   - **Every finding carries its page.** `source` is required and `https`. `quote` is required for status, hours
     and price, at most 300 characters, and in the page's words. A rating carries its own `url`.
   - **Status** is `open`, `temporarily_closed` or `closed` (closed for good).
   - **Hours are lines `WeeklyHoursParser` reads** (OpeningHoursKit). A line it can't read is an error back to the
     chat, never a guess by the app.
   - **`nothing_found`** marks a place the chat looked for and found nothing about. It only updates the refresh
     date, so the queue moves on.
   - **The helper checks the set with the app's decoder** (`BLRefreshContract`). A `ref` that doesn't resolve, or
     resolves to a place whose name doesn't match the `name` sent, is an error. That catches a chat that mixed up
     two places. Errors come back with `isError`, so the chat fixes the set before Jon sees it (Galavant ADR-0052
     D3).
   - **A finding can't clear anything.** A field left out means "no finding", never "remove". There's no way in
     the contract to say "delete", so a refresh can't delete a value.
   - The tool isn't read-only, so ChatGPT asks before calling it.

4. **The chat's rules travel in the server instructions:**
   - the place's own site first, for hours, status and website. An aggregator only when the site says nothing;
   - nothing stated that the page doesn't state: no guessed hours, and no "probably closed";
   - ratings as printed, with the count, from the page that prints them;
   - `known_for` in the chat's own words, two sentences at most. Dishes as the menu or the reviews name them, at
     most five;
   - `nothing_found` rather than a weak finding;
   - if a call fails, print the `BL-REFRESH` text for Jon to paste (ADR-0014 D7).

5. **The review is a diff, made for scanning.** A staged refresh appears in the From Chat banner (M7 S3) as
   "Refresh · 25 places", and opens a review of changes, not the matching review a new place needs. From the top:
   - **A summary line:** "25 places · 31 new facts · 7 changes · 2 flags · 9 unchanged".
   - **Flags**, each one off until Jon taps it, and listed first.
   - **Changes**, each one on: the old value struck through beside the new one.
   - **New facts**, each one on: what we didn't know before.
   - **Unchanged**, folded into one line ("9 places confirmed, nothing new"). Accepting refreshes their dates.
   - **Declined before**, folded at the bottom and off (D6).

   Each place is one compact row: its name, then one plain line per field, such as "Hours: now closed Mondays",
   "Tue opens 17:30 (was 18:00)", "Price: $$", "Tripadvisor 4.5 (1.2k)". The source's host follows each line in
   grey. Tapping a line shows its quote and a link to the page. Toggles work per line and per place.

   **One button, "Accept 38",** applies every line that's on, in one transaction. Its count changes as lines are
   toggled. With no flags, scanning and one tap is the whole review. **Dismiss** discards the set.

6. **What makes a flag.** These start off and need their own tap. Anything that would hide a place, remove what we
   believe, or contradict a better source is a flag:
   - **closed for good, or temporarily closed;**
   - **a day that was open becomes closed,** because it hides the place on that day;
   - **hours that overwrite a hand edit** (ADR-0017 D4: the Mac never does; a person may);
   - **hours that disagree with a reading from the place's own site** in the last 30 days;
   - **the website moves to a different host;**
   - **a rating on the same site falling by a point or more,** which is more often a different place than a real
     drop.

   **Declining is remembered.** A flag or line left off when Jon accepts is recorded with its value. The read
   returns it to the chat, and the same value proposed again starts off, under "Declined before".

7. **How a finding is merged:**
   - **Hours merge day by day.** A day the chat leaves unknown keeps ours, so unknown never erases a known day. A
     merged reading is stored as ADR-0017 stores a website reading: source `website`, the page, and the quote
     (Amendment 1 there). Accepting hours over a hand edit makes them a website reading again, so the Mac may update
     them later.
   - **Status, price, website and known-for replace** the old value, as reviewed.
   - **Ratings are snapshots.** A new rating replaces the older one from the same site, and other sites' stay.
   - **Every accepted value keeps its page, quote and date,** so the detail can show "From tripadvisor.com, Dec 7"
     beside it.

8. **A refresh can be undone.** Accepting writes the set's before-values into the file, which moves to
   `Processed/`. For 14 days, From Chat → Recent shows it with **Undo**. Undo restores each value that still holds
   what the refresh wrote, and leaves alone anything edited since. Its reason is to make **Accept** a cheap tap.

9. **What the app shows:**
   - **On the detail,** after Hours: a **status banner** when a place isn't open ("Closed for good, per their site,
     Dec 7"); then **About**, with price, known for, dishes and ratings, each with its source and date. A menu on
     each item offers **Remove**, which clears it and records it as declined.
   - **On cards and rows,** price and the best-known rating join the existing line ("$$ · Tripadvisor 4.5").
   - **A place closed for good** drops out of the Open filter (ADR-0017 D6) and out of the chat's planning reads.
     Its standing doesn't change: whether to keep it is Jon's call.

10. **Where it's stored:** four synced columns on `places`, pinned in the milestone. `priceLevel` and
   `businessStatus` are real columns, because filters will want them. Everything else, with each value's source,
   quote and date and the declined list, is one versioned JSON column, `dossier`, as `hours` is for `WeeklyHours`.
   A `refreshedAt` column paces the queue. Wendy sees accepted facts. Staged sets are Jon's, as in ADR-0014 D5.

## Considered and rejected

- **The Mac doing it at night with Jon's API key.** It costs money for no gain in quality. The Mac also can't
  politely read the sites that hold ratings, and a chat with web search is better at finding the right page.
- **Writing without review, like the Mac's hours.** ADR-0017 D3 skips review because the Mac reads one known page
  per place. A chat searching the open web can pick the wrong restaurant, so jon-platform ADR-0007 D3 applies, and
  D5's scanning review keeps the cost of reviewing low.
- **One tap per place, or per finding.** With 300 places, nobody would clear that queue. That was ADR-0017's reason
  for no tap, and here it's the reason for one tap per set.
- **"Accept all" that includes flags.** Flags exist to be the lines Jon looks at. Accept includes a flag only when
  Jon has turned it on.
- **Letting the chat clear values.** Every red flag Jon named ("deleting something that should not be deleted")
  begins with a remove. The contract can't express one, and removing stays a hand action on the detail.
- **A synced table of facts, one row per finding.** That would need laws 2 and 3 of jon-platform
  `persistence-and-sync.md` (the single-FK rule and dedupe on read) for what is one place's small set of facts.
  A JSON column, as hours already use, carries the provenance without a second record type.
- **Storing reviews' text.** A rating and count with its page is enough. Copying review text would be heavier,
  stale sooner, and someone else's words.

## Consequences

- **Four new columns on `places`,** permanent once deployed. M11 pins them.
- **M11, Chat refresh,** builds it in three slices. Its review needs M7 S3's inbox on the devices, so M11's last
  slice follows M7 S3.
- **The helper gains one read and one write,** and `find_places` gains the new facts.
- **ADR-0017 Amendment 1** takes the model out of the Mac's nightly hours read.
- **M10's menu and booking links** could come through the same contract as a version 2. M10's ADR decides that.
- **No API cost.** The app makes no model calls for a refresh. Jon's chat subscription pays for the searching.
