# Bright Lights — Product Brief

*Last updated: 2026-12-21. Grew out of [BRAINSTORM.md](BRAINSTORM.md); the facts about sources come from
[sources/SURVEY.md](sources/SURVEY.md).*

## What it is

A private app for **Jon and Wendy** (two users, never on the App Store) for their monthly stays at an NYC apartment,
in north Brooklyn. It follows the venues and presenters they care about (indie rock and pop, stand-up, live
podcasts, talks, Off-Broadway, repertory film) and answers three questions:

1. **Current Visit**, or **Next Visit** between stays: the trip. This stay, or the next one, day by day and on a
   map: what's fixed, what we picked, and is it worth staying an extra day? (M14)
2. **Possible Bookings:** the to-do. What goes on sale, closes or needs booking before the next stay?
3. **When should we come next?** The season, on All Visits: the shape of the next months, and which week holds the
   most things we'd love that are only on then? (M12, M14)

It lays a stay out by day and place but doesn't schedule it: no stops in order, no route, no timing
([ADR-0008 Amendment 3](decisions/0008-the-stay-plan.md#amendment-3--the-trip-the-season-and-the-to-do-proposed-2026-12-19)).
It gives a short menu with deadlines, and Jon and Wendy decide.

## The core loop: sources → listings → screening → reactions

1. **Sources.** About 25 followed venues, presenters and editorial feeds, each with a way to read it: automated or
   manual ([ADR-0004](decisions/0004-one-extraction-engine.md)).
2. **Listings.** The always-on Mac checks the automated sources ([ADR-0003](decisions/0003-the-mac-checks-the-sources.md)).
   Jon covers the rest through **Rounds**, a checklist of sources due for a look that opens each one in the in-app
   browser, which captures listings while he reads ([ADR-0005](decisions/0005-rounds-and-browser-capture.md)).
3. **Screening.** New listings wait in **Events to Review**, or appear right after a capture. A screen lists them with none
   selected. Jon taps the ones worth keeping, and the rest are cleared and never shown again. What's on shows what
   was kept ([ADR-0006](decisions/0006-screening-and-the-taste-record.md)).
4. **Reactions.** Kept listings can become interested, booked, pass, or went, each with an optional note. Reactions
   are shared state. Every decision, clears included, goes into a **taste record** that outlives the listing.

**Stays** frame what's on. A stay is an arrival plus a departure that may be tentative or open, because return flights
may be open-ended.

## Who does what

Jon curates (about 95% at first). Wendy is a full peer as soon as she's invited: she sees everything and can react,
book and edit stays. There's no voting, ownership or private items. The schema is built for sharing from day one
([ADR-0002](decisions/0002-shared-data-model.md)).

## Platforms

iPad first for planning: Possible Bookings, Rounds and the browser. iPhone for use on the go: tonight, tomorrow, and what's
booked. A Mac build exists mainly so the always-on Mac mini can check sources. Decided in
[ADR-0001](decisions/0001-house-stack-and-targets.md).

## In scope for M1

Sources seeded from the survey; automated checks on the Mac; the extraction engine; stays; the "What's on" views
(the visit tab, Possible Bookings); reactions; Rounds and capture in the in-app browser. See
[milestones/archive/M1-whats-on.md](milestones/archive/M1-whats-on.md).

## Later (M2 and beyond)

- **When to come next (M12):** the All Visits screen suggests up to three weeks from what's only on then, scored by the
  app from our reactions and taste counts, with home commitments on the calendar ruling weeks out. A tap adds the
  stay ([ADR-0020](decisions/0020-when-to-come-next.md)).
- **Artists Jon plays:** Vinyl Fever, on the mini, writes the artists Jon plays, and the mini matches them to
  upcoming listings by exact name. A row says "Jon played 214× · Big Thief", and Likely first puts it first
  ([ADR-0022](decisions/0022-artists-jon-plays.md)).
- **Taste (M3):** a screen lists likely keeps first by keep rates, and a model that reads the taste record and
  Jon and Wendy's taste notes suggests keep or clear with a reason. It suggests, and a person still decides
  ([ADR-0010](decisions/0010-taste-suggests-jon-decides.md)).
- **Editorial picks** attached to listings (The New Yorker Goings On RSS first).
- **The apartment** ([ADR-0023](decisions/0023-the-apartment.md)): its location on the household, a house pin on the
  maps, and Near the apartment on Places.
- **Getting home:** the trip's evening shows say the walk or transit time home from the apartment, from venue
  locations in the source registry ([ADR-0024](decisions/0024-getting-home.md)).
- **Chat access** through jon-platform's `MCPServerKit` / `ChatAccessKit`: chat staging is M7 (ADR-0014).
- **The calendar and stays (M11):** a stay's days show what's on one chosen calendar, and on a second one for a
  person's own New York events, both read live. Matches offer to
  mark a listing booked or put a place on a day, and flights offer stays. Only a tap changes anything
  ([ADR-0019](decisions/0019-the-calendar-and-stays.md)).
- **A stay recap:** shows seen, places tried and what was new, list progress and regulars, at the end of each stay.
  Fuller Wrapped-style recaps, and a Beli-style ranking, are ideas in [open-questions.md](open-questions.md).
- **Inviting Wendy**, TestFlight, and the CloudKit Production schema.
- **Share sheet:** a place from Apple Maps, a contact card or a web page, and search on the map
  ([ADR-0016](decisions/0016-map-search-and-the-share-sheet.md)). A shared web page can also be added as an event, checked in the app
  before it lands ([ADR-0016 Amendment 1](decisions/0016-map-search-and-the-share-sheet.md#amendment-1--share-an-event-proposed-2027-01-02)).
- **Places:** a map and an ideas list of anything worth going to, with a shared check sheet (to try, tried, not
  for us), seasonal places like the Christmas windows, and a food filter for lunch or dinner
  ([ADR-0007](decisions/0007-places-and-the-check-sheet.md)).
- **Lists (M5):** a published list such as the Times' 100 best restaurants, imported from the in-app browser.
  Every entry is a place, and the list keeps its ranks and our shared score on it, "31 of 100"
  ([ADR-0011](decisions/0011-place-lists.md)). **On several lists** gathers the places on two or more, the most
  lists first (Amendment 6).
- **Crowd lists (M13):** a chat reads a discussion, such as a Reddit thread of favorite bites, and stages it as a
  list sorted by how many people recommended each place, with what to order there
  ([ADR-0014 Amendment 4](decisions/0014-chat-stages-places.md)).
- **Pictures and labels (M6):** places get pictures, as Galavant's ideas do, and labels: facets such as Neighborhood
  and Cuisine, plus loose labels such as "takeout" ([ADR-0012](decisions/0012-place-pictures.md),
  [ADR-0013](decisions/0013-facets-and-labels.md)).
- **Chat staging (M7):** a chat reads our labels and stages places for review, with labels from our own vocabulary
  ([ADR-0014](decisions/0014-chat-stages-places.md)).
- **Lenses (M8):** saved ways of browsing places, such as "Chinese takeout", with shelves and a score
  ([ADR-0015](decisions/0015-place-lenses.md)).
- **Opening hours (M9):** read from each place's website by the Mac at night where the site publishes them, the rest
  found by a chat refresh (M10), corrected by hand, and filtered to what's open on a day ([ADR-0017](decisions/0017-opening-hours.md)).
- **Chat refresh and booking (M10):** now and then, a chat looks up the places that are due (hours, still open or
  not, price, what they're known for, ratings, menu and booking links, and when reservations open) and stages what
  it finds. Jon scans a diff with the flags first and accepts it in one tap. A place pinned to a stay puts a "Book
  it" event on Jon's calendar at the moment booking opens ([ADR-0018](decisions/0018-chat-refreshes-places.md)).
- **The stay plan:** each stay's days and a "this stay" list, holding booked shows, pinned places and errands from
  a shared Reminders list ([ADR-0008](decisions/0008-the-stay-plan.md)).

## Out of scope

- No server: the Mac mini is Jon's own device running the app (ADR-0003).
- No working around CAPTCHAs, paywalls, logins or 403s. A blocked source becomes a manual check.
- No ticket buying or inventory. Listings link out.
- No social layer, no App Store, no Android or web.
- No catalog of the city. Only followed sources are read.
