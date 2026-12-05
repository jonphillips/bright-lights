# Effort — Device-pass round 2

**Status:** Ready · **Summary:** Fixes and redesigns from Jon's 2026-12-05 iPad run of the device-pass sheet. Two
bugs block real use. A Capture review can't be saved on the iPad, because the inspector drops its toolbar, and
leaving New with a source open crashes in SwiftUI's navigation. Capture's bottom bar becomes the round's four steps
in order. The place sheet opens with its actions and standing first, and its fields move behind Edit. Our own map
pins open their card again, and Add place sits at the tapped place. A stay plan's pin shows when it's been visited.
Smaller fixes: month names, season wording, deleting a dropped pin, choosing the errands list, and a taste note
showing on its listing. No schema change.

**Implements:** [ADR-0005](../../decisions/0005-rounds-and-browser-capture.md) (rounds and capture),
[ADR-0010](../../decisions/0010-taste-suggests-jon-decides.md) D3 (taste notes), M4's places, map and stay plan
([M4](../../milestones/archive/M4-places.md)), and jon-platform `ui-and-platforms.md` § Controls. Branch
`effort/device-pass-round-2`.

**Order of work:** C and D first (the two bugs), then A, E, I and H, then the rest. One PR, with commits per
section, so a review can follow them.

## The work

### A — A round's steps, in order, in a two-line bar (M5 S1 passed; this is the round's design)

The accessory row in `CaptureScreen` is one `HStack` of plain-text buttons plus status text. At narrow widths
(Capture beside another app in Split View) the labels wrap one letter per line. The bar also says the same thing
twice and hides the order of a round. In Jon's screenshot of one Oh My Rockness show page, it reads "Review 1 · Mark
as checked · Capture · ⋯ · 1 new · Review". Two buttons say Review. **Next** turns into **Review n** when there's
something new, and finishing that review jumps to the next source. In the "No listings found" state, **Mark as
checked** shows twice. Jon checked a listing and didn't know what came next.

A round of one source already has a fixed order (ADR-0005 Amendment 2: look, capture, Next):
**Capture → Review → Done → Next**. Opening the page captures it passively, so the first step is usually done
before Jon looks. A capture on the source's listing page marks it checked, so Done is often done too.

**Decisions pinned:**
- **The bar is two lines.** The top line says where the round stands, in one sentence: the source, what the last
  capture read, and what's left. For example "Oh My Rockness · 12 listings · 1 new to review", "Comedy Cellar · no
  listings on this page", "Union Hall · done", or a capture error. The source-fix confirmation goes on that line too.
  That line holds all the status text. None of it sits among the buttons.
- **The bottom line is the four steps, always in this order, each a bordered button with an icon and a label:**
  **Capture** (`plus.circle`), **Review** with its count (`checklist`), **Done** (`checkmark.circle`) and **Next**
  (`arrow.right`). The browser's own controls stay at the left, and ⋯ (source actions: start page, flag) stays
  last.
- **Exactly one step is prominent: the next thing to do.** A step already finished shows a green check. A step not
  yet reached is plain. The rule, top to bottom:
  - Reading → Capture shows "Reading…", and nothing is prominent.
  - Unscreened new listings for this source → **Review n** is prominent.
  - Nothing to review, and the source isn't checked → **Done** is prominent.
  - The source is checked → **Next** is prominent, labeled with the next source's name when there's room ("Next:
    Comedy Cellar"), or **Round done** at the end.
- **Each step does one thing.** **Next** only moves to the next source. It never turns into Review, and it's always
  enabled, so a source can be skipped. **Review** only opens the review. Saving the review returns to the Due panel
  and doesn't jump. **Done** replaces every **Mark as checked**, in the bar and in the compact ⋯ menu. It marks the
  source checked, and its check turns green once `RoundsProjection` puts the source in Up to date. Tapping it then
  does nothing.
- **The review's save button lives in the panel, not the toolbar.** See D. `ScreenList` carries **Keep n · Clear m**
  as a full-width prominent button pinned to the panel's bottom (`safeAreaInset`), with Back and the source's name
  at its top, wherever it's shown: inspector, sheet or New.
- **Nothing wraps.** Labels are one line. As the width narrows, Next drops the source's name, then every step drops
  to its icon (check and count badges stay), with accessibility labels. The top line truncates.
- If `WebBrowserView`'s accessory slot (WebExtractorKit) can't take two lines, the status line goes in a
  `safeAreaInset(edge: .bottom)` above the browser's bar instead. Either way it reads as one bar.

### B — A taste note leaves no trace on its listing (M3 S2 passed)

A note saved from a listing's **Add taste note** shows only in Taste notes (New's toolbar, Settings → Taste). Notes
carry a subject, not a listing (ADR-0010 D3: a note is about a performer, a venue or a kind of show), so this needs
no schema change.

**Decision pinned:** the listing detail's Taste section lists the notes whose subject matches one of the listing's
performers or its venue (case-insensitive), with author and text, and tapping one opens it in the editor (read-only
when it's someone else's). A listing row needs no badge.

### C — Crash: New → a source → Settings

On the iPad, opening Union Hall in New and then going straight to Settings (Sources → gear) crashes. Two logs
(build 94, iPadOS 27.2.1, 2026-12-05 11:00 and 11:05) show the same main-thread trap, with no app frame on the
stack:

```
_assertionFailure ← swift_unexpectedError
← NavigationColumnState.boundPathChange(to:environment:)
← NavigationColumnState.update(for:shouldAnimate:splitViewState:)
← NavigationState.update ← NavigationAuthority.flushRequestQueue
```

That's a `try!` inside SwiftUI that fails while it applies a change to a stack's bound path. It most likely fires
when the sidebar moves away from New, not in Settings itself. `AppContainer.navigationStack(for:)` puts a different
stack in the one split-view detail column for each screen. Two of those stacks bind a path (`newPath` and
`router.listsPath`), and the rest are unbound. Leaving New while `newPath` still holds Union Hall swaps a bound,
non-empty stack for an unbound one in the same column.

**Decisions pinned:**
- Reproduce it first, in an iPad simulator on the Release configuration: New → a source → Sources → gear. If that
  doesn't trip it, try other sidebar moves away from New or Lists with a path pushed. Record which one crashes.
- Fix it at the cause. Give each detail stack its own identity (`.id(screen)`), so SwiftUI builds the column's
  navigation state fresh instead of diffing one stack's path against another's. Then reset a screen's path when the
  sidebar leaves it, unless the fix works without that. Use the same rule for `listsPath`. On the iPhone the
  `TabView` keeps a stack per tab and needs no change, but test it too.
- Done when the move that reproduced it, repeated ten times, doesn't crash, and the same holds for Lists with a list
  pushed.

### D — Capture's review can't be saved on the iPad

Jon ticked listings in Capture's review panel, and they never reached Coming up. Only screening in New did.
Ticking only marks a row, and the save is **Keep n · Clear m** in `ScreenList`'s toolbar. Jon's screenshot of the
panel shows the row with its check and no toolbar at all: no title, no Back, no save. The inspector drops the
toolbar of the `NavigationStack` inside it, as the comment above `CaptureScreen`'s `.toolbar` warns. So on the
iPad a review started from Capture can't be saved, and its ticks are lost.

**Decision pinned:** A's in-panel save button fixes it. `ScreenList` stops depending on a toolbar for its save, its
Back and its title. Sort can stay in the toolbar where one shows, and goes in the panel's header where it doesn't.
Done when a Capture review on the iPad, in the inspector, saves, and the kept listing appears in Coming up.

### E — The place sheet: actions and standing first, details behind Edit (M4 S2 passed; design)

`PlaceDetailView` is one long form, laid out in the order the data was built rather than how it's used: pictures,
then Place (name, kind, address, Maps, website, standing, meals, note), the pictures section, Labels, When, Visits,
Lists, Stay plan, Delete. The things Jon and Wendy actually do with a place (log a visit, add it to a stay, set
where it stands) are spread out and sit below the fold. It also mixes two save models. Visits, stay pins and
accepted labels save at once. Standing and every field wait for **Save**, and **Cancel** throws them away.

**Decisions pinned:**
- **The sheet opens as the place, not as a form.** Everything that's an action applies immediately. The fields go
  behind **Edit**, the way Contacts works. The toolbar shows **Done** and **Edit**. In Edit, it shows **Cancel** and
  **Save**, and those cover only the fields.
- **The order, top to bottom:**
  1. **Header:** the cover picture (shorter than today), the name, and one metadata line joined with middle dots:
     kind, meals for food, a neighborhood label if it has one, and the season when it has one ("Ends Jan 5",
     "Next on Jun 1", see G).
  2. **Actions:** one compact row of equal buttons, each an icon over a short label, the way Apple Maps does it:
     **Log visit** · **Add to stay** · **Maps** · **Website**. Website shows only when the place has one. Each one
     opens what it opens today.
  3. **Standing:** two rows of chips, one choice across both rows, applied on tap:
     - **Interest:** High priority · To try · Someday · Not for us
     - **Evaluate:** Tried · Our place · Would return · Once was enough

     The chosen chip uses the house selected-chip style (accent fill at about 20%, accent foreground, semibold).
     Each chip carries a small SF Symbol. The rows' labels tell the groups apart, so no extra colors.
  4. **Labels:** the chips, suggestions, **Accept all** and **Add label**, as today.
  5. **Note,** as text, when there is one.
  6. **Visits:** the history, newest first, with swipe to delete. It shows only when there's a visit, since
     **Log visit** is up top.
  7. **Lists:** the badges, as today, when it's on one.
  8. **Pictures:** the strip, cover choice, reorder, **Add from Photos** and **Find pictures**.
- **Edit holds the fields:** name, kind, address, website URL, meals, note, When (with G's status line), and
  **Delete place** at the bottom.
- The same layout serves iPad and iPhone. On a narrow iPhone the action labels may shorten, but the four stay in
  one row.
- `PlaceStanding` and its raw values don't change, and no schema changes. The delete dialog keeps "Mark Not for us".
- Read jon-platform `ui-and-platforms.md` § Controls before building it: chip selection, metadata lines, and color
  only to tell things apart.

### F — Months show as "M11" (M4 S4)

The When section's month pickers read "M11", "M01". `MonthDayPicker` takes `Calendar.newYork.monthSymbols`, and
that `Calendar(identifier: .gregorian)` has no locale, so it gives the root locale's symbols.

**Decision pinned:** month names come from a calendar with the user's locale (`Calendar.newYork` sets
`locale = .autoupdatingCurrent`, or the picker formats with `Date.FormatStyle`). A unit test asserts month 11 reads
"November" under `en_US`. Check the stay plan and anywhere else `Calendar.newYork` names a month or weekday.

### G — No deadline for the yearly park (M4 S4)

Jon set WNYC Transmitter Park (To try) to Every year, Nov 20 to Jan 5, saved it, and saw no deadline anywhere he
looked. His screenshots are of Places. Its row there reads just "WNYC Transmitter Park", while other rows read
"Ended Nov 26" and "Next on Jun 1". By M6 S2d's wording, a row in season shows nothing. The deadline lives only in
Coming up → Deadlines, which `WhatsOnProjection.makeDeadlines` fills for a To try place in season and ending within
60 days. `PlaceSeason.resolve` handles a season that crosses the new year. So a place about to close says nothing
where Jon is looking at it.

**Decisions pinned:**
- A row whose season ends within the Deadlines window (60 days) reads "Ends Jan 5", like "Next on Jun 1". A place in
  season with a later end still shows nothing.
- The editor's When section shows one line under the dates: "In season · ends Jan 5", "Out of season · next on
  Jun 1" or "Ended Nov 26", from the same `PlaceSeason`.
- Coming up → Deadlines already shows "Ends Jan 5" (Jon confirmed on device), so this is wording only. Add a
  projection test for Nov 20 to Jan 5, today Dec 5, To try, so it stays that way.

### H — Add place inside Apple's callout (M4 S3 / device-pass-fixes)

The sheet said **Add place** sits beside Apple's detail. As built, it's the blue button above the map, and Apple's
callout itself carries only Apple's content ("Open in Apple Maps"). `.mapFeatureSelectionAccessory(.callout)` can't
take our buttons. Jon wants the action where his eye is, at the place.

**Decisions pinned:**
- Keep Apple's callout, since it has the hours and ratings, and add our own pill right at the selected place: an
  `Annotation` at the feature's coordinate, anchored just below Apple's pin, reading **＋ Add place**, or **Open
  place** when it's already one of ours. One tap does what the bar's button does today.
- The bar above the map stays as the fallback, so iPhone and keyboard paths still work.
- If an annotation can't stay visible while Apple's callout is up, stop and ask, naming what was tried. The fallback
  would be our own callout built from the `MKMapItem`, which gives up Apple's ratings and hours.

### I — Our own places can't be tapped on the map (M4 S3 / M6 S2d)

Once a map place becomes one of ours, tapping its pin does nothing. M6 S2d's card ("tap a pin: a card points at
it") should open. The pins are `Marker`s tagged with the place's ID. A tap selects one, and `handleMapSelection`
sets `selectedPlaceID` and `.card(id, .pin)`. That swaps the `Marker` for an `Annotation` whose button carries the
`.popover`. A likely cause is that the popover is asked for on a view inserted in the same update, so it never
presents. Apple's own POI on the same spot may also be taking the tap.

**Decisions pinned:**
- Reproduce it on the iPad simulator with a place added from an Apple POI, and with a dropped pin.
- Done when tapping any of our pins opens its card every time, including a pin that sits on an Apple POI, on iPad
  and iPhone. Our pin wins over Apple's POI at the same spot.
- The card is the fun part. Keep the cover picture, standing, labels and list commentary on it (M6 S2d), and add
  **Open place** and **Open in Apple Maps**.

### J — A dropped pin is hard to remove (M4 S3)

The place editor's last row is **Delete place**, below Stay plan, so it's there but out of sight. Jon didn't find it.

**Decisions pinned:**
- Places list rows get a trailing swipe: **Delete** (destructive, with the same confirmation as the editor's), and
  **Not for us**.
- Our pin's card (I) gets **Delete** for a dropped pin only, since a pin is the usual thing to throw away.
- **Delete place** moves to the bottom of E's Edit mode.

### K — "Went" is a button that never becomes a status (M4 S5)

Each pinned place in `StayPlanView` has a bordered **Went** button that opens Log visit. After the visit saves,
the row looks exactly as it did, so nothing says it worked. "Went" also reads as a status ("we went"), while the
button is really the action "log a visit". `StayPlanProjection` already works out which pins have a visit during
the stay (`visitedIDs`, used for Didn't get to), but it doesn't give that to the rows.

**Decisions pinned:**
- `StayPlanPlace` gains the pin's visit during this stay (`visit: PlaceVisit?`, the latest one), from the same
  in-stay visits `didntGetTo` uses. A projection test covers a pin with and without a visit.
- **Not visited yet:** the row's button reads **Log visit**, the same verb as the place sheet's action (E).
- **Visited:** the button gives way to a status. A green `checkmark.circle.fill` and "Went · Thu · Dinner" show
  where the button was, with the verdict when one was chosen ("Went · Thu · Our place"). The place's name stays at
  full strength: the plan is a record of the stay too, not a to-do list to grey out. Tapping the status opens the
  place, where the visit can be edited or deleted.
- The change shows the moment the visit saves, since the rows observe the visits. Nothing else needs to confirm it.
- A second visit to the same place in the same stay goes through the place sheet's Log visit or the row's context
  menu (**Log another visit**), not a second button.

### L — The errands list can be chosen once and never changed (M4 S6)

The Reminders list behind errands is picked only through **Set up errands**, in the stay plan's This stay section.
That button disappears once a list is chosen (`StayErrandsModel.shouldOfferSetup`), and nothing else offers the
picker. So a wrong pick, or a list that's later renamed or replaced, can't be fixed in the app. The choice is per
device (`@Shared(.appStorage("brightLightsRemindersListID"))`), which is right, since a Reminders list ID belongs to
the device's store. But it means each of Jon's devices and Wendy's phone pick separately, with no hint of that.

**Decisions pinned:**
- Settings gains an **Errands** row: "Reminders list" with the chosen list's name, which opens the same
  `RemindersListPicker`. If Reminders access isn't granted, it runs the same request first. A **None** choice
  turns errands off on this device.
- The stay plan's This stay section names the list in its footer ("Errands from Reminders · NYC"), so it's clear
  which list is showing.
- If the stored list no longer exists, the plan shows **Set up errands** again instead of an empty section.
- The list choice stays per device, and no schema changes.

## Tests

- **Projections and logic:** `StayPlanProjection` gives a pin its in-stay visit (K). `WhatsOnProjection` lists
  the park case, Nov 20 to Jan 5, today Dec 5, To try, with "Ends Jan 5" (G). The month picker names month 11
  "November" under `en_US` (F). The taste-note match on a listing finds a performer's note and a venue's note,
  case-insensitively, and ignores the rest (B). The round's prominent step follows A's rule for each state, tested
  as a pure function of the capture report, the source's due state and the unscreened count.
- **The crash (C):** a UI test on the iPad simulator, if one can drive the sidebar. Otherwise the reproduction and
  its ten clean repeats go in the PR, step by step.
- Every place, performer and note in tests is invented: the repo is public.

## Not in this effort

- Adding or removing sources in the app. The registry (`docs/sources/registry.json`) stays the only way.
- Our own map callout replacing Apple's, unless H's annotation proves impossible. If it does, stop and ask.
- Errands lists shared across devices, or any change to how errands sync.
- Any change to `PlaceStanding`, its raw values, or any synced column.

## Done when

- Every "Decisions pinned" above is built, or the PR says why one isn't, with what was tried.
- C's reproduction no longer crashes in ten tries, and the same holds for Lists.
- On the iPad simulator, a Capture review in the inspector saves, and the kept listing shows in Coming up (D).
- Tests above pass, the build is green through `quiet-run`, and SwiftLint is clean.
- Screenshots in the PR, iPad and iPhone simulator: the Capture bar in each step state, at full width and at its
  narrowest; the place sheet, in view mode and in Edit; a stay plan with a visited pin.

## Device gate (Jon)

On TestFlight on the iPad:
1. **Capture:** open a due source. The status line says what was read, and the next step is the filled button.
   Review a listing in the panel and save it. It appears in Coming up. Then **Done**, then **Next**. Narrow the
   window in Split View: nothing wraps.
2. **Crash:** open a source in New, then go to Sources → Settings. No crash. Do the same from Lists with a list
   open.
3. **Place sheet:** open a place. The actions and Standing come first. Tap **Our place**, and it's set without
   Save. **Edit** shows the fields, and the months read November, not M11. The park's row and When line say
   "Ends Jan 5".
4. **Map:** tap an Apple Maps place. **＋ Add place** sits at the place, and one tap adds it. Tap one of our pins:
   its card opens. Swipe a dropped pin's row and delete it.
5. **Stay plan:** **Log visit** on a pin. The row turns to "Went · …" with a green check.
6. **Errands:** Settings → Errands shows the list's name, and changing it changes the plan's errands.
7. **Taste:** open a listing by a performer with a note. The note shows in its Taste section.
8. On the iPhone: repeat 1, 3 and 4.
