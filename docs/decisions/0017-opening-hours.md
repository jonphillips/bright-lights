# ADR-0017: Opening hours — read from a place's website by the Mac, shown and filtered everywhere

*Status: proposed — 2026-12-06; Amendment 1 (the Mac reads structured hours only) proposed 2026-12-07. Summary: A place gets opening hours, stored as Galavant's `WeeklyHours`, which keeps
unknown apart from closed and can say "open Tuesday" without times. The Mac mini reads them from the website of each
food, drink and coffee place at night, about once a month per place, and writes them with the page and the words they
came from. Jon or Wendy can correct them by hand, and the Mac never overwrites a hand edit. Places and lists can be
filtered to what's open on a day. `WeeklyHours` and its parser are lifted into a jon-platform package. This is the
hours part of what was M9. Booking windows and menu and booking links stay behind it.*

## Context

Jon, 2026-12-06: "I think I also want to do a better job putting in open days of the week." Asked whether the
nightly read planned for M9 would fill them, he chose to move the hours part of M9 up rather than enter days by hand.

What exists:

- **No hours at all.** A place has `meals` (ADR-0007 D4), which says what it serves, not when. M7's server
  instructions tell a chat it has no hours and must say so.
- **The M9 direction** in `open-questions.md`: hours as Galavant's `WeeklyHours` in a permanent column, filled on
  the Mac at night with a source link and quote on each finding.
- **Galavant has every piece.** `GalavantSchema/WeeklyHours.swift` stores seven `DayHours` values (`closed`,
  `unknown`, or `open` with service periods, each a meal, a clock interval or both) as JSON in one text column.
  `WeeklyHoursParser` turns schema.org `openingHours` lines into it with no model. `HoursExtractor` is the model rung
  for sites that print hours with no markup, and it extracts only what's stated. Galavant's `Meal` has the same four
  cases as Bright Lights' `Meal`.
- **The Mac already fetches politely** (ADR-0003 D4): robots.txt through `RobotsRules`, a second between requests,
  no logins, no getting around a challenge. `PlacePictureFinder` already reads a place's website.

## Decision

1. **Hours are `WeeklyHours`,** in new columns on `places`:
   - `hours`: the encoded value, nil when nothing is known;
   - `hoursSource`: `website` or `hand`;
   - `hoursSourceURL` and `hoursAsPrinted`: the page and the words the hours came from, for a website reading;
   - `hoursReadAt`: when the hours were last read or edited;
   - `hoursCheckedAt`: when the Mac last tried, found or not, which paces the next try.

   **Unknown is never closed.** A day the source doesn't mention stays unknown, and every filter treats unknown as
   possibly open. A wrong "closed" hides a place, and a wrong "maybe" costs a glance.
2. **`WeeklyHours` and its parser are lifted into jon-platform,** with their own `Meal`, which Bright Lights maps to
   its own by raw value. It's the second app with the same value type, and the same shape is behind the booking
   window row in `SEAM-LEDGER.md`. Galavant moves onto the package through its own queue. The model rung's prompt
   and reply parsing go with it, taking page text rather than Galavant's `ParsedPage`.
3. **The Mac reads hours at night,** after the source checks and in the same runtime, holding the same lease:
   - **Which places:** food, drink and coffee, not Not for us, with a website, and with hours that aren't from a hand
     edit.
   - **How often:** a place never tried comes first. After that, a place is tried again when `hoursCheckedAt` is over
     30 days old. At most 25 places a night, so a pass stays short and polite.
   - **How:** the website's home page. If it has no hours, at most one more page on the same host whose link text or
     path says hours, visit, location, contact or about. The page's schema.org `openingHours` or
     `openingHoursSpecification` comes first, through the parser. If there are none, the model reads the page text
     and returns only what it states.
   - **What it writes:** the hours, the page, the words, and the times, directly, with no tap to accept. A wrong hour
     is cheap and visible, and it carries its source. That's unlike a booking release (open-questions), which stays
     a tap when its turn comes. If nothing is found, only `hoursCheckedAt` changes, and older hours are kept.
4. **A hand edit wins.** Editing hours sets `hoursSource` to `hand`, and the Mac never touches those hours again.
   **Read from website again** clears that flag and queues the place for the next night.
5. **Hours show wherever a place does:** a line on the card and the Places row ("Closed Mon, Tue" or "Open today
   17:00–23:00"), and a full week in the detail with the source ("From their site, Dec 6", linking the page) or
   "Edited by hand".
6. **Places and lists filter by what's open:** an **Open** menu with Any, Today and each weekday. With a meal chosen,
   it asks whether that day serves the meal, using the periods' meal labels or clock times. Unknown passes, and the
   row says "Hours unknown". A chat's place reads (ADR-0014) include the hours, and the instruction that says there
   are none goes.

## Considered and rejected

- **Days by hand first.** Jon chose the nightly read. The editor still exists, for corrections.
- **Days only, as a seven-bit set like `meals`.** "Open tonight before the show" needs times, and a second column
  would follow within a milestone.
- **A tap to accept each reading,** as ADR-0013 does for labels. Labels have the vocabulary drift problem, and a
  thousand places' hours, re-read monthly, would be a queue nobody clears.
- **Hours from Apple Maps.** As far as we know, MapKit's public API doesn't give opening hours. If S1's
  first step finds that it does, the architect revisits this before S2.
- **Copying Galavant's types into this app.** Two copies of a parser drift, and the booking windows that follow
  need the same lift.

## Consequences

- **Six new columns on `places`,** permanent once deployed. M9 S1 pins them.
- **A jon-platform package,** `OpeningHoursKit`, with a `SEAM-LEDGER.md` row marked lifted.
- **What was M9 splits.** M9 is now opening hours, and it runs next. Booking windows and menu and booking links
  become **M10**. (Amendment 1: a chat refresh finds them instead, ADR-0018.)
- **`meals` stays hand-set.** ADR-0007 D4 allowed deriving it from website hours. Whether hours should fill it is
  decided after M9 has run for a while.

## Amendment 1 — The Mac reads structured hours only; a chat refresh finds the rest (2026-12-07)

Written with [ADR-0018](0018-chat-refreshes-places.md). Jon, 2026-12-07: he has spare ChatGPT capacity, and a chat
that searches the web can find hours, and more, for the places whose sites don't publish them in a form code can
read. D3 had the Mac send those pages to a model on Jon's API key. The cost was small, but the chat does the same
job better, from more sources, at no API cost.

1. **The Mac reads only structured data.** D3's "How" keeps the home page, the one extra page and the schema.org
   `openingHours` or `openingHoursSpecification` through the parser. The step where "the model reads the page
   text" goes. A page without structured hours is nothing found: `hoursCheckedAt` changes and nothing else does.
   The Mac's nightly hours read makes no model calls.
2. **The places it can't read wait for a chat refresh.** ADR-0018's `places_to_refresh` puts places whose hours are
   still unknown after the Mac tried ahead of places that are merely due.
3. **A chat's hours are stored as a website reading.** `hoursSource` stays two values, `website` and `hand`.
   `website` means "read from a published page", and `hoursSourceURL` says whose. The caption names the page's
   host ("From their site, Dec 6" when it's the place's own website, otherwise "From tripadvisor.com, Dec 7").
   D4 is unchanged: the Mac never touches hand hours. Jon accepting a chat's hours over a hand edit (an ADR-0018
   flag) makes them a website reading again.
4. **The place's own site wins.** When the Mac later finds structured hours on the place's own site, its reading
   replaces a chat's, as it would replace an older reading of its own.
5. **`OpeningHoursModel` stays in jon-platform** (PR #268 lifted it) for Galavant, whose `HoursExtractor` it came
   from. Bright Lights doesn't call it.

**Considered and rejected:** keeping the model step as a fallback behind the chat. Two paths that each write hours
from free text would need rules for which one wins, for a few dollars a month.

**Consequences:** M9 S2 loses the model step, its stub test, and the "found by the model" count in the check
report. No schema change.
