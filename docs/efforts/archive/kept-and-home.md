# Effort — What we kept, and the weeks at home

Status: Ready
Summary: An event we kept shows by name on its day in All Visits, and one that no visit covers shows at the end of Possible Bookings instead of disappearing. Between visits, All Visits has a small row for each week, home or away, under a line like "33 of 38 days at home". On the trip's map, picking a day changes its pins from the weekday to the time, and a booked show is pinned at its venue. Nothing synced changes.

**Implements:** [ADR-0008 Amendment 7](../../decisions/0008-the-stay-plan.md#amendment-7--what-we-kept-and-the-weeks-at-home-proposed-2027-01-01). [ADR-0026](../../decisions/0026-the-look.md) still
governs the look: amber means booked and nothing else, and color is never the only sign.

- [ ] One dispatch, one PR, one commit per item, in this order.

The rules go in the package, with tests; the views only draw them. Every day is a New York day. No schema change, no model. Every fixture is invented.

## 1. Possible Bookings: Not during a visit

- **What's in it.** `WhatsOnProjection` gains `outsideVisits`: items whose reaction is kept, interested or booked, that are still on (`isOn`), and that no stay covers. A stay covers
  a listing when `stayListings` would show it on the trip, so the extra day after a tentative or open departure counts, and so does a run open on any day of the stay. Share that
  rule, don't write it twice. Covered duplicates (`CoveredListing`) stay out, as elsewhere.
- **No 60-day limit.** `WhatsOnScreen.allListings` cuts at 60 days, so give this group the uncut listings. Show everything and the deadlines keep their limit.
- **One row per listing.** `PossibleBookings` gains `outsideVisits` and leaves out any listing already in Opening or Closing. `isEmpty` counts the new group.
- **The row** is a `BookingRow`: date tile, title, then a detail made in `BookingRowText`. The parts, joined by " · ": "Booked" if it is; the badge (Sold out, Cancelled) if there is one;
  the venue; "through Jan 18" for a run; and, when it's within three days of a stay, "2 days after Feb 23–Mar 1" or "1 day before …" (`StayWindows.title`; the nearest stay, and the
  later one on a tie). A run that has already opened has its closing date on the tile.
- Tapping opens the listing. It has the swipes and menu the other listing rows have (`ListingActions`), so Pass takes it off.
- **Last on the screen,** above Show everything's weeks. By date, then title. Over six rows, show six and a "Show all 14" button that expands it in place.

## 2. All Visits: options by name

- `StayGlance.Day.optionCount` becomes `options: [Option]` (title, time, badge), ordered by time, with the same filter for ones a calendar event matches. A listing with no stated time has none.
- In the cell, after what's scheduled: "Option" or "Options" in the style "1 option" has today, then each one as a single text, "8 PM The Hypotheticals", at the day's `.subheadline`, regular weight, two lines
  at most. Every option shows, with no "+N more". On a lit day use `Theme.onLit`, never the accent.
- VoiceOver: "…; 2 options: 8 PM The Hypotheticals, 9:30 PM Invented Comic".
- Under the days, in secondary `.subheadline`, only when there's something to say, and two lines at most each: "On all week: Imaginary Paintings, Invented Film Series" from `plan.running`, and
  "If you stay through Fri, Mar 6: …" from `plan.extraDay`. Both are the trip's own headings.
- The stay's line keeps "4 options". The card still opens the trip wherever it's tapped.

## 3. All Visits: the weeks between

- **`WeeksBetween`**, in `BrightLightsPlaces`, takes the stays, `AwayTrips.trips`, today and a calendar, and returns the gaps. A gap is the days covered by no stay, from today to the first
  stay still ahead, and from one stay to the next. There's none after the last stay, and none of zero days.
- A gap has its home days, its total days, and its weeks. Weeks run Monday to Sunday, cut to the gap. A week has its first and last day, seven slots (home, away, or outside the gap), and the trips in it
  with the days each covers that week.
- A trip that overlaps a stay counts only for its days in the gap. Two trips on one day make one away day.
- **The view** replaces `AwayTripRow`, in the same place: between the stays' cards, on the page's background, one list section per gap.
  - First, "33 of 38 days at home" in `.subheadline`, primary.
  - Then a row per week, about 28 points tall at the default text size, with no separators (lower the list's minimum row height for these rows): the dates ("Mar 2–8") in a column of fixed, scaled width; seven small dots
    under each other from row to row, so a partial week leaves gaps where the visit is; then the words.
  - A home day is a dot filled with the accent. An away day is a hollow ring in secondary. Never amber.
  - The words: "Home" in primary. For a week with a trip, its name in secondary, one line, with the weekdays when it isn't the whole week: "Imaginary Ski Trip, Thu–Sun". Two trips are joined by " · ".
  - At accessibility sizes the dots go and the words wrap under the dates.
  - VoiceOver reads a week as one element: "March 2 to 8, home", or "March 9 to 15, Imaginary Ski Trip, Thursday to Sunday, 3 days at home".
- **When the shared calendar isn't read** (`CalendarRead` isn't `.events`), there are no gaps to draw: home can't be told from away. The message about the calendar is already at the top.

## 4. The trip's map: times on a picked day

- `StayTripMap.Pin` gains `time: String?`: `TripText.time` of its row's time, or the meal's title for a place with a meal and no time. An all-day event, and a place with neither, have none.
- With a day picked, that day's pins show `time`, or the weekday when there's none. The other days' pins stay dimmed with their weekday. With All days, every pin shows `dayCode`, as now. The pin's VoiceOver value is
  the weekday, then the time.
- On the iPhone, the bar under the map adds the time to its second line.
- **A booked show gets a pin.** `.booking(item, event)` uses the event's coordinates first, then `Source.venueLocation(for:)` for the listing's source. `pins` takes the sources to look it up. With no event, the target is
  `.event("booking|<listing id>")`, the ID its row already has, so tapping the pin scrolls to the row. A cancelled show gets no venue pin.
- That row gets the selected background the other rows have. On the iPhone the bar for that target opens the listing: today the bar finds only calendar events, so the new pin would have none.

## Tests

Package:

- **`outsideVisits`:** kept, interested and booked are in; no reaction, went, pass and cleared are out; the extra day, and a run that overlaps a stay by one day, are out; one 100 days ahead is in; one in Opening or
  Closing isn't repeated. The detail text at 1, 3 and 4 days from a stay, before and after, and with a tie.
- **`StayGlance`:** options by name and in order, without the one a calendar event matches. `StayGlanceTests` has two expectations on `optionCount`; rewrite them to titles.
- **`WeeksBetween`:** before the first stay; between two; during a stay (the gap starts after it); back-to-back stays; a gap starting and ending midweek; a trip across two weeks; two trips on one day; a trip that overlaps a stay;
  a gap across the March clock change; across New Year.
- **`StayTripMap`:** a dinner and a show on one day have their times; a meal with no time; a booked show at a registry venue, and at a source with no location; an event's own coordinates win; a cancelled show.

UI, in `StaysUITests`:

- `testStaysShowsSummaryAndDayOptions` expects a label ending "; 1 option". It now names Fictional Stay Option.
- New: a kept show on a day no stay covers is under Not during a visit, and passing it takes it off.
- New: with the invented calendar, All Visits shows a week of Home and a week naming an invented trip, above the stay's card. Add the trip to the calendar fixture behind its own launch argument.
- `testPossibleBookingsListsDeadlinesWithoutStays` expects no label with the stay's title, and a near-a-stay detail has one. Its seeds shouldn't make that row; if they do, move the seed, not the assertion.

## Done when

Those pass, `scripts/verify` is green, and closeout has run.

**Device pass:** (feel) iPad, then iPhone, between stays, shared calendar chosen. All Visits → the weeks to the next stay show, home and away, and the count is right → each stay's days name what we kept. Possible Bookings →
Not during a visit → what we kept for other dates is there. Next Visit → tap a day with a dinner and a show → both are on the map with their times → All days → the weekdays are back. Tell the architect whether a busy stay
is too tall, whether a week says Home when we were away (and what was on the calendar), and whether Not during a visit is too long. Take those out of the **M15 visits and bookings** gate: whether you miss the day colors,
and whether a busy stay gets too tall.

## Out of scope

- Pinning options on the map.
- Finding a trip that's only a flight or a single day on the calendar. `AwayTrips` decides what a trip is, and doesn't change.
- A new reaction for "would go, but away", and offering a stay around an event (`docs/open-questions.md`).
- The mini, chat access, and the Mac build's calendar.
