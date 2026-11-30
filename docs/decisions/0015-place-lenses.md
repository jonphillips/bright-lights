# ADR-0015: Place lenses — a saved query with shelves, beside the lists

*Status: proposed — 2026-11-30. Summary: A **lens** is a saved way of looking at our places, such as "Chinese
takeout" or "Funky shopping": a base query plus ordered **shelves**, each a second query within the base. Unlike a
list, a lens never pins a place. It's worked out again as places and their labels change. Lenses share the Lists
screen, its cards and its score, so "been to 8 of 23" works for a lens as it does for a list. The design is Yes
Chef's (ADR-0050 Amendments 1 and 2), over places.*

## Context

Jon asked on 2026-11-30 whether Yes Chef's lenses would suit New York places: "a lens of Chinese takeout or a lens
of funky shopping options, something more fun to browse, see where I've already been". He chose labels (ADR-0013)
and pictures (ADR-0012) first, then chat staging (ADR-0014), then lenses.

Yes Chef's lens, after two amendments:

- **A base query and ordered shelves,** each shelf intersected with the base, and an optional **Everything else**
  for what no shelf holds. A lens with no shelves is a saved browse.
- **Membership is never stored.** The query is re-evaluated, which is the point (ADR-0050 D1).
- **Empty isn't broken.** A shelf with nothing in it is normal, and a shelf whose label was deleted is broken and
  shows **Fix**.
- **Its own tab with a gallery of cards,** built on its own screen with a tray of suggested shelves from counts, and
  every change saved as it's made (Amendment 2).
- **Stored as two tables,** with each query a versioned JSON value whose decode fails loudly.

## Decision

1. **A lens is a base query and ordered shelves.** A **`PlaceQuery`** holds labels by facet, loose labels, kinds,
   meals, standings, lists, and text. Inside a facet it's OR, and across everything else AND (ADR-0013 D9). A shelf
   shows the places matching both the base and its own query. **Everything else** is optional.
2. **Nothing is pinned.** A lens re-evaluates as places, labels and standings change. Hand-picked membership is what
   lists are for (ADR-0011).
3. **Lenses live on the Lists screen.** Its gallery shows **Lists** first, then **Lenses**, as cards with a mosaic of
   pictures (ADR-0012) and a score. A lens's screen has its shelves, each a row of place cards with **See all**, and
   the same map mode and **Not yet** filter as a list. The score is ADR-0011 D4's projection over the lens's places.
4. **Building a lens follows Yes Chef's Amendment 2.**
   - **New lens** starts from one label or kind, with counts, and names the lens after it.
   - A **tray of suggested shelves** comes from label counts within the base: in "Chinese takeout", the
     Neighborhood labels.
   - Shelves are renamed in place, reordered by dragging, and removed by swiping.
   - Every change saves as it's made.
5. **Empty and broken are different.** A shelf with no places shows a count of 0 while editing and is hidden
   otherwise. A shelf whose label, facet or list no longer exists shows **Fix**, and so does the whole lens when its
   base breaks.
6. **Lenses are household data.** Wendy sees and edits them (ADR-0002), and lenses are shared like everything else.

## Considered and rejected

- **Pinned lenses.** That's a list of our own, which ADR-0007 rejected and ADR-0011 kept out.
- **A separate Lenses tab.** Lists and lenses are both ways of browsing places with a score, and one gallery holds
  both.
- **Model-made lenses.** Yes Chef rejected them (ADR-0050 Amendment 1), and the counts tray answers the same want.
- **Nested shelves.** One level, as in Yes Chef. A shelf that wants sub-shelves wants its own lens.

## Consequences

- **Two new synced tables, `placeLenses` and `placeLensShelves`,** pinned in the M8 plan.
- `PlaceQuery`'s evaluation also serves Places' filters and the chat's `find_places` (ADR-0014), so there's one
  meaning of "Cuisine: Sichuan" everywhere.
- **Lifting a lens engine into jon-platform** waits: Yes Chef's queries are over recipes and Bright Lights' over
  places, so the shared part is the shape. `SEAM-LEDGER.md` records it.
- M8 builds it, after M7.
