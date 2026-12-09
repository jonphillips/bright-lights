# Effort — Device-pass round 3

**Status:** Ready · **Summary:** Two fixes from Jon's 2026-12-09 iPad run of sittings 1–2. Our own pins on the
Places map open their card again, with a UI test this time so it stays fixed. Every listing links to its page, in
Coming up and in New, not only those with a ticket link: a nullable `eventURL` on `listings`, so this effort has a
schema change. New is renamed **Events to Review**.

**Implements:** M4's map ([M4](../../milestones/archive/M4-places.md)), Device-pass round 2's pin card (I), which
search on the map broke, and [ADR-0004](../../decisions/0004-one-extraction-engine.md) (what extraction keeps).
jon-platform `ui-and-platforms.md` § Controls for the new buttons. Branch `effort/device-pass-round-3`.

**Merges.** B adds a column to a synced table, so the architect escalates the PR with its schema analysis, imports
the field to Development at review, and Jon merges it and deploys it to Production.

**Order of work:** A, then B, then C. One PR, with a commit for each, so a review can follow them.

## The work

### A — Our pins open their card (the third time)

On the iPad, on build 113, tapping one of our pins on the Places map does nothing. Device-pass round 2 (I) fixed
this, and Search on the map (#97) broke it again: it's in 113 and wasn't in the build Jon passed on 2026-12-05. #97
made two changes to the Places map, and either one could be the cause:

- **A tap gesture over the whole map.** `.simultaneousGesture(SpatialTapGesture())` clears the search pill. A tap
  gesture on a `Map` can keep MapKit from selecting a `Marker`, which means `mapSelection` never changes.
- **The card moved off the pin.** The `.popover` used to sit on the selected pin's `Annotation`. Now it's on the
  `Map`, anchored at a rect from `proxy.convert`, so a pin can be selected and still show no card.

The Lists map (`ListsView`) still has the card on the pin's annotation and no tap gesture over the map. Use it as
the reference.

**Decisions pinned:**
- **Write the UI test first, and see it fail on `main`.** Add it to `BrightLightsUITests`, seeded the way
  `NavigationAndReviewUITests` is (a launch argument that writes invented data). Seed one place with coordinates.
  Places → Map → tap its pin → the card's **Open place** exists. Tap it → the place's detail opens. Then dismiss it,
  tap the pin again, and the card opens again. Run it on an iPad simulator through `quiet-run`.
- **If the test passes on `main`, stop.** Don't fix by guesswork. Push the test, label the PR
  `question-for-architect`, and say what the test saw. You may drive the simulator by hand only to diagnose this
  case, for at most ten steps (jon-platform `agent-collaboration.md` § A runtime check is either a UI test or Jon's).
- **The fix keeps what #97 added:** a search result still opens its card or its pill, and a tap elsewhere on the
  map still clears the search pill. If that dismissal can't be a tap gesture over the map, clear the pill when
  `mapSelection` changes or the camera moves, and say which you chose in the PR.
- **Our pin wins over Apple's POI at the same spot**, as round 2 (I) pinned.

### B — Every listing links to its page

The listing detail shows **Tickets** only when the listing has a `ticketURL`. The JSON-LD rung falls back to the
event's own URL, but the model rung reads `eventURL` and uses it only as the listing's identity. So a listing read
by the model with no ticket link has no link at all, and New has no link on any row. Jon can't open the event to
decide.

**Decisions pinned:**
- **Migration "Add listing event URL v17": `listings.eventURL TEXT`, nullable.** `Listing.eventURL: String?`, the
  column in `cloudkit-expected-fields.txt`, and the schema tests. M8 S2's lenses migration becomes v18 (this PR
  updates the M8 brief's number).
- **`ExtractedListing` gets `eventURL: URL?`.** The model rung fills it from `eventURL`. JSON-LD fills it from the
  event's `url` (or `@id` when that's a web URL). `ticketURL` keeps today's values, fallback included, because
  the chat helper's `find_listings` reads it. Adapters fill `eventURL` where their data has an event page and leave
  it nil otherwise. Identity and `stableKey` don't change, so no listing is duplicated or orphaned.
- **`ListingOperations` writes it, and a changed `eventURL` counts as a change,** as `ticketURL` does. Existing
  listings get it the next time their source is read with a changed page, so the fallback below covers the rest.
- **The listing detail shows up to two links, in this order:** **Event page** (`eventURL`) and **Tickets**
  (`ticketURL`, only when it differs from `eventURL`). With neither, **Venue's calendar** opens the source's
  `listingURL`. Each opens in Capture, as **Tickets** does today.
- **New gets a link on every row:** a trailing borderless button with `arrow.up.right.square`, accessibility
  label "Open event page", for the same URL the detail would open first. It uses `openURL`, as the place sheet's
  **Website** does, and doesn't navigate in the app, so the screen's selections survive. The row's tap still means
  keep.
- **The chat helper doesn't change.** `find_listings` may start returning `eventURL` in a later slice, not here.

### C — New becomes "Events to Review" (Jon, 2026-12-09)

**Decisions pinned:**
- The sidebar item and the screen's title read **Events to Review**: `AppSection.new`'s title and `NewScreen`'s
  `navigationTitle`. The icon, the case name and the screen's behavior don't change.
- `NavigationAndReviewUITests` selects it by its new name.
- The docs say "Events to Review" where they mean this screen from now on. Don't rewrite the archive.

## Tests

- A's UI test, failing before the fix and passing after it.
- B: the model rung keeps `eventURL` separate from `ticketURL`; JSON-LD with an offer URL and without one; one
  adapter with an event link; `ListingOperations` updates a listing whose `eventURL` changed; the detail's link
  choice (event page, tickets only when different, the venue's calendar as fallback) as a pure function.
- The migration on a store with listings from v16. Every URL and venue in tests is invented: the repo is public.

## Device pass

The completing PR adds this gate to `device-passes.md`:

`- **Device-pass round 3:** Jon deploys listings.eventURL to Production, runs testflight and installs on the iPad,
then runs install-mcp-helper on the mini. Places → Map → tap one of our pins → its card opens; dismiss it and tap
again → it opens again; tap a saved place that sits on an Apple POI → our card, not Apple's. Search a place, then
tap empty map → the pill clears. What's on → Coming up → open a listing with no tickets → Event page or Venue's
calendar opens it. The sidebar reads Events to Review → a source → a row's link opens the event, and back in the app the rows you'd selected are
still selected. Repeat the pin taps on the iPhone.`

## Not in this effort

- Interested for a listing outside every stay: an open question, not a change (2026-12-09).
- The share extension: it's in no TestFlight build yet. The plan PR that dispatches this effort fixes
  `testflight.conf`, and Jon's next build carries it.

## Done when

- A's UI test passes, and failed on `main` before the fix.
- B's tests pass, the build is green through `quiet-run`, and SwiftLint is clean.
- The PR carries the schema analysis for `listings.eventURL`.
