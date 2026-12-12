# Device passes

Real-device checks still owed, and held setup steps. A completing PR adds its own line here (jon-platform ADR-0005
D15).

## Gates
- **M2 S1:** Run the S1 cutover after merge, verifying Production seeding, matching source and household identity across Mac and TestFlight devices, and recording whether pushes arrive within a minute. ([M2](milestones/archive/M2-wendy-joins.md))
- **M2 S2:** Jon and Wendy complete § S2 device pass after the M2 S1 Production cutover. ([M2](milestones/archive/M2-wendy-joins.md))
- **M3 S2:** Jon deploys tasteNotes to Production, runs TestFlight, and installs on the iPad and iPhone; he opens a listing on iPad, adds a note with its performer prefilled as Subject, and confirms it appears on his iPhone and Wendy’s phone under his name; Wendy adds a note from Settings → Taste, and Jon confirms it appears on iPad under her name and cannot be edited there. ([M3](milestones/archive/M3-taste.md))
- **M3 S3:** Jon deploys tasteRecords.suggestion to Production, runs testflight, and installs. On iPad, with a frontier key, open a source in Events to Review. Rows show Suggesting…, then verdicts with reasons that cite a note or past show; likely keeps come first. Press Done. Settings → Taste shows the provider and counts. Remove the key: the screen asks for one, while S1’s sort still works. After two weeks of screening, read Settings → Taste and tell the architect how often suggestions agreed. ([M3](milestones/archive/M3-taste.md))
- **M4 S2:** Jon deploys places and placeVisits to Production, runs TestFlight and installs on iPad and iPhone; capture a restaurant, bar and park, recapture the restaurant without duplication, log a visit as Our place, verify sync to both Jon and Wendy’s phones, then mark the bar Not for us on Wendy’s phone and confirm it disappears. ([M4](milestones/archive/M4-places.md))
- **M4 S3:** TestFlight, iPhone. Places → switch List | Map → the same places show in both. Not for us places → they show only with More → Not for us on. (The iPad part passed on 2026-12-05; Add place at the place is now Device-pass round 2's.) ([M4](milestones/archive/M4-places.md))
- **M4 S4:** On iPad, verify the yearly park deadline, the out-of-season bar and filter, and the ended one-time shop under Everything with its visits; confirm all three When values sync to iPhone. ([M4](milestones/archive/M4-places.md))
- **M4 S5:** Jon deploys stayPlanItems to Production, runs TestFlight and installs on iPad and iPhone. On the iPad, open the current stay's plan from While we're here → Plan; pin one place to a day with a meal and one with no day, and confirm both show on Jon's and Wendy's phones. Tap Went on the dated place and log it. Use Change day or meal to move a pin to another stay; it leaves the first stay. On an ended stay, Didn't get to lists an unvisited place, and Move to next stay adds it to the next stay once, even when tapped twice. ([M4](milestones/archive/M4-places.md))
- **M4 S6:** On iPhone or iPad, choose the shared list, verify due and undated placement across current and upcoming stays, complete an errand, quick-add with and without a due date, and open an errand in Reminders. Confirm an errand ticked or quick-added on Jon's device appears on Wendy's when the list is shared. On the Mac, the stay plan shows no errands line and never prompts for Reminders. ([M4](milestones/archive/M4-places.md))
- **M5 S3:** Deploy both tables to Production and install TestFlight on iPad/iPhone; import the Times list, correct and skip rows, mark three Been, verify the shared score on Wendy phone, then re-import and report both import times. ([M5](milestones/archive/M5-lists.md))
- **M5 S4:** Deploy `placeLists.shortName` to Production and install TestFlight on iPad/iPhone. On the iPad, verify list pins and the Not yet filter, open a pin and follow its Lists section back to the list, then combine On a list → NYT 100 with To try and Food; rename the short name and confirm badges and filters update. Repeat the map and rename checks on iPhone. ([M5](milestones/archive/M5-lists.md))
- **M6 S2a:** Deploy placeImages to Production, install TestFlight on iPad and iPhone, verify website fetch and Find a picture, Photos import, cover and reorder, thumbnails, sync with Wendy, and a dropped pin without picture controls. ([M6](milestones/archive/M6-pictures-and-labels.md))
- **M6 S2c:** Complete the § S2c device pass on TestFlight iPad and iPhone: find and refill photos, add a restaurant, change its cover, and confirm the same order on both devices. ([M6](milestones/archive/M6-pictures-and-labels.md))
- **M6 S2d:** Complete the § S2d device pass on TestFlight iPad and iPhone, including commentary fidelity and the photo report. ([M6](milestones/archive/M6-pictures-and-labels.md))
- **M6 S2b:** On the iPad, complete the S2b device pass in the milestone brief, including repeat fetch, restoring a removed picture, import handoff, and cross-device sync. ([M6](milestones/archive/M6-pictures-and-labels.md))
- **M6 S3:** Deploy the three label record types to Production, install TestFlight on the iPad first, then verify seeded facets, label assignment and replacement, filtering, merge and delete behavior, and sync to iPhone and Wendy. ([M6](milestones/archive/M6-pictures-and-labels.md))
- **M6 S4:** On TestFlight on iPad with a frontier key: verify map and model chips, individual and existing-only bulk acceptance, the five-place labeling pass and coverage, no-key behavior, and the boundary source credit. ([M6](milestones/archive/M6-pictures-and-labels.md))
- **device-pass-fixes:** The mini, after one night on the current build. Run scripts/check-report --days 1 → Gotham, Union Hall and The Greene Space show listings, no source shows a robots.txt 429, Empty lists none of the sources this effort fixed, and UCB is gone. After a week, run --days 8 → tell the architect how the checks are doing. (The map part passed on the iPad on 2026-12-05; the iPhone tap-and-add is now Device-pass round 2's.) ([brief](efforts/archive/device-pass-fixes.md))
- **M7 S2:** On the mini, install the helper from main. In ChatGPT on the iPad, stage five invented Sichuan places in Flushing; confirm get_vocabulary runs first, stage_places asks first, and the result reports matched and new labels. Confirm one file with the blplaces extension appears in the iCloud Chat Access inbox. Correct a new label to an existing label and stage again; confirm only one file remains. ([M7](milestones/archive/M7-chat-staging.md))
- **Device-pass round 2:** On TestFlight, complete the eight device checks in the effort brief: Capture review and round steps, Events to Review and Lists navigation, place sheet, map, stay plan, errands, taste, and iPhone repeats. ([brief](efforts/archive/device-pass-round-2.md))
- **effort:** On iPad, then iPhone, search part of a saved place name and select it; confirm the map moves and its card opens. Search for a new restaurant, select its Apple Maps result, confirm the Add place pill appears, then tap it to add. Search a saved place by its Apple Maps name; confirm it appears only under Our places. ([brief](efforts/archive/map-search.md))
- **capture-list-button:** On iPad and iPhone, verify Import list on a new page and Update list with Add list photos on a saved list page. On iPad, verify the Infatuation page fills the browser after sidebar, inspector, and window-width changes without Reload. ([brief](efforts/archive/capture-list-button.md))
- **M9 S1:** Deploy the six places columns to Production, install the current MCP helper on the mini, and verify hand-edited hours and cross-device sync on TestFlight. ([M9](milestones/archive/M9-opening-hours.md))
- **M9 S2:** On the mini, install the build with scripts/install-bright-lights and let a night run. Confirm scripts/check-report --days 1 reports the hours counts; inspect three found places on iPad and verify each source link and schedule; hand-edit one and confirm the next night preserves it. ([M9](milestones/archive/M9-opening-hours.md))
- **M9 S3:** On TestFlight on the iPad and with the mini helper reinstalled, choose Open → Monday with Dinner in Places and a list. Confirm Monday-closed places disappear, unknown-hours places remain labeled Hours unknown, and ChatGPT reports hours and unknown days for a Monday dinner query. ([M9](milestones/archive/M9-opening-hours.md))
- **share-extension:** On TestFlight, share a new and an existing place from Maps, a venue page and an article from Safari, and a contact card; confirm the added place syncs to the other device after returning to Bright Lights while it is still running. ([brief](efforts/archive/share-extension.md))
- **M7 S3:** On TestFlight, finish the S3 device pass on iPad, iPhone, and Wendy’s phone, including chat import, cross-device visibility, and BL-PLACES paste fallback. ([M7](milestones/archive/M7-chat-staging.md))
- **M10 S1:** Deploy six places columns and install the MCP helper; seed a sample dossier from Settings → Debug, verify the details and booking link, rating removal syncs while preserving the other rating, and find_places still answers. ([M10](milestones/archive/M10-chat-refresh-and-booking.md))
- **M10 S2:** On the mini, install the helper from main; in ChatGPT refresh five places including the next stay, confirm approval before staging, at least one booking rule with its quote, and one refresh inbox file, then check that an invalid hours line is corrected. ([M10](milestones/archive/M10-chat-refresh-and-booking.md))
- **M10 S3:** On TestFlight on the iPad, refresh 10 invented places; verify counts, flags off and other lines on, inspect a quote and source, accept a mix, confirm sync and declined repeats, then undo from Recent while preserving a hand edit. ([M10](milestones/archive/M10-chat-refresh-and-booking.md))
- **M10 S4:** TestFlight on iPhone → Settings → Booking reminders, allow calendar access, and choose a writable calendar → the setting shows the chosen calendar. Edit a place to “30 days ahead at 9:00” and pin it to a stay day → Coming up shows the opening and the calendar has one “Book” event at the right time with the booking link, rule notes, and alerts. Leave the app and return to it → no duplicate appears. Change the rule → the event updates; move the opening → the event moves; unpin the place → the event is removed. Pin a place to the whole stay → its row says “onward.” On iPad with reminders off, open the same stay → the opening row appears and no calendar event is created. Tell the architect whether the alert arrived at the right time and whether the 30-minute lead suits. ([M10](milestones/archive/M10-chat-refresh-and-booking.md))
- **list-convergence:** Install with scripts/install-bright-lights on the mini and TestFlight on the iPad → both have the new build. Open Bright Lights on each → Lists has one “The Best Restaurants In Greenpoint” with 20 places. Ask ChatGPT “What lists do we follow?” → it names the list once. ([brief](efforts/archive/list-convergence.md))
- **M7 S4:** On the mini, install the helper from main → ChatGPT on the iPad lists get_stay and find_listings. Ask where to eat before the booked show on its day → the answer names the venue, walking minutes and list mentions; check two times in Apple Maps → each is within a few minutes. Ask what is unvisited within 10 minutes of an existing place → all results are to try and within 10 minutes. Ask what is kept for the next stay → the answer matches Whats On. Report whether walking times and list commentary feel right. ([M7](milestones/archive/M7-chat-staging.md))
- **device-pass-round-3:** Jon deploys listings.eventURL to Production, runs testflight and installs on the iPad, then runs install-mcp-helper on the mini. Places → Map → tap one of our pins → its card opens; dismiss it and tap again → it opens again; tap a saved place that sits on an Apple POI → our card, not Apple’s. Search a new place, then pan the map or tap an Apple place → the Add place pill clears. What’s on → Coming up → open a listing with no tickets → Event page or Venue’s calendar opens it. The sidebar reads Events to Review → a source → a row’s link opens the event, and back in the app the rows you selected are still selected. Lists → a list → Map → tap a pin → its card opens. Repeat the pin taps on the iPhone. ([brief](efforts/archive/device-pass-round-3.md))
- **M8 S2:** Before TestFlight, Jon deploys both record types to Production and runs install-mcp-helper on the mini. TestFlight, iPad then iPhone then Wendy's phone: Lists → + → Cuisine: Chinese opens in edit mode with suggestions; add two Neighborhood shelves, rename, reorder, remove, and Done; the lens card shows images and score; open shelves and map, use See all, and confirm Not yet filters every shelf; confirm iPhone sections and Wendy's phone access. ([M8](milestones/archive/M8-lenses.md))
- **M8 S3:** TestFlight, iPad. Open a lens → Edit → Custom shelf… → choose Lunch and a list → the shelf shows matching places and its counts stay within the lens; Edit base… → add another label from the same facet → the lens places and score update; Settings → Labels → delete a label used by a shelf → return to the lens → Fix → remove the missing chip and choose a replacement → the shelf evaluates with its places. ([M8](milestones/archive/M8-lenses.md))
- **device-pass-round-4:** TestFlight, iPad. Lists → tap one list card → only that list opens, and one Back returns to Lists; the same for a lens. In the Times' list, check a to-try place and skip the verdict, open the place, tap its Lists badge, go Back and open another list → no crash. On the list's map → tap a pin → its card, never Apple's; Open place → the place stays open. Tap a row → Open place → it stays open. Places → Map → tap an Apple restaurant you've saved → Open place → the place opens once and stays. Repeat the list taps on the iPhone. ([brief](efforts/archive/device-pass-round-4.md))
- **responsiveness:** TestFlight, iPad. Add a restaurant from Apple Maps → add five labels one after another → each lands without a stall. Open a place with pictures → change the cover, drag the order, remove one → each responds at once. Tell the architect whether anything still feels slow, and where. ([brief](efforts/archive/responsiveness.md))
- **hours-by-rule:** TestFlight, iPad. Open a place the mini found hours for → Edit hours → its rules group the days, and the times read like "5:30 PM". Add a rule: tick Tue–Sat, choose Dinner → 5–10 PM fills in; change the close to 1 AM → it says next day. Duplicate a rule and tick Sunday. Mark Monday Closed and save → the Hours section reads the same in 12-hour time, and Places → Open → Monday with Dinner drops it. Edit a second place: choose Lunch with Times off → saved as Lunch with no times. ([brief](efforts/archive/hours-by-rule.md))
- **place-surfaces:** TestFlight, iPad and iPhone. Places: the filter bar reads as kind chips, then standing, then chips that show what’s set; Clear resets them. Tap a place with a long list blurb → the card fits without scrolling and shows the standing chip, Log visit and Add to stay → change the standing from the card. Details → write a note → it shows on the card next time. Tell the architect what still looks off. ([brief](efforts/archive/place-surfaces.md))
- **labels-settings:** TestFlight, iPhone. Settings → Labels: + says New facet; add a loose label from the Loose section; tap a label → rename it, move it to another facet, back → both show; Edit (visible, not in a … menu) shows reorder handles on Facets. On iPad, confirm the renamed label shows in the Places Labels filter. Tell the architect what still looks off. ([brief](efforts/archive/labels-settings.md))
- **places-and-capture-polish:** TestFlight, iPad then iPhone. Open a place with a website → the planning row shows standing, Add to stay and Log visit; the card and detail show quieter Maps and Website links on the second row. Places → Neighborhood → Greenpoint is first; More → neighborhoods are alphabetical; choose one → the map narrows, Labels count stays unchanged, and the Labels sheet has no Neighborhood section; Clear → faint red outline and all places return. Places → List → names appear alphabetically. Open Settings from the sidebar or tab bar → Sources opens the source list. Capture → open a source → … → its settings detail opens. Capture a source with new events → Sources due shows Ready to review and its count → tap the source → its review opens. Tell the architect what still looks off. ([brief](efforts/archive/places-and-capture-polish.md))
- **capture-pages:** Jon imports the Development schema and deploys sources.capturePages to Production, then TestFlight on the iPad. Capture → Oh My Rockness → browse to /shows/recommended → the status says tap Capture → … → Add this page; do the same for /shows/popular and the Brooklyn Paramount venue page → Settings → Sources → Oh My Rockness lists three pages; rename one. Back in Capture, Capture all 3 → each page scrolls, captures and ticks with its counts, with a pause between → Review covers all the new shows → Done. Brooklyn Steel shows from Oh My Rockness are gone from Events to Review. Tell the architect what still looks off. ([brief](efforts/archive/capture-pages.md))
- **multicapture:** TestFlight on the iPad. Capture → Oh My Rockness → the bar shows a gear, not …, and the step reads Capture → browse to /shows/recommended → gear → Add the page you’re on → Done → the step reads MultiCapture → gear → Add a URL… → type the /shows/popular URL → it’s listed; type a URL on another site → refused → Done → MultiCapture → both pages walk and tick → Review. Long-press MultiCapture → Capture this page only works. Tell the architect what still looks off. ([brief](efforts/archive/multicapture.md))
- **M11 S1:** TestFlight, iPhone, with Booking reminders already on. Open the app → existing Book-it events remain once each with Added by Bright Lights at the end of their notes. Pin a new place with a rule → its event appears with both alerts. ([M11](milestones/archive/M11-calendar-and-stays.md))
- **M11 S2:** On TestFlight on the iPad and iPhone, with the shared calendar chosen on both: add an invented show at a kept listing's time and venue → its row offers Mark booked; tap it → both devices show the listing booked; book a real Resy table for a place during the next stay → if it lands on the chosen calendar, the event offers Put [place] on [day], dinner; add a dentist event and a two-day all-day event during a stay → the dentist shows as a plain row and the all-day row appears at the top of each day; confirm Book-it events are absent; choose Off → the plan shows one setup line and the other rows remain; report anything noisy or missing to the architect. ([M11](milestones/archive/M11-calendar-and-stays.md))
- **M11 S3:** TestFlight on iPhone, shared calendar chosen: next real New York flight → Start a stay with the correct dates; add the return flight or a test event → Set departure appears. Tell the architect the titles and locations of any real flights not recognized. ([M11](milestones/archive/M11-calendar-and-stays.md))
- **stay-recap:** TestFlight, iPad. Open the last ended stay’s plan → recap numbers match what you remember; tap each place and listing → its detail opens. ([brief](efforts/archive/stay-recap.md))

## Run sheet

The gates above, as six sittings, written 2026-12-08 against `main` at 23d88ac. Each step ends with the gates it
serves, and a gate clears once every step that names it passes. Report a sitting as "all pass", or give the step
numbers that didn't, with a screenshot. The architect then deletes the cleared lines in a plan PR, with a DONE-LOG
note. Steps are written as paragraphs, not a list, so `jon-todo` counts only the gates.

**Already done, so skip it in any gate above:** every "deploy … to Production" step. On 2026-12-08 the Production
schema matched Development record for record, including `placeLists.shortName`, `placeImages`, the label tables,
hours, and the booking and dossier columns.

**2026-12-09, the first try ran on build 113.** The iPad and iPhone both had 113 (d18f1bd), so 1.1 is still owed,
and the share extension (2.8) wasn't in the build. `testflight.conf` now names the extension, without which a new
build fails its export check. Run 1.1, then redo sitting 2 from 2.5, since Places changed after 113. In 2.8, if Bright
Lights isn't in the share sheet's row of apps, scroll to **More** and turn it on. The pin taps in 2.6, 2.12, 2.13 and
4.4 wait for Device-pass round 3's build, which fixes them.

**2026-12-10, on the M8 build.** **2.11 passed**: the Times' page read took the usual time, then the review said at
once that nothing needed updating. In Lists, one tap on a list card pushed all four lists, a pin tap sometimes did
nothing or opened Apple's callout, a card's **Open place** flashed the card and then the sheet, and moving around
after checking a place crashed the app. Device-pass round 4 fixes those, so the Lists half of 2.12 and 2.13 waits for
its build. Hand-editing hours (2.19) asks for 24-hour times, a day at a time; hours-by-rule replaces that editor.

**2026-12-10, sitting 1 and 2.1–2.16 passed.** That clears install-mac-app, M3 S1, list-ratings-text and Labels
for a whole list, whose lines are gone above. Every other gate in those steps also names a later step, so start the
next sitting at 2.17. In 1.4 the stay reached the mini within a minute without **Check now**.

### 1 · The builds (Mac and mini, about 20 minutes)

**1.1** On your Mac, from clean `main`, run `testflight` → a build at 23d88ac or later processes (the last one, 113,
is 21 commits behind). Install it on the iPad and your iPhone. If Wendy isn't a tester yet, add her to the internal
group now. Settings on each device shows Production and that commit.

**1.2** On the mini over SSH, with Bright Lights open and nobody at the screen: `scripts/install-bright-lights`,
answer y → the app quits, installs and reopens with no dialog on the screen, and Settings still shows the last
household check. Then `scripts/install-bright-lights --yes` → it installs and reopens without asking. On the
mini, open the current stay's plan → no errands line, and no Reminders prompt.
*(install-mac-app, list-convergence, M9 S2, M4 S6)*

**1.3** On the mini, in `~/code/bright-lights` on `main`: `install-mcp-helper` → it installs and restarts the
tunnel. *(every chat step in sitting 3)*

**1.4** With the mini's app open, add a stay on the iPad → note whether it shows on the mini within a minute without
**Check now**. Either answer passes; just tell the architect which. *(M2 S1)*

### 2 · The iPad alone (about 90 minutes, frontier key set)

*Capture and New*

**2.1** Capture → open a due source → the status line says what was read, and the next step is the filled button.
Review a listing in the panel and save → it shows in Coming up. Tap **Done**, then **Next**. Narrow the window in
Split View → nothing wraps. *(Device-pass round 2)*

**2.2** Open a source in Events to Review, then Sources → gear → no crash. Open a list in Lists, then the same → no crash.
*(Device-pass round 2)*

**2.3** Events to Review → a screened source → rows show evidence lines, likely keeps first. Switch to By date and back. Review a
capture → the same sort and evidence. *(M3 S1)*

**2.4** Open a listing by a performer you have a taste note for → the note shows in its Taste section.
*(Device-pass round 2)*

*Places and the map*

**2.5** Open a place → actions and Standing come first. Tap **Our place** → it's set without Save. **Edit** → the
fields, and months read November, not M11. The yearly park's row and When line say "Ends Jan 5". The out-of-season
bar hides under its filter, and the ended one-time shop shows under Everything with its visits.
*(Device-pass round 2, M4 S4)*

**2.6** Map → tap an Apple Maps restaurant → **＋ Add place** sits at the place, and one tap adds it. Tap it again →
**Open place**. Tap one of our pins → its card opens. Swipe a dropped pin's row → delete it.
*(Device-pass round 2)*

**2.7** Search part of a saved place's name and select it → the map moves and its card opens. Search a new
restaurant and select its Apple Maps result → the Add place pill shows, and tapping it adds the place. Search a
saved place by its Apple Maps name → it shows only under Our places. *(effort: map search)*

**2.8** Share into Bright Lights: a new place and a saved one from Maps, a venue page and an article from Safari,
and a contact card → each lands where you'd expect. *(share-extension)*

*Pictures*

**2.9** Add a new restaurant from Apple Maps that has a website → within a few seconds, up to four pictures "From"
its site. Tap another picture to make it the cover → the Places row and list row show it. Remove two, then **Find
pictures** → it fills the room. Again → "No new pictures on the website." **Add from Photos** with two photos, make
the second the cover, and drag the order → the thumbnails follow. Remove every picture, close and reopen → none
come back. Add a dropped pin → no picture, no error, no **Find pictures**. *(M6 S2a, M6 S2c)*

**2.10** Lists → the Times' 100 → context menu → **Add list photos** → Capture reads the page, shows "List photos: n
of …", then a summary, and rows fill with thumbnails. A place's detail says "From a list". Run it again → it adds
none. Remove one place's pictures and run it once more → that place gets its photo back. *(M6 S2b)*

*Lists*

**2.11** Capture → the Times' 100 page → **Update list** → the review shows only what's new and makes no Maps
searches. If any row needs a look, fix one by a candidate and one with Search Maps, and skip one. **Update** → no row
has a rating, and the confirmation gives no rated count. Tell the architect how long it took, and whether any reply
was cut off. *(M5 S3, list-ratings-text, M6 S2d)*

**2.12** Lists → the Times' 100 → tap a place's check mark and choose a verdict → the score goes up. The map beside
the rows shows ranked pins, been in green; **Not yet** → the been pins go. Tap a pin → a card with the rank, name as
listed, details and the whole commentary; **Open place** → the card closes and the place opens, and its Lists
section reads "NYT 100 · #n". Tap that → back on the list. Tap a row → the card points at it, and its pin shows
selected. **Rename** the short name to "Times 100" → badges and the filter menu follow; clear it → "NYT 100" returns.
*(M5 S3, M5 S4, M6 S2d)*

**2.13** Places → **On a list → NYT 100** with **To try** and **Food** → only the list's untried restaurants, each
with its badge. On the Places map, tap a pin, then a list place's row → each card shows the list's badge and
commentary. *(M5 S4, M6 S2d)*

**2.14** Lists → one "The Best Restaurants In Greenpoint", with 20 places. Open its page in Capture → the saved list
offers **Update list** and **Add list photos**. **Update list** → the caption says "ratings from its text";
**Update** → the confirmation names the list and the rated count. Rows show printed ratings such as "· 8.3", "Greenpoint
Fish & Lobster Co." has a plain "&", and Restaurant Yuu's Lists section reads "Infatuation · #12 · " and its
rating. Hide and show the sidebar and inspector, and change the window width → the page fills without Reload.
*(list-convergence, list-ratings-text, capture-list-button)*

**2.15** Apply labels to the Greenpoint list → open three places and check them. Change one place's Neighborhood by
hand. Run the list's labels again → your Neighborhood stays. *(Labels for a whole list)*

**2.16** Capture → an Infatuation guide you haven't imported → **Import list** → choose a loose label for it. The
review shows each row's printed address, and few or none need a choice. It closes at once, and photos arrive while
you browse. *(list-ratings-text, Labels for a whole list, capture-list-button, M6 S2b)*

*Labels*

**2.17** Settings → Labels → Neighborhood and Cuisine, neither deletable. Add a facet, Vibe, and drag it above
Cuisine. On a restaurant, **Add label** → pick a Neighborhood, then another → it replaces the first. Create
"Sichuan" in Cuisine and "takeout" loose. On a second restaurant, type "sichuan" → the existing label is offered,
not Create. Places → **Labels** → Sichuan shows both; Sichuan plus the first Neighborhood shows one; the map agrees.
Rename Sichuan to "Szechuan", create "Sichuan" on a third place, merge it into Szechuan → all three carry Szechuan.
Delete Vibe → its labels show under Loose. *(M6 S3)*

**2.18** Open a Williamsburg restaurant with no labels → a "Williamsburg" Neighborhood chip at once, model chips
within seconds. Tap it, then **Accept all** → the labels land. A second Williamsburg place → Williamsburg shows as
existing. A Times place whose details name a cuisine you have → that label shows. Settings → Labels → the
unlabeled count; run the pass for five places with **Accept all** and **Next** → the count drops. Remove the key →
a place with no labels shows its Neighborhood chip and no model chips. Settings → About → the boundaries' credit.
Put the key back. *(M6 S4)*

*Hours, facts, the stay*

**2.19** Hand-edit a place's hours → saved. Open three places the mini found hours for → each source link and
schedule are right. Hand-edit one of those. *(M9 S1, M9 S2)*

**2.20** Places → **Open → Monday** with **Dinner**, then the same in a list → Monday-closed places go, and
unknown-hours places stay, marked Hours unknown. *(M9 S3)*

**2.21** Settings → Debug → seed the sample dossier → its place shows About with price, known for, dishes, two
ratings and a booking rule, each with host and date. **Book** opens the link. Remove one rating. *(M10 S1)*

**2.22** The current stay's plan → **Log visit** on a pin → "Went · …" with a green check. Pin one place to a day and
meal, and one to no day. Settings → Errands shows the list's name; change it → the plan's errands change. With
booking reminders off here, open a stay with a pinned place's booking opening → the row shows and no calendar event
is made. *(Device-pass round 2, M4 S5, M10 S4)*

### 3 · The iPad with ChatGPT (about 40 minutes, after 1.3)

**3.1** ChatGPT → stage five invented Sichuan places in Flushing → `get_vocabulary` runs first, `stage_places` asks
first, and the result reports matched and new labels. One `.blplaces` file is in iCloud Chat Access's inbox. Correct
a new label to an existing one and stage again → still one file. *(M7 S2)*

**3.2** Bright Lights → Places shows "From Chat" → open the set → each place has its match, the chat's reason, its
picture, and label chips (existing on, new off). Turn on one new label, remove a picture, mark one Been, skip one,
**Import** → they're in Places as to try with those labels, the Been one as tried, and the banner is gone. Stop the
tunnel (or use a chat that can't reach the mini), ask for the `BL-PLACES` text, copy it, then **From Chat → Paste**
→ the same review opens. Restart the tunnel. *(M7 S3)*

**3.3** ChatGPT lists `get_stay` and `find_listings`. Ask where to eat before the booked show on its day → it names
the venue, walking minutes and list mentions; check two times in Apple Maps → each within a few minutes. Ask what's
unvisited within 10 minutes of a place → all to try, all within 10. Ask what's kept for the next stay → it matches
What's on. Tell the architect whether the walking times and commentary feel right. *(M7 S4)*

**3.4** Ask "What lists do we follow?" → Greenpoint is named once. Ask for a Monday dinner → hours and unknown days
are reported. `find_places` answers. *(list-convergence, M9 S3, M10 S1)*

**3.5** Refresh five real places, including one pinned to the next stay → it asks before staging, at least one
booking rule comes with its quote, and one refresh file is in the inbox. An invalid hours line is corrected.
*(M10 S2)*

**3.6** Refresh 10 invented places → Bright Lights shows "From Chat · Refresh · 10 places". The summary counts match
the sections, every flag starts off and every other line on. Tap a line → its quote and page. Turn one change off,
**Accept** → the facts show on the detail and cards. Hand-edit one of them, then From Chat → Recent → **Undo** → the
values return and your edit stays. Ask the chat to refresh that place again → the turned-off change is under
"Declined before". Tell the architect how long the review took and any line that was hard to judge. *(M10 S3)*

### 4 · Your iPhone (about 40 minutes, after 2 and 3)

**4.1** Repeat 2.1 (Capture), 2.5 (place sheet) and 2.6 (map) → the same, and nothing wraps or truncates badly.
*(Device-pass round 2)*

**4.2** Places → switch List | Map → the same places in both; Not for us places show only with More → Not for us.
*(M4 S3)*

**4.3** What the iPad made is here: 44 sources (not 88); the park, bar and shop with the same When values; the
pictures in the same order; the list photos; the labels and facets in the same order; the hand-edited hours; the
dossier with the removed rating gone; the From Chat places and labels with no banner; the refreshed facts; your taste
note under your name; the day and no-day pins. *(M2 S1, M4 S2, M4 S4, M4 S5, M6 S2a, M6 S2b, M6 S2c, M6 S3, M9 S1,
M10 S1, M7 S3, M10 S3, M3 S2)*

**4.4** Lists is under More → the Times' 100 has the iPad's score. Its **Map** mode shows the same pins and short
name. Tap a pin → a popover card, not a sheet. Places map → tap a pin, then a list place's row → badge and
commentary. *(M5 S3, M5 S4, M6 S2d)*

**4.5** Repeat 2.7 (map search). Capture → a new list page offers **Import list**; a saved list's page offers
**Update list** and **Add list photos**. *(effort: map search, capture-list-button)*

**4.6** With Bright Lights open on the iPad, share a new place from Maps on the iPhone → return to Bright Lights on
the iPad → the place is there. *(share-extension)*

**4.7** Settings → Booking reminders → allow calendar access and choose a writable calendar → the setting shows it.
Edit a place to "30 days ahead at 9:00" and pin it to a stay day → Coming up shows the opening, and the calendar has
one "Book" event at the right time with the link, rule notes and alerts. Leave the app and come back → no duplicate.
Change the rule → the event updates; move the opening → it moves; unpin → it's removed. Pin a place to the whole
stay → its row says "onward". *(M10 S4)*

### 5 · With Wendy (her phone, about 20 minutes)

**5.1** If she isn't in the household yet: iPad → Settings → People → **Share household** → an invitation in
Messages. She installs the build, opens it once, then taps the invitation → Settings → Household says "Shared by
Jon", and People lists you both. Her Sources lists 44, Bowery Ballroom has the iPad's source ID, and What's on shows
the mini's listings. *(M2 S2)*

**5.2** She marks a listing Interested → your iPad shows "Interested · Wendy". You react to another → her phone shows
"· Jon". Both phones' sync health says up to date. *(M2 S2)*

**5.3** She adds a taste note from Settings → Taste → it's on your iPad under her name and can't be edited there.
Your note shows on her phone under your name. *(M3 S2)*

**5.4** On her phone, the same places, pictures and list photos as yours; the stay's day and no-day pins; the Times'
100's score; the labels and facets in order; the From Chat places, and no banner. She adds a label → it shows on the
iPad. *(M4 S2, M4 S5, M5 S3, M6 S2a, M6 S2b, M6 S3, M7 S3)*

**5.5** She marks the bar Not for us → it leaves your lists too. You tick or quick-add an errand on the shared list →
it shows on hers. *(M4 S2, M4 S6)*

### 6 · Later

**6.1** The morning after sitting 1: on the mini, `scripts/check-report --days 1` → the night's checks and the hours
counts, with 2.19's hand edit kept. *(device-pass-fixes, M9 S2, M2 S2)*

**6.2** When the booking alert from 4.7 fires: tell the architect whether it came at the right time, and whether a
30-minute lead suits. *(M10 S4)*

**6.3** About 2026-12-19, two weeks after the M3 S3 pass: Settings → Taste → tell the architect how often the
suggestions agreed. *(M3 S3)*

**6.4** A week after sitting 1: `scripts/check-report --days 8` → tell the architect how the checks are doing.
*(device-pass-fixes)*

**6.5** After the stay in 2.22 ends: its plan's **Didn't get to** lists the unvisited place, and **Move to next
stay** adds it to the next stay once, even tapped twice. *(M4 S5)*
