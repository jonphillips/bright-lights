# Effort — Owed device passes lose the steps a test can prove

**Status:** Ready · **Summary:** Fifteen of the 22 owed sittings include steps that pass or fail on one device with
local data. Each such step gets a test that asserts it, or cites one that already does. Once every listed step in a
sitting is covered, the sitting shrinks to what only a device in Jon's hand proves. No app code changes. The
2026-12-12 triage already merged passes into sittings, so the line count stays at 22. What shrinks is the time each
sitting takes. Two dispatches, by test area.

**Implements:** jon-platform `docs/agent-collaboration.md` § Device gates, Keeping the list short ("A step a test can
prove leaves the gate", jon-platform #381). Model: yes-chef's `gates-to-tests` brief. Branch per `start-dispatch`.
**Origin:** Jon, 2026-12-21: "I don't want us to artificially prune device passes that need doing … let's see how
many passes we can eliminate with tests."

## Decisions pinned in this plan

1. **Use the test layer that fits.** Logic goes in `BrightLightsLibrary/Tests/` or `BrightLightsMCP`'s tests. A model
   with its bindings goes in `BrightLightsTests/`. A step that only shows through the UI goes in the UI-test class
   for the screen it opens first, using `BrightLightsUITestCase`'s helpers (`docs/verification.md` § Bright Lights
   gotchas).
2. **Cite or write, claim by claim.** For each lettered claim, either cite an existing test whose assertion is that
   claim (file and line), or write one. A test that covers the area but doesn't assert the claim doesn't count.
   **Every fixture is invented** because the repo is public. Shape it like the gate's data: a saved place with a 7 PM
   reservation event stands in for Le Crocodile, and a far venue stands in for Bowery Ballroom.
3. **A claim the code fails is a finding, not a fix.** If a new test fails against `main`, don't change app code.
   Leave that test out, keep the line unchanged, and list the claim under **Findings** in the PR body with the failure.
4. **A line changes only when all of its claims are covered.** Then replace it with its **Remaining** text, exactly.
   The line's closing parenthetical ("Replaces …", "Includes …", "The chat halves of …") and its links stay as they
   are. A line with any uncovered claim stays unchanged. Add one `DONE-LOG.md` entry per dispatch that lists each
   shortened line and the tests that cover it.
5. **Seeding stays small.** A claim is uncovered when reaching its state would need more than seeding in the test
   or the UI-test launch: a new dependency seam over EventKit, MapKit or WebKit, or a change to app code. Keep its
   line and say why in the PR. Invented rows in the `#if DEBUG` `seed…UITestData` functions, or a new launch argument
   for them, in `BrightLights/BrightLightsApp.swift` are seeding, not app code. `TravelTimeClient` is already a seam. The calendar claims below use
   `StayCalendarProjection` and `StayCalendarSuggestions`, which are library types.

## Unchanged

with-Wendy, share-extension, capture-pages, near-me, union-hall, settings-panes and trip-map-labels. Their steps are
sync with Wendy or between devices, real web pages, real location, the mini's nightly pass, the Mac's Settings window,
or MapKit drawing.

## Dispatch 1 — Places, lists and chat

| Line | Claims a test must assert |
| --- | --- |
| chat-sitting | (a) Importing a staged set from From Chat lands its places as to try. (b) BL-PLACES text pasted in From Chat → Paste opens the same review as the staged file for that set. (c) Accepting a staged refresh, hand-editing one accepted value, then Recent → Undo restores the values from before the refresh and keeps the hand edit. |
| crowd-lists | (a) Closing and reopening a set's review keeps completed matches. (b) An imported crowd list sorts by mentions and marks repeats 6+, and a place's row shows `<list> · 6+` with its dish line. (c) Staging more of a thread already imported: saved places match at once, counts only rise, the same list remains, and no entry is marked left. |
| lists | (a) Deleting a separate page list keeps its places. (b) Add page to list… shows the new page's entries with none leaving, and after import the list holds both pages and scores every place. (c) Updating one page of a two-page list removes nothing from the other. (d) A hand rating from Edit Rating… survives a re-import that brings ★, ★★ and ★★★ ratings. (e) Same place as… keeps one place with both places' visits, standing, stars and blurb. (f) Add a place… to a page with a rating and blurb updates the row and the score. |
| places-dossier | (a) On the iPad, tapping a second row swaps the dossier to that place. (b) In portrait, a row opens the dossier as a sheet with Close and Edit hittable. (c) With the dossier open in landscape, rotating to portrait keeps the same place open. (d) Tapping the leading, middle and trailing parts of Add to list… opens its menu. (e) Names sort ignoring a leading "The" (an invented "The Four Horsemen"-style name files under its second word), the same in Places, Lists and Sources. |
| several-lists | (a) On several lists orders places by how many lists they're on, most first, and each row names its lists with ranks and ratings. (b) Not yet leaves only untried places. (c) Map shows the same places. (d) The chat tool for places on several lists not yet tried returns the same places in the same order. |
| the-apartment | (a) Near the apartment → Within ½ mi lists places within ½ mi, nearest first, with distances. (b) Turning on Near me turns the apartment chip off. (c) Removing the apartment removes the trip map's house pin and the chip. |
| getting-home | With a stub `TravelTimeClient`: (a) a show whose walk home is 20 minutes or less reads "N min walk home", and a longer one reads "N min home by transit". (b) Getting home shows walking and transit, "leaving about" two hours after the start. (c) A place's From the apartment shows both. |

Remaining text:

- **chat-sitting:** `- **chat-sitting:** (risk) ChatGPT on the iPad, after the mini's helper install below. Stage five invented Sichuan places in Flushing → get_vocabulary runs first, stage_places asks first, and the result reports matched and new labels; correct a new label to an existing one and stage again → tell the architect, who checks the inbox holds one file. Ask for the BL-PLACES text with the tunnel stopped → it arrives. Ask where to eat before the booked show on its day → it names the venue, walking minutes and list mentions. Ask "What lists do we follow?" → Greenpoint is named once. Ask for a Monday dinner → it reports hours and unknown days. Refresh five real places, one pinned to the next stay → it asks before staging, and at least one booking rule comes with its quote; tell the architect, who checks the refresh file. Bright Lights on the iPad → From Chat → the refresh is there to accept.`
- **crowd-lists:** `- **crowd-lists:** (risk) After the install below, ChatGPT on the iPad. Stage the r/FoodNYC thread, using its own /comments/ URL, with neighborhoods → the Places banner counts upward within a minute → open the set → From Chat shows the crowd header, counts, quotes and dishes, matched rows fill in and the rest show Searching Maps… with progress → let matching finish, fix rows to check, and import list → Lists shows it beside the Times list.`
- **lists:** `- **lists:** (risk) TestFlight on iPad, and Wendy's phone for one step. Capture Michelin page 2 → Import list → Add page to list… → Michelin → Import → Michelin holds both pages. Long-press an unrated one-star row → Edit Rating… → type ★ → Save → the row and the place card show ★. Open the Michelin copy → Edit → Same place as… → keep the original → Wendy's phone shows it once. Open each Eater and both Infatuation lists → tap the header link → the page opens in the browser → re-import → Eater rows show paragraphs and Infatuation rows full write-ups → import and open a place → the full text shows. Re-import the NYT 100 → the review shows 100 entries with no missing ranks, and the list holds 100. Report any entry that leaves unexpectedly.`
- **places-dossier:** `- **places-dossier:** (feel) TestFlight, iPad, then iPhone. Places → tap a row → the dossier floats over the map and the list stays visible. Tap a pin → it enlarges and its row scrolls into view. Tap an off-map row → its pin pans into view. Pan, edit, save and close → the map stays usable. Select Greenpoint, Williamsburg and Food · Dinner → the map frames the remaining pins. Tap a labeled place on a list → under the photo come its kind and neighborhood, other labels, Known for and list write-ups, before hours. Open a list and a lens → the same dossier and framing. On iPhone, tap a row → a half-height sheet; tap another behind it → the content swaps. Tell the architect whether 410 points is wide enough, whether Known for belongs where it is, and whether any name files unexpectedly.`
- **several-lists:** `- **several-lists:** (feel) TestFlight, iPad → Lists → On several lists is the first card → open it. Tell the architect whether the order looks right, and whether a place you know is on two lists is missing (it may be two places that need Same place as…).`
- **the-apartment:** `- **the-apartment:** (risk) TestFlight, iPad and Wendy’s phone. Settings → Household → The apartment → Choose… → search the apartment address → pick it → the row shows it → Wendy’s Settings shows the same address. While we’re here → the trip map shows the house pin, framed with the stay’s pins. Remove the apartment on the iPad → it's gone from Wendy's Settings.`
- **getting-home:** `- **getting-home:** (feel) TestFlight, iPhone, with the apartment set and a stay holding evening shows at a nearby venue (Union Hall, the Bell House) and a far one (Bowery Ballroom, Comedy Cellar). While we’re here → each show's row has its minutes home → open a 2 PM show → no blank row between When and Status. Tell the architect whether the minutes look right against Apple Maps, whether 20 minutes is the right walking cut-off, and whether two hours after the start suits comedy and concerts.`

## Dispatch 2 — Stays, calendar and capture

| Line | Claims a test must assert |
| --- | --- |
| calendar | From invented events: (a) a flight to New York suggests Start a stay with its dates. (b) A return flight in an open stay offers Set departure. (c) A show event at a kept listing's time and venue offers Mark booked, and marking it books the listing. (d) A reservation event during a stay offers Put [place] on [day], dinner. (e) A timed event shows as a plain row, and a two-day all-day event shows at the top of each day. (f) Events whose notes end "Added by Bright Lights" are absent from the plan. (g) A place pinned to the whole stay reads "onward". (h) With Booking reminders Off, the plan shows one setup line and the other rows remain. |
| when-to-come-next | (a) A week with a busy home commitment is ruled out and lists its title. (b) A week with only New York events (a flight, a restaurant reservation) isn't. (c) At most three weeks are offered, each with reasons, or the No week stands out line shows. (d) Add this stay opens the editor with the week's dates, tentative. |
| artist-plays | (a) A listing whose artist has plays shows them on its row and detail. (b) Likely first orders matched listings ahead of unmatched ones. |
| one-review | (a) With no page, the capture panel shows the summary with Start round and Review. (b) A round visits each Needs you source once, then Round done. (c) Events to Review groups rows by stay, and each row names its source. (d) Keeping some and tapping Done leaves Events to Review empty and clears the badge. |
| M14 | (a) While we're here shows every day of the next stay, empty days say Nothing planned, and each day lists calendar events, bookings and places before Options. (b) A running show reads Through its close date. (c) A day chip scrolls the list to that day, and tapping a pin selects its row. (d) Coming up lists Deadlines first, then one row per stay in the next 60 days with its option count, and tapping one opens its trip. (e) A Stays card sums its bookings, options and places; its day boxes show at most two lines and an options count; trips between stays still show; and tapping a card opens the trip titled by its dates. |
| looking-counts | (a) Passing every manual source in a round without capturing marks each Up to date at Round done. (b) Add this page to MultiCapture reports "Added to <source> · N pages". |
| calendar-pickers | (a) Turning Booking reminders off and on offers the calendar choice again. (b) The chosen booking calendar is still named after a relaunch (a fresh model over the same stored setting). |
| calendar-reservations | From invented events: (a) a 7 PM reservation for a saved place folds into the place's row once, reading "Dinner · 7:00 PM" with Log visit and no separate event row. (b) "Dinner at <Place>" for an unsaved place offers Add <Place>. (c) Logging a reservation visit reads Went and pins the place to that day. (d) Stays day boxes list each dinner once. (e) Not this on a folded dinner shows the place and the event separately. |

Remaining text:

- **calendar:** `- **calendar:** (risk) TestFlight, iPhone then iPad. On the iPhone → Settings → Booking reminders, allow calendar access, and choose a writable calendar → the setting shows the chosen calendar. Edit a place to “30 days ahead at 9:00” and pin it to a stay day → Coming up shows the opening and the calendar has one “Book” event at the right time with the booking link, rule notes, and alerts. Leave the app and return to it → no duplicate appears. Change the rule → the event updates; move the opening → the event moves; unpin the place → the event is removed. With the shared calendar chosen: next real New York flight → Start a stay with the correct dates. On the iPad with reminders off, open the same stay → the opening row appears and no calendar event is created. With the shared calendar chosen on both: Mark booked on an invented show → both devices show the listing booked; book a real Resy table for a place during the next stay → if it lands on the chosen calendar, the event offers Put [place] on [day], dinner. Later, open the app on the iPhone again → each Book-it event is still there once, with “Added by Bright Lights” at the end of its notes, and a newly pinned place's event has both alerts. Tell the architect whether the alert arrived at the right time and whether the 30-minute lead suits, the titles and locations of any real flights not recognized, and anything noisy or missing.`
- **when-to-come-next:** `- **when-to-come-next:** (feel) TestFlight, iPad, shared calendar chosen. Stays → When to come next → tap a week → every item opens its detail. Tell the architect whether the weeks feel right, what's missing from the reasons, and any home commitment that didn't rule its week out, with its title.`
- **artist-plays:** `- **artist-plays:** (risk) TestFlight build 202 or later, Wendy’s iPhone: the listing row and detail show Jon’s plays.`
- **one-review:** `- **one-review:** (feel) TestFlight on iPad. Open Capture with the panel open and no page → the mini rows show only their facts. Start round → Next or ⌥⌘→ moves through the sources. Tell the architect whether the stay sections help and whether anything on the bar is missed.`
- **M14:** `- **M14:** (feel) TestFlight, iPad then iPhone, between stays, with the shared calendar chosen and a few places pinned to days of the next stay. While we’re here → the map beside the days with pins colored by day → tap a day’s chip → the map frames that day’s pins. On iPhone → While we’re here shows the same days → the map button → tap a pin → the bar names it → tap the bar → its detail opens → Stays’ boxes wrap and the summary fits. Tell the architect whether the options read right under what’s fixed, whether the map earns the space, whether anything you used Coming up’s stay groups for is missing, and whether you can read the next months’ shape at a glance.`
- **looking-counts:** `- **looking-counts:** (risk) TestFlight, iPad. Capture → Start round. On Oh My Rockness → open Popular → Capture → the shows arrive with their artists as titles, or the status line says why not → the source’s menu → Add this page to MultiCapture → it's added. On Comedy Cellar → the bar shows Capture and MultiCapture → pick a day of the next stay → Capture → that day’s shows arrive.`
- **calendar-pickers:** `- **calendar-pickers:** (risk) TestFlight, iPhone and iPad. Settings → Errands and calendar → Booking calendar → the sheet lists your writable calendars → pick one → the row names it. Read from → its sheet lists your calendars.`
- **calendar-reservations:** `- **calendar-reservations:** (risk) TestFlight, iPad, While we're here, with the read calendar holding January reservations: Le Crocodile and Wenwen each show once with their dinner time. Note any reservation title the recognizer missed.`

## Done when (each dispatch)

- The PR body has one row per lettered claim: the line, the claim, the test (`file:line`), and **existing** or
  **new**. Uncovered claims and **Findings** (D3) follow it.
- `device-passes.md` reflects D4 exactly for that dispatch's lines, and `DONE-LOG.md` has the entry.
- `scripts/verify` passed, and `ran --required` passes (closeout runs it).
- No file under `BrightLights/`, `BrightLightsShare/`, `BrightLightsMCP/Sources/` or `BrightLightsLibrary/Sources/`
  changed, except the UI-test seeds D5 allows.

## Out of scope

- Fixing anything a finding exposes. That gets its own brief.
- Lapsing feel lines by age, and merging or splitting sittings.
- New seams over EventKit, MapKit or WebKit (D5).

## Dispatch ledger

- [x] Dispatch 1 — Places, lists and chat
- [ ] Dispatch 2 — Stays, calendar and capture
