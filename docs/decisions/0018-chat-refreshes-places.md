# ADR-0018: Chat refreshes places — a chat reads which places are due, stages what it finds, Jon accepts a diff, and booking openings go on a calendar

*Status: proposed — 2026-12-07. Summary: From time to time, Jon asks a chat in ChatGPT (or Claude) to refresh Bright
Lights. The chat asks the helper on the mini which places are due, looks each one up on the web (the place's own
site and booking page first, then sources like Tripadvisor), and stages what it finds: hours, whether it's still
open, its website, price, what it's known for, ratings, its menu and booking links, and **when reservations open**
("30 days ahead at 9:00", "the same day a month before at 10:00"). Each fact carries the page and the words it came
from. Nothing is written until Jon reviews it. The review is a **diff built for hundreds of places**: a summary of
counts, red flags first and off until tapped, ordinary additions and changes on by default, unchanged places folded
away, and one **Accept** button. A refresh can be undone, and the chat never clears a value. A place with a booking
rule that's pinned to a stay puts a **"Book it" event on a calendar Jon chooses**, at the moment booking opens. The
app makes no model calls for any of it.*

*Extended 2026-12-22 by [ADR-0025](0025-try-for-a-table.md): a restaurant marked Try for a table gets openings (D10) and
an event (D11) for every upcoming stay, without a pin, and a booked table ends them.*

*[Amendment 1](#amendment-1--the-tool-says-its-own-format-and-a-refresh-says-what-it-looked-for-2026-12-23) proposed
2026-12-23, after the first real refresh: the stage tool takes typed arguments, places waiting for review leave the
queue, and a refresh records each field it looked for.*

## Context

Jon, 2026-12-07, on M9's nightly hours read: "I actually have spare tokens currently in the ChatGPT world. And it
could be fun to not only get hours and things, but also to have Chat do a web search and look at TripAdvisor … and
supplement information about these places." On reviewing it: "I don't want to sweat the small changes of a place
when I have 300 of them. So I want to be able to scan some things and then say 'accept all' … or perhaps even see a
human-friendly 'diff' … so I can just see if I think there are any red flags (deleting something that should not be
deleted, etc.)" And on booking: "A key fact for some restaurants would be 'when exactly do reservations become
available' which is typically '30 days before at 9am' or 'the same calendar day as the month before at 10am' … I
*think* it's a separate field(s) such that we could use it to add a reminder to a calendar."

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
- **Booking windows were planned as their own milestone** (`open-questions.md`, 2026-11-30): Galavant ADR-0056's
  `BookingWindowRule`, read by the Mac from the same pages as hours, a deadline in Coming up, and a reminder on
  Jon's iPhone. Galavant's own Amendment (D7) found that a chat supplies the rule better than a scout on the mini,
  and parked the scout. Its rule has four cases: days ahead, monthly (on day D, month N ahead opens), a fixed date,
  and any time. None of them is "the same day, a month before", Jon's second example.
- **The stay plan** (ADR-0008) pins a place to a stay, with or without a day. That's the date a booking is for.
- **The Mac's fetching is polite** (AGENTS.md, ADR-0003 D4): robots.txt, no logins, low rates. Sites like
  Tripadvisor and Yelp generally don't allow automated reading, so the Mac never goes there. A chat's own web
  search, read on Jon's behalf, is a different posture, and it's the one this ADR uses.

## Decision

1. **A refresh is a conversation Jon starts.** No schedule and no app model call. Jon says "refresh Bright Lights"
   (or "refresh the Williamsburg places", or "find booking rules for what's pinned to March") in a chat that has the
   Bright Lights connector. The chat works in batches, reads what's due, searches, stages, and offers the next batch.

2. **A read tool, `places_to_refresh`,** returns up to 10 places by default, and at most 25:
   - **Which places:** any kind, not Not for us. First, places pinned to an upcoming stay with no booking rule
     (a booking found late is the one that costs a table). Then places never refreshed. Then places whose hours are
     still unknown after the Mac tried. Then the oldest refresh. A place refreshed in the last 60 days is skipped
     unless it's in the first group.
   - **Filters:** optional `area` (a Neighborhood label or free text), `list`, `kind` and `stay` (`next`, or a
     stay's dates), as `find_places` takes them.
   - **For each place:** a `ref`, the name, address, website, kind, and **what we know now**, each value with its
     source and date: hours (the seven days' display strings), status, price, what it's known for, dishes, ratings,
     menu and booking links, and the booking rule in words. It also returns what Jon has declined before (D6), so
     the chat doesn't propose it again.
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
     "menu":      {"url": "https://…"},
     "booking":   {"rule": {"kind": "days_ahead", "days": 30, "time": "09:00"},
                   "url": "https://…", "source": "https://…", "quote": "Reservations open 30 days in advance at 9 AM"},
     "nothing_found": false}]}
   ```

   - **Every finding carries its page.** `source` is required and `https`. `quote` is required for status, hours,
     price and a booking rule, at most 300 characters, and in the page's words. A rating carries its own `url`.
   - **Status** is `open`, `temporarily_closed` or `closed` (closed for good).
   - **Hours are lines `WeeklyHoursParser` reads** (OpeningHoursKit). A line it can't read is an error back to the
     chat, never a guess by the app.
   - **A booking rule is one of:**
     - `days_ahead` (`days`, `time`): "30 days in advance at 9 AM";
     - `same_day_months_ahead` (`months`, `time`): "the same date one month before at 10 AM". A date the earlier
       month doesn't have (March 31 back to February) is that month's last day;
     - `monthly` (`day_of_month`, `months_ahead`, `time`): "on the 1st at noon, the following month opens";
     - `fixed` (`at`, a local date and time): "April reservations open March 15 at 10 AM";
     - `any_time`: bookable whenever, no window;
     - `no_reservations`: walk-in only.

     `time` is the restaurant's local time and optional, since some pages don't say. `url` is where to book (Resy,
     Tock, OpenTable, SevenRooms, or the place's own page), and it's optional.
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
   - the place's own site and its booking page first, for hours, status, website and the booking rule. An
     aggregator only when those say nothing;
   - nothing stated that the page doesn't state: no guessed hours, no "probably closed", and no booking rule
     inferred from a calendar that happens to show 30 days;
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
   "Tue opens 17:30 (was 18:00)", "Price: $$", "Tripadvisor 4.5 (1.2k)", "Books 30 days ahead at 9:00 · resy.com".
   The source's host follows each line in grey. Tapping a line shows its quote and a link to the page. Toggles work
   per line and per place.

   **One button, "Accept 38",** applies every line that's on, in one transaction. Its count changes as lines are
   toggled. With no flags, scanning and one tap is the whole review. **Dismiss** discards the set.

   **A place that no longer matches is left out, and the review says so** (2026-12-24). A place merged, deleted or
   renamed since the chat sent the set is listed under **Left out** with the reason, and the rest is accepted. If
   that changes while the review is open, Accept writes nothing, shows the new review, and asks again.

6. **What makes a flag.** These start off and need their own tap. Anything that would hide a place, remove what we
   believe, contradict a better source, or move a booking reminder is a flag:
   - **closed for good, or temporarily closed;**
   - **a day that was open becomes closed,** because it hides the place on that day;
   - **hours that overwrite a hand edit** (ADR-0017 D4: the Mac never does; a person may);
   - **hours that disagree with a reading from the place's own site** in the last 30 days;
   - **the website moves to a different host;**
   - **a rating on the same site falling by a point or more,** which is more often a different place than a real
     drop;
   - **a booking rule that changes one we have,** or that overwrites one set by hand, since it moves a reminder;
   - **a new booking rule from anywhere but the place's own site or its booking page.** A rule from the place's
     own site, or from the booking page's host (Resy, Tock, OpenTable, SevenRooms, or the place's own), is a new
     fact and starts on. A rule from a blog or an aggregator is a guess until Jon looks: a wrong one costs a table.

   **Declining is remembered.** A flag or line left off when Jon accepts is recorded with its value. The read
   returns it to the chat, and the same value proposed again starts off, under "Declined before".

7. **How a finding is merged:**
   - **Hours merge day by day.** A day the chat leaves unknown keeps ours, so unknown never erases a known day. A
     merged reading is stored as ADR-0017 stores a website reading: source `website`, the page, and the quote
     (Amendment 1 there). Accepting hours over a hand edit makes them a website reading again, so the Mac may update
     them later.
   - **Status, price, website, known-for, links and the booking rule replace** the old value, as reviewed.
   - **Ratings are snapshots.** A new rating replaces the older one from the same site, and other sites' stay.
   - **Every accepted value keeps its page, quote and date,** so the detail can show "From tripadvisor.com, Dec 7"
     beside it.

8. **A refresh can be undone.** Accepting writes the set's before-values into the file, which moves to
   `Processed/`. For 14 days, From Chat → Recent shows it with **Undo**. Undo restores each value that still holds
   what the refresh wrote, and leaves alone anything edited since. Its reason is to make **Accept** a cheap tap.

9. **What the app shows:**
   - **On the detail,** after Hours: a **status banner** when a place isn't open ("Closed for good, per their site,
     Dec 7"); then **About**, with price, known for, dishes, ratings, the menu link, and **Booking**: the rule in
     words ("Books 30 days ahead at 9:00", "Walk-in only") with a **Book** button for the link. Each item has its
     source and date. A menu on each item offers **Remove**, which clears it and records it as declined. The booking
     rule also has **Edit**, for a rule Jon knows himself, which marks it as set by hand.
   - **On cards and rows,** price and the best-known rating join the existing line ("$$ · Tripadvisor 4.5").
   - **A place closed for good** drops out of the Open filter (ADR-0017 D6) and out of the chat's planning reads.
     Its standing doesn't change: whether to keep it is Jon's call.

10. **When booking opens, for a stay.** A booking rule alone isn't a date. A place pinned to a stay (ADR-0008) gives
    it one:
    - **Pinned to a day:** booking opens at the rule's moment for that day.
    - **Pinned to the stay with no day:** booking opens at the rule's moment for the stay's first day, the earliest
      table. The line says so: "Opens Feb 12, 9:00, for the 14th onward".
    - **The time zone is the place's,** from its coordinates when the rule is accepted, stored with the rule, and
      New York if that fails. A rule with no time opens at midnight, and its line says "time not stated".
    - **Coming up shows each opening** beside ticket on-sales, soonest first: "Book Lilia · opens Fri 9:00 for Sat
      Mar 14". One already passed shows "Booking open now" until the day itself.
    - `any_time` shows "Book any time" with no date, and `no_reservations` shows "Walk-in only".

11. **Each opening goes on a calendar Jon chooses.**
    - **A device-local setting, off by default:** Settings → **Booking reminders** → a calendar. Jon turns it on
      for one device, his iPhone. Only that device writes events, so two devices never make two of each. Choosing a
      calendar shared with Wendy lets her see them too.
      *(Jon, 2027-01-01: reminders to book go on **My New York calendar** (ADR-0019 Amendment 3) when one is chosen, not on
      the calendar shared with Wendy. The separate choice is only for a device without one.)*
    - **An event per opening:** "Book Lilia (for Sat Mar 14)", 15 minutes long, starting when booking opens, with
      alerts 30 minutes before and at the time. Its URL is the booking link, so tapping it from the alert opens
      Resy. Its notes give the rule in words, the quote and the source page, so a wrong rule shows itself.
    - **The events are computed, not edited** (as Galavant ADR-0056 D3's reminders are). A pure plan gives the
      events that should exist from the pins, the rules and now. The device reconciles: it adds what's missing,
      moves what changed, and deletes what's no longer wanted (an unpinned place, a changed rule, a passed stay).
      It touches only events it made, which it knows by identifiers it keeps on the device. It reconciles at launch,
      when the app comes forward, and after a pin, a refresh or a rule edit.
    - **Openings that have passed** are left on the calendar as history, and new ones aren't made for them.

12. **Where it's stored:** synced columns on `places`, pinned in the milestone:
    - `priceLevel` and `businessStatus` are real columns, because filters will want them;
    - `bookingWindow` is its own column, `PlaceBookingWindow` as JSON (the rule, its time zone, its source, page,
      quote and date), because the stay plan and the calendar read it;
    - `bookingURL` is its own column, because Coming up and the calendar use it;
    - everything else, with each value's source, quote and date and the declined list, is one versioned JSON
      column, `dossier`, as `hours` is for `WeeklyHours`;
    - `refreshedAt` paces the queue.

    The calendar's event identifiers are device-local, never synced. Wendy sees accepted facts. Staged sets are
    Jon's, as in ADR-0014 D5.

13. **The booking rule is lifted into jon-platform.** `BookingWindowRule` and its local date and time types move
    from Galavant into a package, `BookingWindowKit`, with the new `sameDayMonthsAhead` case and its arithmetic. It
    is the trigger in the `SEAM-LEDGER.md` row "Booking window rule and its date arithmetic" ("Bright Lights
    dispatches its booking-window work"). The source, page and quote stay with each app, since Galavant's sources
    (chat, scout) and Bright Lights' (chat, hand) differ. Galavant moves onto the package through its own queue,
    and gains the new case.

## Considered and rejected

- **The Mac doing it at night with Jon's API key.** It costs money for no gain in quality. The Mac also can't
  politely read the sites that hold ratings, and a chat with web search is better at finding the right page.
  Galavant reached the same conclusion for booking rules (its ADR-0056 Amendment).
- **Writing without review, like the Mac's hours.** ADR-0017 D3 skips review because the Mac reads one known page
  per place. A chat searching the open web can pick the wrong restaurant, so jon-platform ADR-0007 D3 applies, and
  D5's scanning review keeps the cost of reviewing low.
- **One tap per place, or per finding.** With 300 places, nobody would clear that queue. That was ADR-0017's reason
  for no tap, and here it's the reason for one tap per set.
- **"Accept all" that includes flags.** Flags exist to be the lines Jon looks at. Accept includes a flag only when
  Jon has turned it on.
- **Every booking rule as a flag,** as the 2026-11-30 direction had it. Most rules come from the place's own page or
  its Resy or Tock page, which is as good a source as there is. Only rules from elsewhere, and changes, need a look.
- **Letting the chat clear values.** Every red flag Jon named ("deleting something that should not be deleted")
  begins with a remove. The contract can't express one, and removing stays a hand action on the detail.
- **A local notification instead of a calendar event,** as Galavant does. Jon asked for a calendar. An event shows
  ahead of time where Jon plans his week, can be on a calendar Wendy sees, and carries the booking link and the
  source. The cost is calendar permission and reconciling events the app made.
- **Writing the opening into the stay plan row as a stored date.** The date is derived from the rule and the pin, so
  storing it would drift when either changes. It's computed wherever it's shown.
- **A synced table of facts, one row per finding.** That would need laws 2 and 3 of jon-platform
  `persistence-and-sync.md` (the single-FK rule and dedupe on read) for what is one place's small set of facts.
  A JSON column, as hours already use, carries the provenance without a second record type.
- **Storing reviews' text.** A rating and count with its page is enough. Copying review text would be heavier,
  stale sooner, and someone else's words.

## Consequences

- **Six new columns on `places`,** permanent once deployed. M10 pins them.
- **M10 is now chat refresh and booking,** in four slices. It replaces the booking-window milestone that
  `open-questions.md` held: the chat finds what the Mac would have read, and the menu and booking links come with
  it. Its review needs M7 S3's inbox on the devices, so M10's third slice follows M7 S3.
- **A jon-platform package,** `BookingWindowKit`, and the `SEAM-LEDGER.md` row marked lifted.
- **The helper gains one read and one write,** and `find_places` gains the new facts.
- **ADR-0017 Amendment 1** takes the model out of the Mac's nightly hours read.
- **Calendar access** on iOS, asked for only when Jon turns Booking reminders on.
- **No API cost.** The app makes no model calls for a refresh. Jon's chat subscription pays for the searching.

## Amendment 1 — The tool says its own format, and a refresh says what it looked for (2026-12-23)

Written after the first real refresh from ChatGPT. It read ten places and staged six, and Jon accepted them.
ChatGPT then wrote up what it wanted changed. This amendment takes what the staged file and the code bear out.

### What the first refresh showed

- **The format was found by trial and error.** `stage_place_updates` takes one string, `text`, and its description
  gives no fields. The format is only in the server instructions, whose one example has a booking rule and no hours.
  The check stops at the first problem, so each mistake cost a call.
- **An unknown field vanished.** Every place carried an `address`. The decoder dropped it and said nothing.
- **Only hours came back.** No place had a status, a price or a booking rule, and nothing said whether ChatGPT had
  looked. Accepting still set `refreshedAt`, so all six left the queue for 60 days.
- **Four places came back with nothing at all.** `nothing_found` exists for them and wasn't used, so they're still due.
- **The quotes fell short of the hours.** Three of the six quoted one line of a longer table. The hours were right when
  checked against the sites, but Jon couldn't have known that from the review.
- **"Offer the next batch" returns the same batch.** The queue reads only the database, and nothing changes there until
  Jon accepts. Found in the code, not in the refresh.

### Decision

1. **`stage_place_updates` takes `places`, typed.** The tool's JSON Schema carries every field, its allowed values, an
   example for the hours lines, and D4's rules beside the field each one governs. The server instructions keep one
   sentence. The helper writes the same `BL-REFRESH v1` file as before, so the inbox, the review and Paste don't change,
   and a chat without the tool prints that contract line followed by the same JSON.
2. **Every problem comes back at once,** each naming its place and field. A set with a problem still stages nothing: one
   corrected call is cheap, and part of a set would give Jon more sets to review. Fields we don't know are
   listed in the result as ignored.
3. **A place waiting for review isn't due.** `places_to_refresh` leaves out places in a waiting refresh file and says how
   many there are. Staging again within the hour replaces an earlier waiting set when the new one covers all its places.
4. **The chat doesn't ask before staging.** ChatGPT already confirms every tool that isn't read-only (D3), and Jon's tap
   in the app is the only write. "Refresh some places" reads a batch, looks it up, stages it and offers the next.
5. **Each field has its own looked-up date.** The chat lists in `not_found` the fields it looked for and couldn't
   establish. Accepting records a date for each field found or not found, in the place's `dossier`. A place is due
   when its status, hours or booking (food and drink only) hasn't been looked up in 60 days. The read says why each
   place is due and which fields to look for. A field the chat never mentions stays due. `not_found` replaces
   `nothing_found` in the tool; files that have it still read.
6. **A note for Jon.** Each place can carry one `note`, at most 300 characters, for what the fields can't say: two pages
   disagree, the place seems to have moved, the site wouldn't load, holiday hours. The review shows it. Nothing stores it.
7. **Nothing found isn't confirmed.** The review counts places whose facts were confirmed apart from places where the
   chat found nothing.
8. **Two loops end.** A place closed for good is never due. A place pinned to a stay without a booking rule comes first
   only until its booking has been looked up in the last 14 days; D2 returned it every time.

### Considered and rejected

- **A date, source, confidence and retry schedule for every field, as records.** One date per field answers "should a chat
  look again?". Values already keep their source and quote. Confidence scored by the model that did the research
  tells Jon less than the page and the quote do.
- **Seven research outcomes.** Found, not found and a note cover them. A confirmed value is a finding equal to ours, which
  the review already folds away.
- **Several sources per value.** One page and its quote is what Jon checks. A second page matters when it disagrees, and
  the note says so.
- **Staging the good places and returning the bad ones.** See 2.
- **Snapshot identifiers and stale-set checks.** The review compares a set with today's data when it opens, so an old set
  can't silently undo a newer edit.
- **A refresh-status tool, paging and coverage over time.** `places_to_refresh` gives the number due and the number
  waiting. The next call is the next page.
- **Date-specific hours.** `WeeklyHours` has no dates, and hours for one holiday are stale by the next stay. The note
  carries them.
- **Changing a name or address from a refresh.** Those come from Maps when a place is matched, and `ref` checks depend on
  the name. A move goes in the note, and Jon fixes the place.
- **Checking the quote against the hours in code.** Sites print times too many ways ("5 to late", "noon") for a check that
  wouldn't reject good hours. The field asks for every hours line and allows 600 characters.
- **The same change for `stage_places`.** It has the same shape and no reported trouble. Do it if this one works.

### Consequences

- No new column and no CloudKit change: the dates live in `dossier`, which stays version 1. A device on an older build
  drops them when it rewrites that place's facts, and the cost is one extra lookup.
- An older build can't read a quote longer than 300 characters and shows that set as unreadable until it updates.

## Amendment 2 — A value travels with its source (2026-12-26)

**Why.** D12 gave status, price and the booking link their own columns and put every source in `dossier`. Sync merges a row
column by column, and the latest edit to each column wins. When two devices change one place's facts before syncing, the
place can end up with one device's price and the other's quote for it.

**Decision**

1. **`dossier` also stores the value each source describes,** for status, price and the booking link, and the app reads the
   value from there. The latest dossier wins whole, so a value and its source always come from the same edit.
2. **The three columns are still written,** for older builds. They can be out of date after a mixed sync, so a later SQL
   filter can't rely on them alone. D12 kept them for filters, but every filter today reads `Place.facts`.
3. **Walk-in only wins over a booking rule** when a row holds both. The rule stays out of the stored values, since its
   own column's JSON already carries its source. Saving Walk-in only still clears that column, so a row holds both only
   after a mixed sync, and the next save clears it.

**The cost.** The earlier edit's ratings, dishes and looked-up dates are still lost. Without those dates the place comes due
again, so a later refresh finds the facts. A Walk-in only set by hand can be lost the same way, and has to be set again.

**Considered and rejected**

- **A column for each fact, with its source inside.** It keeps both edits, but adds about nine permanent columns and a
  Production schema deploy for two people who rarely edit one place in the same few minutes.
- **A synced row per fact.** D12's rejection stands.

**Consequences:** no new column and no CloudKit change. `dossier` stays version 1. An older build that rewrites a dossier
drops the stored values, and that row reads from its columns again.
