# M10 — Chat refresh and booking

*Architect, 2026-12-07. Arc: from places whose facts come only from the Mac's reading of their own sites and Jon's
hand, to places a chat refreshes now and then (hours, whether they're still open, price, what they're known for,
ratings, menu and booking links, and when reservations open), each fact carrying its page, reviewed by Jon as one
diff with the flags first and accepted in one tap, and to a "Book it" event on Jon's calendar at the moment booking
opens for a place pinned to a stay. It replaces the booking-window milestone `open-questions.md` held.
Decision: [ADR-0018](../../decisions/0018-chat-refreshes-places.md), with [ADR-0017 Amendment 1](../../decisions/0017-opening-hours.md#amendment-1--the-mac-reads-structured-hours-only-a-chat-refresh-finds-the-rest-2026-12-07).
The repo is public, so every fixture uses invented places and pages.*

## Slice ledger

- [x] **S1** — What we know about a place
- [x] **S2** — The refresh tools
- [x] **S3** — The changes review
- [x] **S4** — When booking opens, on a calendar

Each slice is one dispatch, in this order.

**Where it runs.** S1 needs M9 S1 (hours) and, for the Open filter, M9 S3. S2 needs only M7 S2's helper. S3 needs
M7 S3's inbox on the devices. S4 needs S1 and the stay plan, but not S3: a rule entered by hand gets a calendar
event too. Proposed order: after M7 S3, ahead of M7 S4 and M8, since the chat's planning reads (M7 S4) get better
with these facts. Jon sets the order when he merges this plan.

**Merges:** S1 adds synced schema, so Jon merges it and deploys the columns to Production. The architect merges S2
to S4, and S1's jon-platform PR, on approve.

**The chat helper.** S1's migration is one the installed helper doesn't know, so after S1 is on the mini, Jon runs
`install-mcp-helper` there. S2 and S3 change the helper too.

## The schema, all of it, pinned now

**Migration "Add place dossier vN"**, where N is the next free version when S1 is dispatched (v15 is M9's hours).
Six nullable columns on `places`:

| Column | Type | Notes |
| --- | --- | --- |
| `businessStatus` | TEXT | `open`, `temporarilyClosed` or `closed`; nil when nothing is known, read as open |
| `priceLevel` | INTEGER | 1–4, shown as $ to $$$$; nil when unknown |
| `bookingWindow` | TEXT | `PlaceBookingWindow.encoded()`, JSON; nil when no rule is known |
| `bookingURL` | TEXT | where to book; nil when unknown |
| `dossier` | TEXT | `PlaceDossier.encoded()`, JSON; nil when empty |
| `refreshedAt` | TEXT | when a refresh of this place was last accepted, including one that found nothing |

**`PlaceDossier`, version 1** (a `Codable` value in `BrightLightsSchema`, with `"v": 1` in the JSON and an unknown
version read as empty, never thrown):

- `knownFor`: text and its source;
- `dishes`: up to five names and their source;
- `ratings`: snapshots, one per site, each with `site`, `value`, `scale`, `count`, `url` and `seenAt`;
- `menuURL` and its source;
- `walkInOnly`, true when a source says there are no reservations;
- `sources` for `businessStatus`, `priceLevel`, `websiteURL` and `bookingURL`: each a page, a quote and a date;
- `declined`: what Jon turned down, as field, value key and date, so a repeat starts off (ADR-0018 D6).

**`PlaceBookingWindow`** (in `BrightLightsSchema`): `rule` (`BookingWindowKit.BookingWindowRule`), `timeZoneID`,
`source` (`chat` or `hand`), `sourceURL` and `quote` (both nil for `hand`), and `foundAt`. Its initializer makes a
`hand` window with a page impossible, as `PlaceHours` does.

A source is `{url, quote?, at}`. `Place` reads the status, price, booking URL and dossier columns through one value,
`PlaceFacts`, so a status can't exist without its source. Add all six columns to `cloudkit-expected-fields.txt`.

## S1 — What we know about a place

### Goal

The booking rule lifted into jon-platform, the columns, the values, and the display, with **Remove**. Nothing fills
them yet, except tests and a debug seed.

### The work

**A — `BookingWindowKit` (jon-platform PR first)**

1. A new package, `packages/BookingWindowKit`, holding Galavant's `LocalDate`, `LocalTime`, `LocalDateTime` and
   `BookingWindowRule` with `opening(forMealOn:mealTime:in:now:)`, and their tests. No dependencies. Galavant's
   `BookingWindow` (source, quote, scout) stays in Galavant.
2. **A new case, `sameDayMonthsAhead(Int, releaseTime: LocalTime?)`**: the meal's date moved back that many
   months, clamped to the earlier month's last day (March 31 back one month is February 28 or 29). It encodes as
   kind `sameDayMonthsAhead` with `months`, so Galavant's existing rows still decode.
3. **`BookingWindowRule.summary`**, plain words: "30 days ahead at 9:00", "Same day a month before at 10:00", "The
   1st at 12:00 opens the next month", "Opens Mar 15 at 10:00", "Any time". A rule with no time says "time not
   stated".
4. The `SEAM-LEDGER.md` row "Booking window rule and its date arithmetic", marked lifted, naming both apps.
   Galavant's move onto the package, which gains it the new case, is queued in Galavant's `NEXT_UP` or backlog,
   not done here.

**B — The app**

5. The migration, `PlaceDossier` and `PlaceFacts` (pinned above). `PlaceOperations` gains
   `removeFact(_:for:now:)`: clears one fact (status, price, known for, dishes, or one site's rating), records it
   in `declined`, and sets `updatedAt`. It also removes the booking rule and the booking and menu links.
6. **The detail.** A **status banner** at the top when `businessStatus` isn't open: "Closed for good, per their
   site, Dec 7" or "Temporarily closed, per yelp.com, Dec 7", with the page as a link. After Hours, an **About**
   section: price, known for, dishes, then ratings ("Tripadvisor 4.5 of 5 · 1,203 reviews"). Each line has its
   source's host and date in the caption style the Hours section uses, and a context menu with **Remove**. Then the
   menu link, and **Booking**: the rule's `summary` (or "Walk-in only") with a **Book** button for `bookingURL`.
   The section is absent when there's nothing in it.
7. **The hours caption names the host** (ADR-0017 Amendment 1-D3): "From their site, Dec 6" when the page's host
   is the place's website host, otherwise "From tripadvisor.com, Dec 7". `www.` is ignored on both sides.
8. **Cards and rows** (`PlaceFactsSummary`, pure, tested): price, then the rating with the most reviews, joined
   with " · " ("$$ · Tripadvisor 4.5"). A place closed for good shows "Closed for good" instead of its hours line.
9. **Closed for good leaves the Open filter** (ADR-0018 D9): `PlaceFilter.open` excludes `closed`, but not
   `temporarilyClosed`. If M9 S3 hasn't landed, this item moves to whichever of the two lands second.

### Tests

- In `BookingWindowKit`: Galavant's tests, plus `sameDayMonthsAhead`: an ordinary date, March 31 back to February
  in a leap year and not, January back across the year, a release time across a daylight-saving change, and each
  `summary` form. A Galavant-encoded rule of every old kind still decodes.
- `PlaceBookingWindow` round-trips, and a `hand` window can't carry a page.
- `PlaceDossier` round-trips; an unknown version and malformed JSON read as empty.
- `PlaceFacts` round-trips through the row, and a status without a source can't be built.
- `removeFact`: each kind clears and records a declined entry; removing one site's rating keeps the others.
- `PlaceFactsSummary`: nothing; price only; rating only; both; two ratings picks the larger count; closed for good.
- The hours caption: own host, `www.` on one side, another host.
- `PlaceFilter.open` with `closed` and `temporarilyClosed`.

### Done when

- A's PR has merged in jon-platform and B is built on it.
- Tests pass, the build is green through `quiet-run`, SwiftLint is clean, and the six fields are in
  `cloudkit-expected-fields.txt`.

### S1 device pass

Deploy the six `places` columns to Production, then run `install-mcp-helper` on the mini. On a TestFlight build
seeded through the debug menu with an invented dossier on one place:
1. The detail shows About with price, known for, dishes, two ratings and a booking rule, each with its host and
   date. **Book** opens the booking link.
2. Remove one rating: it's gone on the iPhone within a minute or two, and the other stays.
3. In ChatGPT, `find_places` still answers.

## S2 — The refresh tools

### Goal

ADR-0018 D2 to D4, in the helper: a chat reads which places are due and stages a checked `BL-REFRESH` set into the
inbox. Nothing shows on the devices until S3.

### Decisions pinned in this plan

1. **`PlaceRefreshQueue.next(places:plan:now:filter:limit:)`**, pure, in `BrightLightsPlaces`: standing not Not
   for us. Order: pinned to a stay that hasn't ended, with no `bookingWindow` and not walk-in only, by the stay's
   start; then never refreshed (by `createdAt`); then hours unknown with `hoursCheckedAt` set (the Mac tried); then
   oldest `refreshedAt`. Outside the first group, a place refreshed in the last 60 days is skipped. Default limit
   10, at most 25. The `stay` filter keeps only places pinned to that stay.
2. **`ref`**: the first eight characters of a base-32 SHA-256 of the place's UUID string. The helper resolves a
   `ref` by computing it for every place, and two places sharing one is an error naming both (it won't happen at
   our size, and it must not fail silently if it does).
3. **`BLRefreshContract`** in `BrightLightsPlaces`: a line `BL-REFRESH v1`, then the JSON in ADR-0018 D3. At most
   25 places, and each place needs at least one finding or `nothing_found: true`, not both. Every `source` and
   rating `url` is `https`. `quote` is required for status, hours and price, at most 300 characters. `price` is
   1–4. `known_for` is at most 300 characters, and there are at most five dishes and at most six ratings. A
   `booking.rule` is one of ADR-0018 D3's six kinds with its fields in range (`days` 0–365, `months` 1–12,
   `day_of_month` 1–31, `months_ahead` 0–12, `time` as `HH:mm`, `at` as a local date and time), and needs `source`
   and `quote`. `no_reservations` maps to the dossier's `walkInOnly`, the others to a `BookingWindowRule`.
   `hours.lines` must each parse with `WeeklyHoursParser`. Errors are written for a chat to act on ("place
   k3f9a2c1: hours line 2, 'Tues-Thurs 5:30-10', doesn't parse; use 'Tu-Th 17:30-22:00'"). A missing contract
   line is a warning, as in `BL-PLACES`.
4. **Name check.** After resolving a `ref`, the place's name and the sent `name` must match after
   `PlaceLabel.normalized`-style folding, or one must contain the other. If not, the error names both.
5. **`places_to_refresh(area?, list?, kind?, stay?, limit?)`**: per ADR-0018 D2, with each current value's source
   host and date, the booking rule as its `summary`, and `declined` as field and value. A place pinned to a stay
   says which stay and day, so the chat knows booking is what matters there. Read-only.
6. **`stage_place_updates(text)`**: decode and check; any error returns `isError` and stages nothing. Otherwise it
   stages the text unchanged with `HandoffInbox`, extension `blrefresh`, named "Refresh <date> <n>". It returns
   `{staged: "25 places · 4 nothing found", next: "Jon reviews them in Bright Lights → Places → From Chat. Offer
   the next batch."}`.
7. **`find_places`** gains each place's status, price, known for, ratings (site, value, count), and booking rule
   summary and link.
8. **Server instructions** gain ADR-0018 D4's rules and one worked `BL-REFRESH` example with invented places, which
   must decode. The first 512 characters still name every tool.

### Tests

- `PlaceRefreshQueue.next`: Not for us excluded, the 60-day boundary (and its exception for pinned places), the
  four tiers in order, a walk-in-only pinned place not in the first tier, the filters, the limit and its cap.
- `ref`: stable across runs, and a forced collision is an error.
- `BLRefreshContract`: a valid set, with each booking kind; each rule in item 3 failing with a message naming the place; `nothing_found`
  with a finding; a missing contract line as a warning.
- The name check: an exact match, a folded match ("Café Invented" against "Cafe Invented"), containment, and a
  mismatch.
- Through the server, with a temporary inbox and an invented store: `places_to_refresh` output; a valid set writes
  one `blrefresh` file whose text is the input; an invalid one writes nothing and returns `isError`.
- The instructions' first 512 characters name every tool, and the worked example decodes.

### Done when

- Tests pass, both builds and the helper's are green through `quiet-run`, and SwiftLint is clean.

### S2 device pass

On the mini, `install-mcp-helper` from `main`. In ChatGPT: "Refresh five Bright Lights places, including what's
pinned to the next stay." ChatGPT calls `places_to_refresh`, searches, and asks before `stage_place_updates`, and at
least one place comes back with a booking rule and its quote. The inbox holds one `.blrefresh` file. Ask it
to stage a deliberately wrong hours line: it gets the error and fixes it.

## S3 — The changes review

### Goal

ADR-0018 D5 to D8: a staged refresh opens as a diff Jon can scan, with flags first and off, everything else on,
and one **Accept**. Accepting writes in one transaction and can be undone for 14 days.

### Decisions pinned in this plan

1. **`RefreshDiff`**, pure, in `BrightLightsPlaces`: from a decoded set, the current places and `now`, it gives
   one `RefreshPlaceDiff` per place, each holding `RefreshLine`s. A line has a field, an old and a new value, the
   source host, a quote, a **kind** and a **starts on** flag. The kind is one of:
   - `flag(FlagReason)`: starts off. The reasons are ADR-0018 D6's six;
   - `change`: starts on;
   - `addition`: starts on;
   - `unchanged`: no line. The place counts as confirmed;
   - `declinedBefore`: starts off, folded.
   A place whose only lines are flags and declines still has its confirmed refresh date written on accept, unless
   Jon dismisses the set.
2. **Hours diff by day** (`WeeklyHoursChange`, pure): merge per ADR-0018 D7 (a day the chat leaves unknown keeps
   ours), then compare day by day. It writes plain sentences: "Now closed Mondays", "Tue opens 17:30 (was
   18:00)", "Sun now open, Dinner 17:00–22:00", and "Hours for Wed, Thu" when nothing was known for those days.
   Three or more changed days collapse to "Hours changed on 4 days", which expands on tap. A day going from open to
   closed makes the whole hours line a flag.
3. **The flags, exactly:** status `closed` or `temporarilyClosed` when ours is open or unknown; a day open in ours
   and closed in theirs; hours over `hoursSource == hand`; hours disagreeing on any day with a `website` reading
   from the place's own host whose `hoursReadAt` is within 30 days; a `websiteURL` host change (`www.` ignored); a
   rating on the same site down by a fifth of its scale or more; a booking rule different from ours, or over a
   `hand` rule; a new booking rule whose `source` host is neither the place's website host nor `bookingURL`'s host
   nor one of `resy.com`, `exploretock.com`, `opentable.com`, `sevenrooms.com` (`www.` ignored).
4. **The review screen**, `RefreshReviewView` on `RefreshReviewModel`, opened from the From Chat banner's set
   list (M7 S3) for a `blrefresh` file:
   - the summary line ("25 places · 31 new facts · 7 changes · 2 flags · 9 unchanged");
   - sections Flags, Changes, New facts, then a folded "9 places confirmed, nothing new" and a folded "Declined
     before". A place with lines in two sections shows in the first of them, with all its lines;
   - each place row has its name, then its lines, each with a toggle, the old value struck through for a change,
     and the source host in secondary text. Tapping a line's text shows the quote and the page link in a sheet;
   - a place toggle in the row's header turns all its lines on or off;
   - the toolbar's primary action is **Accept N**, where N counts the lines that are on, and confirmed places when
     N is 0 ("Confirm 9"). **Dismiss** is secondary. Neither asks again: Undo is the safety.
5. **Accept** (`PlaceRefreshOperations.apply` in `BrightLightsPlaces`), in one transaction:
   - each line that's on writes its field per ADR-0018 D7, with its source, quote and `now`;
   - each line that's off is added to `declined`;
   - every place in the set gets `refreshedAt = now`;
   - the before-values of every field written are returned. The model writes them into the file as a `before`
     object, then moves it to `Processed/` (`ChatAccessKit`).
6. **Undo.** From Chat gains **Recent**: processed refreshes from the last 14 days, each with **Undo**. Undo
   restores a field only if it still equals what the refresh wrote, reports how many were skipped because they
   changed since ("2 changed since, kept"), and removes the declined entries the refresh added. After Undo, the
   item reads "Undone" and can't be undone twice.
7. **Paste.** From Chat → Paste accepts `BL-REFRESH` text as well as `BL-PLACES`, telling them apart by the contract
   line or, if it's missing, by the JSON's shape.

### Tests

- `RefreshDiff`: an addition, a change, an unchanged place, each flag reason, a booking rule from the place's own
  site and from resy.com starting on, a declined repeat, and a place with
  both a flag and an addition.
- `WeeklyHoursChange`: unknown days keep ours, each sentence form, the collapse at three days, and open to closed
  as a flag.
- `apply`: lines on and off, `declined` written, `refreshedAt` for every place including `nothing_found`, hours
  over a hand edit becoming `website`, and the before-values returned.
- Undo: a clean restore, a field edited since (kept and counted), declines removed, and a second Undo refused.
- Paste: both contracts, with and without the contract line.

### Done when

- Tests pass, the builds are green through `quiet-run`, and SwiftLint is clean.

### S3 device pass

On TestFlight on the iPad, with the mini's helper current:
1. In ChatGPT, refresh 10 places. Bright Lights shows "From Chat · Refresh · 10 places".
2. The summary line's counts match the sections. Every flag starts off and every other line starts on.
3. Tap a line: the quote and the page open. Turn one change off, then **Accept**.
4. The accepted facts show on the detail and the cards, on the iPhone too, and the turned-off change is under
   "Declined before" when the chat proposes it again.
5. From Chat → Recent → **Undo**: the values return, and a fact edited by hand in between is kept.
6. Tell the architect how long the review took, and any line whose wording made a change hard to judge.

## S4 — When booking opens, on a calendar

### Goal

ADR-0018 D10 and D11: for each place with a booking rule pinned to a stay, Coming up shows when booking opens, and
one device keeps a "Book it" event on a calendar Jon chooses. A rule can also be entered by hand.

### Decisions pinned in this plan

1. **`BookingOpening`**, pure, in `BrightLightsPlaces`: from a place's `PlaceBookingWindow`, its plan item (stay,
   optional day, optional meal) and `now`, the moment booking opens: for the day if there is one, else for the
   stay's first day, through `BookingWindowRule.opening(forMealOn:mealTime:in:now:)` in the window's time zone. A
   meal maps to a time for the call (lunch 12:00, dinner 19:00, else none). It returns the moment, whether it's
   for a day or "onward", and whether it has passed. `anyTime` and walk-in only return no moment, and so does a
   stay that has ended.
2. **The time zone** is resolved when a rule is accepted or entered: `CLGeocoder.reverseGeocodeLocation` on the
   place's coordinates, its placemark's time zone, else `America/New_York`. It's stored in `timeZoneID` and never
   resolved again unless the rule changes.
3. **Coming up** gains a booking row per opening that hasn't passed by more than the stay's start: "Book Lilia ·
   opens Fri 9:00 for Sat Mar 14" (or "for the 14th onward"), soonest first, mixed with on-sales by date. A passed
   opening reads "Booking open now". Tapping it opens the booking link, or the place when there's none. The time is
   shown in the device's time zone, with the place's zone named when they differ ("9:00 New York").
4. **The rule editor**, on the detail's Booking row: **Edit** opens a short form, a kind picker (Days ahead, Same day
   N months before, On a day each month, A fixed date, Any time, Walk-in only) and the fields that kind needs,
   plus the booking link. Save writes source `hand`. Follow jon-platform `swiftui-forms.md`.
5. **The calendar setting**, device-local `@Shared(.appStorage("brightLightsBookingCalendar"))` holding a calendar
   identifier, nil when off. Settings → **Booking reminders**: off by default, and turning it on asks for full
   calendar access (`requestFullAccessToEvents`, since reconciling reads the events it made back) and then offers
   the writable calendars.
6. **`BookingCalendarPlan.desired(openings:now:)`**, pure: one event per opening that hasn't passed, keyed by place
   and stay. Title "Book <place> (for <day>)" or "(for the <date> onward)", start at the opening, 15 minutes,
   alerts at −30 minutes and 0, URL the booking link, notes the rule's summary, the quote and the source page.
7. **`BookingCalendarClient`**, a dependency over EventKit with a live and a test value: fetch events by
   identifier, save, remove. The reconciler compares `desired` with the events whose identifiers it keeps in a
   device-local map (key to event identifier): adds what's missing, updates what changed, removes what's no longer
   desired unless it has passed, and drops identifiers whose events are gone (deleted by Jon, which it doesn't
   recreate for the same opening). It runs at launch, on coming forward, and after a pin, an unpin, a refresh is
   accepted, or a rule is edited, on the device whose setting is on.

### Tests

- `BookingOpening`: each rule kind, pinned to a day and to a stay, a lunch and a dinner pin, a passed opening, an
  ended stay, a time zone different from the device's, and no time stated.
- `BookingCalendarPlan.desired`: titles for a day and "onward", the alerts, URL and notes, passed openings left
  out.
- The reconciler against a test client: add, update on a changed rule, remove on unpin, a passed event kept, an
  event deleted by hand not recreated, and a second run with nothing to do.
- The editor model: each kind's fields, and Save writing `hand`.

### Done when

- Tests pass, the builds are green through `quiet-run`, and SwiftLint is clean.

### S4 device pass

On TestFlight on the iPhone:
1. Settings → Booking reminders: allow calendar access and choose a calendar.
2. Give a place a hand rule, "30 days ahead at 9:00", and pin it to a day of the next stay. Coming up shows "Book
   … · opens … 9:00 for …", and the calendar has the event at that moment, with the link and the rule in its notes.
3. Move the pin to another day: the event moves. Unpin it: the event is gone.
4. Pin a place to the stay with no day: the event reads "for the <first day> onward".
5. On the iPad, with the setting off, Coming up shows the same row, and no second event appears.
6. Tell the architect whether the alert came at the right time, and whether the 30-minute lead suits.
