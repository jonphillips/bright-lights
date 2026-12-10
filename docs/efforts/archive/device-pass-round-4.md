# Effort — Device-pass round 4

**Status:** Ready · **Summary:** Fixes from Jon's 2026-12-10 iPad session on the M8 build. Tapping one list card
pushes every list, and moving around inside a list crashed the app in SwiftUI's handling of the Lists path. Going
from a map card or Apple's callout to a place's detail flashes the card and the sheet and then shows nothing. On
the Lists map, a tap on our pin sometimes opens Apple's callout instead. No schema change.

**Implements:** [ADR-0011](../../decisions/0011-place-lists.md) D10 (Lists gets its own screen), M8 S2's gallery
([M8](../../milestones/archive/M8-lenses.md)), and Device-pass round 3's pin rules
([brief](device-pass-round-3.md)). jon-platform `ui-and-platforms.md` for navigation. Branch
`effort/device-pass-round-4`.

**Order of work:** A, then B, then C, then D. One PR, with a commit for each.

## What Jon saw (2026-12-10, iPad, TestFlight)

- "If I tap on one of the lists (I have 4), it looks like all 4 lists get pushed onto the navigation stack."
- "Sometimes tapping on a place pin works, sometimes not. Sometimes when it brings up the Apple preview, I tap to
  go to the place and then [the] place popover shows up and disappears and then the half sheet shows up and
  disappears. Actually that happened once on regular maps too."
- "Looked at NYTimes list, indicated I'd been to one, tried to navigate around and had a crash." The crash is
  `EXC_BREAKPOINT` on the main thread: `swift_unexpectedError` (a `try!` inside SwiftUI) under
  `NavigationColumnState.boundPathChange(to:environment:)`, from `NavigationAuthority.flushRequestQueue()`. On the
  iPad, the bound paths are `AppRouter.newPath` and `AppRouter.listsPath`, and he was on Lists.

## The work

### A — One tap, one list

M8 S2 put the list cards in a `LazyVGrid` inside **one** `List` row (`ListsView.galleryContent`), and the lens cards
in another. A `List` row with several `NavigationLink`s or buttons fires all of them on a tap, so one tap appends
`.list(id)` for every card. The lens section has the same shape and will do the same with two lenses or more.

**Decisions pinned:**
- **Write the UI test first, and see it fail on `main`.** Seed three lists and two lenses (invented names), the
  way `NavigationAndReviewUITests` seeds. Lists → tap the second list's card → its title shows, and one Back
  returns to Lists. The same for the second lens. Run it on an iPad simulator through `quiet-run`.
- **The gallery leaves `List`.** A `ScrollView` with a `LazyVStack` of the two sections, each a header and a
  `LazyVGrid`, with every card its own `NavigationLink(value:)`. Cards keep their context menus, look and
  order. The empty states stay as they are.

### B — The crash on the Lists path

The likeliest cause is A. After one tap, `listsPath` holds four routes that SwiftUI never pushed itself. Then a
place's **Lists** badge (`PlaceDetailView`, the `membership.badgeText` button) calls `dismiss()` and
`router.openList` in the same update, which replaces the path while the sheet is still leaving. Either could put
SwiftUI's path and its column state out of step, and that is where the `try!` sits.

**Decisions pinned:**
- **Reproduce first, on `main`, in a UI test.** Seed four lists, one with a to-try place. Lists → tap a card →
  check the place's circle and skip the verdict → tap the row → **Open place** → tap its Lists badge → Back →
  tap another list. Also run it with the place opened from the map pane. If it crashes on `main`, it's the
  regression test. If it doesn't crash on `main`, keep it anyway, say so in the PR, and don't add guesswork
  fixes beyond the next bullet.
- **Never change a bound path while a presentation is leaving.** The badge dismisses the sheet, and
  `openList` runs once it's gone: the presenter's `onDismiss`, or a route the presenter applies on dismissal. Not
  in the same update. The same goes for `openLens` and `PlaceLensDetailView`'s delete.
- **`openList` to the list already on top is a no-op,** not a replace.

### C — From a card or callout to the place, once

Two state machines fight when a map presentation hands off to the detail:

- **The Lists detail** (`PlaceListDetailView`): the row popover's and the pin popover's dismissal setters call
  `model.show(nil)` unconditionally. **Open place** moves `destination` from `.card` to `.openPlace`, the popover
  leaves, its setter fires, and it clears `.openPlace`. That's "the popover shows and disappears, then the sheet
  shows and disappears." Places already guards its setters (`PlacesView.cardDestination`); Lists didn't get it.
- **The Places map's pill** for a saved place under Apple's callout (`PlaceMapAction.open`) sets
  `.detail(existing)` while Apple's callout is still selected. Clearing `mapSelection` then runs the
  `onChange`s that move `destination` again. `addPendingMapPlace` already avoids this for **Add** (#89): it clears
  the presentation, yields, then acts.

**Decisions pinned:**
- **Every dismissal setter is guarded:** it clears the destination only if the destination is still its own
  case and id, as in `PlacesView.cardDestination`. That covers the Lists detail's row and pin popovers, the
  `.openPlace` and `.been` sheets, and the lens shelf views if they share the pattern.
- **One way to open a detail from a map presentation,** on both maps: clear the card or callout
  (`destination = nil`, `mapSelection = nil`), `await Task.yield()`, then present the detail. The pill's
  **Open place**, the card's **Open place**, and the Lists map's card all use it. Name it once in each model, or
  share it if the two models make that natural.
- **UI tests:** Lists → a list → map pane → tap a pin → **Open place** → the detail stays up. Then tap a row →
  **Open place** → the detail stays up. Places → Map → tap our pin → **Open place** → the detail stays up. Apple's
  callout can't be driven from a UI test, so Jon checks that path on the device.

### D — On the Lists map, a tap is ours

The Lists map shows Apple's points of interest and lets them be selected. A list place usually sits on its Apple
POI, so a tap can land on Apple's and bring up its callout instead of our card. Round 3 made our pin win on the
Places map, and the Lists map didn't get it.

**Decisions pinned:**
- **The Lists map hides Apple's points of interest** (`.mapStyle(.standard(pointsOfInterest: .excludingAll))`).
  It's a map of one list's places, and adding places happens on the Places map. So every tap there is on our pin.
- **A selected pin stays tappable.** Today the selected pin turns from a `Marker` into an `Annotation`, so the view
  you just tapped is replaced. Keep that if the UI test in C passes twice in a row (open, dismiss, tap again → it
  opens). If not, use an `Annotation` for every pin on the Lists map. A list holds at most a few hundred places.

## Tests

- A's and C's UI tests fail on `main` and pass after the fix. B's test is kept whether or not it crashed on `main`,
  and the PR says which.
- The guarded setters as unit tests on `ListsModel` where the logic lives there.
- `AppRouter`: `openList` to the list already on top leaves the path alone.
- Every name in a fixture is invented: the repo is public.

## Device pass

The completing PR adds this gate to `device-passes.md`:

`- **Device-pass round 4:** TestFlight, iPad. Lists → tap one list card → only that list opens, and one Back returns
to Lists; the same for a lens. In the Times' list, check a to-try place and skip the verdict, open the place, tap
its Lists badge, go Back and open another list → no crash. On the list's map → tap a pin → its card, never Apple's;
Open place → the place stays open. Tap a row → Open place → it stays open. Places → Map → tap an Apple restaurant
you've saved → Open place → the place opens once and stays. Repeat the list taps on the iPhone.`

## Not in this effort

- Sluggishness while labeling and editing pictures: [responsiveness](../responsiveness.md), next in the queue.
- Hand-editing hours: [hours-by-rule](../hours-by-rule.md), after that.

## Done when

- A's and C's UI tests passed only after the fix, and B's test is in.
- The build is green through `quiet-run`, and SwiftLint is clean.
