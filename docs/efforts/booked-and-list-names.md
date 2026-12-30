# Effort — What's booked, and our names on lists

Status: Ready
Summary: Coming up's line for a stay says what's already planned, calendar events included, and names the first two. Stays' header counts the same way. A list shows a place under our name, and says "Listed as …" only when the list's name is really different. Editing an entry offers ★, ★★ and ★★★ to tap, and it opens from the place too. A long list title stays in its column instead of running over the map. No schema change.

**Implements:** [ADR-0008 Amendment 5](../decisions/0008-the-stay-plan.md) and [ADR-0011 Amendment 7](../decisions/0011-place-lists.md).
One dispatch, one PR. Every fixture is invented.

- [ ] **S1** — What's booked, and our names on lists

## What Jon saw (iPad, 2026-12-30)

- **Coming up** said "1 option" for Feb 23–Mar 1, a stay with several bookings on the shared calendar. `ComingUpStay.upcoming`
  builds its plan with no places or pins, never reads the calendar, and returns only an option count. Stays' header has
  the same gap: `StayGlance.summary` counts as booked only listings with a Booked reaction, though the day boxes below it show the
  calendar's events.
- **A list row** read "arthur" after Same place as… joined it to our Arthur. `PlaceListRow` prints `entry.nameAsListed`, so the
  place's own name never shows, and a hand edit lasts only until the next re-import writes the printed name back.
- **The star** can't be typed: the iPad's keyboard has no ★.
- **A long list title** ran over the map: the large navigation title spans both columns.

## S1 — What's booked, and our names on lists

### What's planned

1. **One count, in `StayGlance`, used by both screens.** It works from the timeline rows and unmealed places that `days(…)` already builds, before
   they lose their identity. **Planned** is:
   - a calendar event, counted once however many days it covers;
   - a listing we marked Booked (Went doesn't count, as now);
   - a place with a matching calendar event, or whose `TableOutcome` for the stay is `.booked`.

   An event merged with its listing or place is one thing. An all-day event covering three days or more isn't counted: it names
   the trip ("NYC"). It still shows in the day boxes. A place counted as planned leaves the **places** count.
2. **Stays' header** says "3 planned · 9 options · 2 places" in place of "2 booked · …".
3. **Coming up's stay line** has the title, then "3 planned · 1 option", then the first two planned titles in day order and "+1 more":
   "Invented Show · Dinner at Invented Table · +1 more", at most two lines. A zero part is left out, and with neither the line says
   "Nothing planned yet". "Here now · " still comes first on the current stay. The identifier doesn't change.
4. **Coming up reads the calendars as Stays does:** `readCalendarPair` over `StayCardCalendarSpan`, with the same dismissals, reread when a
   chosen calendar changes and when the app becomes active. Share that code; don't copy it. `readBookingEvents` stays separate, since it
   looks at every calendar. If a chosen calendar can't be read, Coming up shows the problem line that Stays shows.
   `ComingUpStay` keeps choosing which stays show and in what order.

### Our names on lists

5. **`PlaceListRow`'s headline is the place's name,** in its accessibility label too. When the two names really differ, a caption under it
   says "Listed as Invented Name". They don't differ when one name's words appear in a row inside the other's, ignoring case, accents,
   punctuation and a leading "The". Whole words only: "Bom" isn't in "Bombay Kitchen". One pure, tested function in
   `BrightLightsPlaces` decides.
6. **The dossier's Lists section** drops its name line ("15. Arthur") unless the names differ by the same rule, and then says "Listed as …".
   The rank is already in the badge above it.
7. **`PlaceListProjection` sorts by the place's name** where it now sorts current entries by the printed one (unranked, equal ranks, equal
   mentions). *Formerly on the list* and the import review keep the printed name.
8. **`nameAsListed` stays the re-import key,** still written by every import. The form's footer becomes "Only used to find this entry when
   the list is updated. The app shows the place's own name."

### The star, and the title

9. **`ListEntryEditor` has ★, ★★ and ★★★ buttons under Rating.** A tap fills the field, and a tap on the one that's set clears it. They show when the
   list's current entries have no ratings, or any contains ★, so an Infatuation list of 8.4s doesn't get them. All three places that open the
   form pass the list's ratings. Typing still works.
10. **Edit Entry… also opens from the dossier:** a context menu on each entry in the Lists section. A crowd list's entry has it too, as its row does.
11. **At regular width on iPad, a list's title is the first thing in its own column,** in full, wrapping. The bar shows no title there. iPhone and
    Mac don't change. This is `PlaceListDetailView`, so On several lists gets it too. `.toolbar(removing: .title)` with inline display mode is the
    likely way: check that the UI tests' `app.navigationBars[listTitle]` still resolves. If it doesn't, give the column's title an identifier
    and move those checks to it.

**Tests.** Package:

- planned: a calendar event with no match; a three-night hotel stored as one timed event counts once; a two-day all-day event counts once, and a
  three-day one doesn't count; an event matched to a Booked listing is one; a matched place and a `.booked` table each count and
  leave the places count; Went doesn't count; the titles come in day order;
- names: "arthur" and "Arthur", "Invented Bakery" and "Invented Bakery Greenpoint", "The Café" and "Cafe" don't differ; "Bom" and "Bombay
  Kitchen" do;
- sort: unranked and crowd ties follow the place's name; a re-import still finds an entry whose place has another name;
- `upcomingTripLinksCountOptionsAndRespectTheHorizon` still covers the horizon, the order and the options.

UI:

- `StaysUITests`: in `testComingUpListsDeadlinesBeforeStays`, the stay's line contains "planned" and an invented calendar event's title. Run it
  first against today's line and see it fail.
- `PlacesAndListsUITests`: a list row whose entry is printed in lowercase shows the place's name; Edit Entry… → ★★ → Save → the row's label ends
  "· ★★".

**Done when:** those pass, `scripts/verify` is green, and closeout has run.

**Device pass:** (feel) TestFlight, iPad. Coming up → the Feb 23–Mar 1 line says how many things are planned and names two → Stays → its card has the
same count. Lists → Michelin → the row reads "Arthur" → long-press → Edit Entry… → tap ★ → Save → the row and the place show ★. Open the r/FoodNYC
list → its whole title sits above the list and the map is clear. Tell the architect whether "planned" counts anything you wouldn't, with its title, and
whether any "Listed as" line is noise.

## Out of scope

- Bookings on days with no stay (`open-questions.md`).
- Renaming a place to match a list, or the reverse.
- Why the Michelin reading missed Arthur's star. A re-import that reads no star keeps the one set by hand (ADR-0011 Amendment 3 D2).
