# Effort — Place surfaces

**Status:** Ready · **Summary:** Clean up the three surfaces Jon uses most: the Places filter bar gets one consistent
control style, the place card becomes where you act on a place (standing, log a visit, add to a stay) and sizes to fit
its content, and the place detail becomes where you describe a place, with the note always visible. No schema change.

**Implements:** jon-platform `ui-and-platforms.md` § Controls. Branch `effort/place-surfaces`.

## What Jon saw (2026-12-10, iPad, TestFlight)

- **Places filter bar:** "come up with a more attractive and more delineated set of UI affordances." It has five
  control styles in two rows: tinted bordered kind buttons, a stretched segmented control, a filled "Any meal"
  capsule, link-like text menus with no chevron (More, Open, On a list), and a bordered Labels button. "More" holds
  both the extra meals and the Not for us / Hide out of season toggles, and nothing shows when those toggles are
  on. The second row doesn't scroll, so it cramps on iPhone.
- **Card (Taqueria Ramirez, from a list row):** a long list blurb pushes the buttons below the fold. "Probably
  should just show the whole thing." `PlaceCard` wraps everything in a `ScrollView` at `idealHeight: 520`.
- **Card → detail (Kirbee's):** "This popover feels like mostly a waystation to the edit half sheet." The card
  shows Website, Maps and Open place. The actions you take (Log visit, Add to stay, standing) are only on the
  detail.
- **Detail (scrolled, Chez Ma Tante row behind it):** "the header image is somehow affecting what the rest of the
  panel thinks its size is." On screen, the last Interest chip (Not for us) and the last Evaluate chip (Once was
  enough) are cut down to their icons, and a ghost "Edit" shows under the glass Done button. `PlaceImagePage`
  sizes its image to `maxHeight: 250` inside a header framed at 160.
- **Note:** "do we not have a Note field here?" `Place.note` exists, but it's only editable inside Edit and only
  shown on the detail once it has text.

## The work

### A — Filter bar: one style per job

**Decisions pinned:**
- **The rule:** a mode you always have exactly one of is a segmented control; an optional filter is a chip. Every
  chip uses one shared view (`PlaceFilterChip`, private to the app), so the bar has two styles, not five.
- **Row 1, kind:** chips in the existing order. Each chip has its `PlaceKind.symbol` (the glyph its map pins use)
  and the title; **All** has no symbol. The selected chip has an accent fill at 20% with accent, semibold text. An
  unselected chip has primary text on `.quaternary`. This replaces `PlaceKindFilterButton`.
- **Row 2, standing then narrowing, in one horizontal `ScrollView`** (indicators hidden) so iPhone gets every
  control:
  1. **Standing** stays a segmented control (To try · Tried · Everything), sized to its content, not stretched.
  2. **Meal** (Food only): one menu chip holding Any meal, Lunch, Dinner, Breakfast, Late night with a checkmark on
     the current one. The meal "More" menu is gone.
  3. **Open:** menu chip, items as today (Any, Today, divider, weekdays), checkmark on the current one.
  4. **List:** menu chip, items as today, checkmark on the current one.
  5. **Labels:** chip with a `tag` symbol that opens the existing label-filter sheet. It has no chevron because it
     opens a sheet, not a menu.
  6. **Filters:** chip with `line.3.horizontal.decrease` holding the two toggles (Not for us, Hide out of season).
  7. **Clear:** an `xmark` chip, shown only while a narrowing filter is set. It resets Meal, Open, List, Labels and
     both toggles to their defaults. It doesn't reset kind or standing.
- **A chip shows its state.** Unset, it reads as its dimension ("Meal", "Open", "List", "Labels") on `.quaternary`.
  Set, it reads as its value ("Dinner", "Open today", the list's short name, `Labels 2` with the count in semibold
  after the label) with the selected style from row 1. Filters is "set" when either toggle departs from its default
  and then reads `Filters 1` or `Filters 2`. Every menu chip ends in `chevron.down`.
- **The bar** keeps `.background(.bar)`, gets a hairline `Divider` below it, and its leading inset matches the list
  cards' leading edge on iPad regular width.
- **Toolbar:** Add place becomes a visible `+` button (`primaryAction`). The `…` menu keeps From Chat and Paste from
  Chat. Aligning those with the house AI menu is out of scope.
- No stored key changes: the `@Shared(.appStorage)` keys and their values stay as they are.

### B — The card is where you act

**Decisions pinned:**
- **Order, top to bottom:** picture (height 150, fills the width, clipped) → name → metadata line (kind · standing ·
  season, then the facts and hours summaries as today) → **action row** → note (if any, up to 4 lines) → the list
  entries as today → **Details** button. The action row comes before the list entries, so a long blurb never hides
  it.
- **The action row:** a **standing menu chip** (component C below), then icon-and-caption buttons: **Log visit**,
  **Add to stay**, **Maps**, and **Website** when the place has one. These are the same actions, sheets and code
  paths as the detail's buttons today (`LogPlaceVisitView`, `AddPlaceToStayView`). Each sheet is presented from the
  card, and the card stays open under it. If SwiftUI won't present a sheet from the popover on iPad, stop and label
  the PR `question-for-architect`; don't dismiss-then-present.
- **The card sizes to its content.** Width 360. Drop the `idealHeight: 520` and the unconditional `ScrollView`. Use
  `ViewThatFits(in: .vertical)` (the content, else the same content in a `ScrollView`) so it scrolls only when it
  can't fit on screen. Every list blurb shows in full.
- **Details** (`info.circle`, bordered, not prominent) replaces "Open place". Delete, for dropped pins, stays as it is.
- The Website and Open in Apple Maps links at the bottom of the card go away, since the action row covers them.
- `PlaceCard` is used by Places, Lists and the lenses. All three get the new card. Its init gains what it needs
  (the current person for standing and visits), and nothing else changes at the call sites.

### C — The shared place action row

**Decisions pinned:**
- **One view, `PlaceActionRow`, shown at the top of both the card and the detail.** It holds the standing menu and
  the action buttons from B.
- **The standing menu chip** shows the current standing's symbol and title, with a chevron. Its menu has two
  sections, **Interest** (High priority, To try, Someday, Not for us) and **Evaluate** (Tried, Our place, Would
  return, Once was enough), using today's titles and symbols, with a checkmark on the current one. Choosing one
  calls the same `Place.setStanding` path the detail's chips call today.

### D — The detail is where you describe a place

**Decisions pinned:**
- **The Interest and Evaluate sections go away.** The `PlaceActionRow` under the name replaces them, and so does
  the truncated chip rows.
- **Note is always visible**, as its own section right under the action row: an inline
  `TextField("Add a note", axis: .vertical)` that saves on submit and when focus leaves (one write, through the
  same save path Edit uses, stamping `authorID` and `updatedAt`). The note field leaves the Edit form.
- **Section order:** picture header → name, metadata, action row → Note → business status banner → Hours → facts
  → Labels → Visits → Lists → Pictures.
- **The picture header:** one height. The page image fills the header's width (`scaledToFill`, clipped) at 180
  tall, with the source caption overlaid at the bottom over a material, so nothing inside the header can report
  a size larger than the header. Write a snapshot or UI test at the iPad sheet width with a portrait picture, a
  wide picture and no picture, and confirm the Form's rows are the same width in all three.
- **The ghost "Edit" under Done:** reproduce it on an iPad simulator (open a place with labels, scroll to Labels).
  If it's ours, fix it. If it's the system's glass toolbar showing scrolled content, write that in the PR and
  leave it.

## Tests

- UI test: Places → tap a row → the card shows the standing chip, Log visit and Add to stay without scrolling →
  set standing to Someday from the card → the row's standing reads Someday.
- UI test: open a place's detail → type a note → Done → reopen → the note is there, and the card shows it.
- UI test: set Meal, Open and one toggle → Clear appears → tap it → all three are back to their defaults, and kind
  and standing are unchanged.
- Unit test for the chip-title logic (unset and set titles for each chip, the Labels and Filters counts), as a
  pure function in `BrightLightsPlaces` beside `PlaceFilter`.
- Every fixture is invented: the repo is public.

## Device pass

The completing PR adds this gate to `device-passes.md`:

`- **Place surfaces:** TestFlight, iPad and iPhone. Places: the filter bar reads as kind chips, then standing,
then chips that show what's set; Clear resets them. Tap a place with a long list blurb → the card fits without
scrolling and shows the standing chip, Log visit and Add to stay → change the standing from the card. Details →
write a note → it shows on the card next time. Tell the architect what still looks off.`

## Done when

- A, B, C and D are in, and the tests above pass.
- The PR has before and after screenshots of the Places bar (iPad and iPhone), the card with a long blurb, and the
  detail's header and note.
- The build is green through `quiet-run`, and SwiftLint is clean.
