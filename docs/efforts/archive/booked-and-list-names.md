# Effort — What's booked, and our names on lists

Status: Ready
Summary: The sidebar reads Next Visit, All Visits (was Stays), Possible Bookings (was Coming up), then the rest. Anything on the calendar during a stay counts as booked, so All Visits says "3 booked · 1 option", and Possible Bookings drops its second list of the stays. A list shows a place under our name, and says "Listed as …" only when the list's name is really different. Editing an entry offers ★, ★★ and ★★★ to tap, and it opens from the place too. A long list title stays in its column instead of running over the map. Then a second PR: a booking in a show with several nights remembers our night, so it lands on its day in the stay, and the chat can find a show by name. That one adds a synced field to reactions, and Jon deploys it.

**Implements:** [ADR-0008 Amendment 5](../../decisions/0008-the-stay-plan.md), [ADR-0011 Amendment 7](../../decisions/0011-place-lists.md) and
[ADR-0002 Amendment 3](../../decisions/0002-shared-data-model.md). Two dispatches, one PR each, S1 first. S1 changes no schema. Every fixture is invented.

- [x] **S1** — What's booked, and our names on lists
- [ ] **S2** — Which night we're going

## What Jon saw (iPad, 2026-12-30)

- **Coming up** said "1 option" for Feb 23–Mar 1, a stay with several bookings on the shared calendar. Its stay lines never read the
  calendar. Stays' header has the same gap: `StayGlance.summary` counts as booked only listings with a Booked reaction, though the
  day boxes below it show the calendar's events.
- **The two screens blur.** Jon: "I keep getting Stays and Coming Up somewhat conflated." They're five rows apart in the sidebar, their names
  could each mean the other, and Coming up lists the stays again.
- **A list row** read "arthur" after Same place as… joined it to our Arthur. `PlaceListRow` prints `entry.nameAsListed`, so the
  place's own name never shows, and a hand edit lasts only until the next re-import writes the printed name back.
- **The star** can't be typed: the iPad's keyboard has no ★.
- **A long list title** ran over the map: the large navigation title spans both columns.

## S1 — What's booked, and our names on lists

### Three screens, named for what they hold

1. **The sidebar's order** (iPad and Mac): Next Visit, All Visits, Possible Bookings, Places, Lists, Events to Review, Capture, Settings.
   - `.stays` is titled **All Visits**, and `.comingUp` is **Possible Bookings**, in the sidebar and as the screen's title. **Next visit** and
     **Current visit** become **Next Visit** and **Current Visit**, to match. The enum's cases, raw values and symbols don't change.
   - iPhone keeps its tabs, their order and More's order. Possible Bookings' tab item reads **Bookings**, which fits. Its screen has the full title.
   - `BookingOpening.laterNightsNote` says "See Possible Bookings." Everything else that says "stay" (Add stay, Add to stay) stays: a visit to a
     restaurant is already **Log visit**.
2. **Possible Bookings loses its stay lines.** It keeps Deadlines, Trying for a table, Show everything and the passed count. `ComingUpStay` and its test go.
   UI tests that open a stay from `coming-up-stay-…` open it from its card in All Visits.

### What's booked

3. **Anything on a calendar we read, on a stay's days, is booked.** `StayGlance`'s **booked** count is worked out from the timeline rows and unmealed places
   that `days(…)` already builds, before they lose their identity. It's:
   - a calendar event, counted once however many days it covers;
   - a listing we marked Booked (Went doesn't count, as now);
   - a place with a matching calendar event, or whose `TableOutcome` for the stay is `.booked`.

   An event merged with its listing or place is one thing. Two kinds of event don't count: an all-day one covering three days or more, which
   names the trip ("NYC") and still shows in the day boxes, and Bright Lights' own reminders to book, which the projection already leaves out.
   A place counted as booked leaves the **places** count, and a kept listing that an event matches leaves the **options** count, here and in its day box.
4. **All Visits' header** still says "3 booked · 9 options · 2 places", now with that count, whether the departure is booked, tentative or open.
5. **The event's offer stops saying Mark booked,** since the event already is. It says **Link to Invented Show** and does what it does today: marks that
   listing Booked, so the taste record, the chat and Wendy's phone know which show it was. It still waits for a tap (ADR-0019 D5).

### Our names on lists

6. **`PlaceListRow`'s headline is the place's name,** in its accessibility label too. When the two names really differ, a caption under it
   says "Listed as Invented Name". They don't differ when one name's words appear in a row inside the other's, ignoring case, accents,
   punctuation and a leading "The". Whole words only: "Bom" isn't in "Bombay Kitchen". One pure, tested function in
   `BrightLightsPlaces` decides.
7. **The dossier's Lists section** drops its name line ("15. Arthur") unless the names differ by the same rule, and then says "Listed as …".
   The rank is already in the badge above it.
8. **`PlaceListProjection` sorts by the place's name** where it now sorts current entries by the printed one (unranked, equal ranks, equal
   mentions). *Formerly on the list* and the import review keep the printed name.
9. **`nameAsListed` stays the re-import key,** still written by every import. The form's footer becomes "Only used to find this entry when
   the list is updated. The app shows the place's own name."

### The star, and the title

10. **`ListEntryEditor` has ★, ★★ and ★★★ buttons under Rating.** A tap fills the field, and a tap on the one that's set clears it. They show when the
   list's current entries have no ratings, or any contains ★, so an Infatuation list of 8.4s doesn't get them. All three places that open the
   form pass the list's ratings. Typing still works.
11. **Edit Entry… also opens from the dossier:** a context menu on each entry in the Lists section. A crowd list's entry has it too, as its row does.
12. **At regular width on iPad, a list's title is the first thing in its own column,** in full, wrapping. The bar shows no title there. iPhone and
    Mac don't change. This is `PlaceListDetailView`, so On several lists gets it too. `.toolbar(removing: .title)` with inline display mode is the
    likely way: check that the UI tests' `app.navigationBars[listTitle]` still resolves. If it doesn't, give the column's title an identifier
    and move those checks to it.

**Tests.** Package:

- booked: a calendar event with no match counts; a three-night hotel stored as one timed event counts once; a two-day all-day event counts once, and a
  three-day one doesn't count; an event matched to a Booked listing is one; a matched place and a `.booked` table each count and
  leave the places count; Went doesn't count; a Bright Lights reminder doesn't count; a kept listing with a matching event
  is one booked and no option;
- names: "arthur" and "Arthur", "Invented Bakery" and "Invented Bakery Greenpoint", "The Café" and "Cafe" don't differ; "Bom" and "Bombay
  Kitchen" do;
- sort: unranked and crowd ties follow the place's name; a re-import still finds an entry whose place has another name;
- the sidebar's order and titles; every `AppScreen` is still in the sidebar once, and in the phone's tabs and More once.

UI:

- `StaysUITests`: `testComingUpListsDeadlinesBeforeStays` becomes a check that Possible Bookings has its deadlines and no stay line. With an invented calendar
  event and no Booked listing, the stay's `stay-summary-…` in All Visits says "1 booked" (run it on today's code first and see it fail). The Mark booked
  test follows its new title.
- `PlacesAndListsUITests`: a list row whose entry is printed in lowercase shows the place's name; Edit Entry… → ★★ → Save → the row's label ends
  "· ★★".

**Done when:** those pass, `scripts/verify` is green, and closeout has run.

**Device pass:** (feel) TestFlight, iPad, then a look at the iPhone's tabs. The sidebar reads Next Visit, All Visits, Possible Bookings → All Visits →
Feb 23–Mar 1 says how many things are booked, and the number looks right against the calendar → Possible Bookings lists no stays.
Lists → Michelin → the row reads "Arthur" → long-press → Edit Entry… → tap ★ → Save → the row and the place show ★. Open the r/FoodNYC
list → its whole title sits above the list and the map is clear. Tell the architect whether you miss the stays in Possible Bookings, whether
"booked" counts anything it shouldn't, with its title, and whether any "Listed as" line is noise.

**At merge, the architect** changes the old screen names in `device-passes.md`'s gates, so they match the build they'll run on.

## S2 — Which night we're going

**What Jon saw (2026-12-30).** Jon asked the chat for dinner before Bill Burr. Jon's ticket is for Wed, Feb 24 at 7:30 PM. The app has the show as one run,
Feb 24–28, from the New York Comedy Festival, marked Kept. The Beacon's own page gave only Thursday and Friday, which aren't
Jon's night. Marking the run Booked wouldn't have helped:

- `Reaction` has nowhere to put a night, and `StayPlanProjection.bookings` skips any listing with a `closesAt`.
- A calendar event can't match a run: `matchingCandidates` compares the event's time with the run's opening midnight.
- The chat looked in March, didn't find it, and said the app didn't have it. `find_listings` searches only by date.

### The night

1. **`Reaction.attendsAt`**, a nullable date in a new migration. At exactly midnight in New York it's a night with no stated time, as for a
   listing (ADR-0004 A2 D1). `upsertForListing` keeps the stored night when a run goes from Booked to Went, or when Booked or Went is saved
   again without one. Any other reaction clears it. A listing that isn't a run never stores one.
2. **One function gives a listing as we're attending it:** for a run whose latest reaction is Booked or Went with a night, a copy that starts then
   and has no `closesAt`. Every other listing comes back unchanged. The copy is for reading and is never written to `listings`. Use it in:
   - `WhatsOnProjection`'s items and `StayPlanProjection.bookings`, so the show is on its day, leaves the running group, and has no "Closes"
     deadline;
   - `StayCalendarProjection`, so an event at that time matches it;
   - `StayRecap`, and the taste record's times, so a past stay's recap has it on the right day.

   S1's booked count, the stay cards and the chat's `get_stay` then follow with no code of their own. Check each in a test.
3. **Booked on a run asks which night.** A sheet with the run's days, and a time that's off until Jon turns it on. It opens on the first day of the run
   that's in a stay and not past, else the first day not past. **Save** stores the night, and **Not sure yet** marks it Booked with none, which
   shows as it does today. Every place that can mark a listing Booked goes through it: `ListingRow`'s swipe and menu, and the detail.
   The detail then has **Your night**, which reopens the sheet.
4. **The calendar can answer instead.** A timed event on a day inside a picked run that has no night matches when the run's title or first performer is in
   the event's text. The venue alone isn't enough, as for a `.day` show. Its **Link to…** stores the event's start as the
   night, with no sheet. A run already Booked with no night gets the same offer.

### The chat

5. **`find_listings` takes `title`:** words that must all be in the title or the performers, ignoring case and accents. With it, the window is every
   upcoming day unless `from` or `to` is given, the 62-day limit doesn't apply, and listings with no reaction are included. The instructions say:
   to find a show by name, search by title, and never guess its month.
6. **`get_stay` says what it can't see:** its description says calendar events aren't included, so something missing from a day may still be on
   Jon's calendar. It also says that when a show's venue is a festival, the show's `room` is what to pass to `near`.

**Tests.** Package:

- the migration; the night kept from Booked to Went and cleared by Kept; none stored on a single performance;
- a booked run with a night is on that day of its stay and not in `running`, has no "Closes" deadline, and counts as booked; without one it's as today;
- a night with no time reads "time not stated";
- calendar: an event naming the performer inside the run offers Link to… and stores 7:30 PM; the venue's name alone doesn't match; an event outside
  the run doesn't; once stored, the event and the show are one row;
- recap: Went with a night is in the stay that holds the night, live and from the taste record;
- `BrightLightsMCP`: `title` finds a run two months out with no dates given, by performer, unreacted; `get_stay` has the booked run on its day with its time.

UI, `StaysUITests`: a kept run inside the stay → Booked → pick its second day → Save → the show is on that day of the trip.

**Done when:** those pass, `scripts/verify` is green, and closeout has run. **Schema deploy:** `reactions.attendsAt` goes in
`cloudkit-expected-fields.txt`. The architect imports it to Development at review, and Jon deploys to Production before the next TestFlight build.

**Device pass:** (risk) After the schema deploy and the mini's install, TestFlight on the iPad and Wendy's phone. All Visits → Feb 23–Mar 1 → Bill
Burr → Booked → Wed, Feb 24, 7:30 PM → Save → it's on Wednesday, on Wendy's phone too. In a new ChatGPT chat, ask "Where should we eat before Bill
Burr?" → it finds the show without a month, names the Beacon and 7:30, and gives walking minutes.

## Out of scope

- Reading ticket emails, and a chat staging a booking (`open-questions.md`).
- Two nights of one run. The second is a note.
- Splitting a festival's run into nights when its page doesn't list them.
- Bookings on days with no stay (`open-questions.md`).
- Renaming a place to match a list, or the reverse.
- Why the Michelin reading missed Arthur's star. A re-import that reads no star keeps the one set by hand (ADR-0011 Amendment 3 D2).
