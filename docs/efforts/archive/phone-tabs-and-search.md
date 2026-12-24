# Effort — One bar on the iPhone, a search box in Places, and visit rows you can tap

Status: Ready
Summary: Jon's device pass of 2026-12-24. On iPhone, every screen under More has two navigation bars, one of them ours and one the system's; the app gets its own More tab, with Places and Lists out in the tab bar. Places on iPhone gets a search box above the list. On iPad, the visit screen's info button opens the place and the rest of the row selects its pin. One dispatch, no schema change.

**Implements:** [ADR-0011](../../decisions/0011-place-lists.md) D10 as amended here (Lists is a tab on iPhone), and
[ADR-0008](../../decisions/0008-the-stay-plan.md) Amendment 3's visit screen. Every fixture is invented.

- [ ] Dispatch 1 — D1 to D3

## D1 — The iPhone's tabs

**What's wrong.** In compact width `AppContainer` puts eight tabs in a `TabView`. An iPhone shows four and moves the rest
under a system **More** tab, which has its own navigation controller. Our screens bring a `NavigationStack` each, so
they get two bars: Settings → Errands and calendar shows two back buttons, and Places and Stays have their
toolbar pushed down a row.

1. **Four tabs and our own More:** Next visit (or Current visit), Places, Lists, Coming up, More. More holds Events to Review,
   Capture, Stays and Settings, in that order. It's the order in Jon's #236, which this replaces. The iPad and Mac sidebar
   doesn't change.
2. **More is one `NavigationStack`** whose root is a list of those four screens, with their symbols, and it pushes the
   chosen one. A screen in it brings no stack of its own (jon-platform `ui-and-platforms.md`, "A screen inside the app
   shell"). The `TabView` never has more than five tabs.
3. **`router.selection` stays the one source of truth,** so its callers don't change. Setting it to a screen under More, as
   `router.capture(_:)`, the stays ribbon and **Review** do, selects More and shows that screen, replacing whatever was
   pushed there. Tapping More from another tab returns to the screen last open there. Going back to More's list leaves no
   screen selected; at regular width that still shows Coming up. Changing width keeps the screen.
4. **Badges.** The Events to Review and Capture rows show their counts, and the More tab shows the two added together.
5. Update the compact branch of `selectSidebar` in `BrightLightsUITestCase.swift`: it looks for the system More's table.
   That edit runs every UI-test class.

**Tests,** in `BrightLightsTests/AppRouterTests.swift`, on a pure mapping from the selection to a tab and More's path:
each screen lands on its tab; `capture(_:)` from Places lands on More showing Capture; from Settings under More to Capture,
the path holds Capture alone; back to More's list, then another tab, then More, shows the list; the tabs and More's
screens together are every `AppScreen` once, and there are at most four tabs beside More.

## D2 — Find a place

iPhone only (compact width), with **List** showing. The map has its own box, and on iPad that box is always beside the list.

1. **A search box above the list,** always visible, prompt "Find a place": `.searchable` with the navigation bar drawer
   always displayed. To pay for the room, the Places title is inline on iPhone.
2. **While it has text, it searches every saved place,** whatever the chips say, Not for us included. The chat banner, the filter
   chips and the List/Map picker hide until it's cleared, then come back as they were. A search that obeyed a chip set last
   week would hide the place he's looking for.
3. **It matches the name,** ignoring case and accents, the way the map's box does. Share
   `PlaceMapSearchResult.matchingPlaces`'s matching, without its limit of five. Results keep the list's rows, badges,
   sections by standing, and row actions.
4. **Nothing found:** "No saved place matches “…”", with **Search Apple Maps**, which opens Add place with the text already
   typed (`AddPlaceView.initialQuery`).

**Tests,** in the package: the matching finds "Café Invented" for "cafe" and a word in the middle of a name, returns more than
five, stays in the household, includes Not for us, and ignores a kind filter; spaces alone count as no text.

## D3 — The visit screen's rows

**What's wrong.** Jon, on Next visit: tapping a row centers its pin, which is right, but the info symbol and the arrow do nothing,
and only a tap at the row's edge opens the place. From reading `StayPlanView.placeRow` and `ReservationRow`: the info symbol is
a `NavigationLink` inside a list row, so the list makes the whole row the link and draws its own arrow, and
the row's `simultaneousGesture(TapGesture())` takes the taps that land on its content. That's a reading, not a run, so write the
failing test first, and if the cause is something else, say so in the PR.

1. **At regular width, two targets.** The info button opens the place; it's a real `Button` with a hit area of at least 44 points, driving a
   navigation destination. Anywhere else on the row, padding included, selects the pin. There's no arrow. **Log visit** still logs, and
   **Went · Sat** opens the place, as now. The context menu doesn't change.
2. **On iPhone, one target.** The row opens the place, with the arrow, since the map isn't beside it. A reservation row does the
   same, where today its text does nothing.
3. **Every row on the screen that selects a pin follows this:** pinned places, places under This stay, reservations, and calendar events,
   whose info button keeps opening the event. No tap gesture is layered over a row's own controls.

**Tests,** in `StaysUITests`, landscape iPad: tap **Details for** a pinned place → its detail opens; tap the middle of the same row →
no detail opens and its pin is selected; the same two for a reservation row. The two info taps should fail on `main`; the
PR says whether they did.

## Done when

- The tests above pass, each cited in the PR body with `file:line`.
- `scripts/verify` is green, and closeout (ADR-0005 D16).

## Device pass

`(feel)` TestFlight, iPhone then iPad. On iPhone → More lists Events to Review, Capture, Stays and Settings → Settings → Errands and
calendar → one back button → Stays → its plus sits level with the back button. Places → type part of a name with a chip on → the
place shows, whatever the chip → clear it → the chips are back. On iPad → Next visit → tap a row → its pin centers → tap its info symbol →
the place opens. Tell the architect whether the four tabs are the right four, and whether Places still feels crowded above the list.

## Out of scope

- A sort by number of lists in Places. Lists → On several lists is that order (ADR-0011 Amendment 6).
- Running UI tests on an iPhone simulator. `scripts/app-tests` uses the iPad only, so the single bar is Jon's to see.
