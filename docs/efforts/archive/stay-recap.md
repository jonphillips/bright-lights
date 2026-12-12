# Effort — A stay recap

**Status:** Ready · **Summary:** A first, simple recap of a stay: what we saw, where we ate, what was new (places,
neighborhoods, cuisines), progress on the lists we follow, and the places we keep going back to. It's at the top of
an ended stay's plan, and in one line on the stay's row. Every number is a query over what's already recorded: no
schema change and no model. A placeholder for the fuller Wrapped-style recaps in `open-questions.md`.

**Implements:** [ADR-0007](../../decisions/0007-places-and-the-check-sheet.md) (visits) and
[ADR-0008](../../decisions/0008-the-stay-plan.md) (the stay plan). Branch `effort/stay-recap`. Queued after M11.

## What Jon said (2026-12-11)

He asked for ideas for "elements of fun … à la Spotify Wrapped or Beli reports … for a stay … or a quarter worth
of stays … X new restaurants tried, some restaurant wrap up, new neighborhood unlocked, #concerts/shows". After
the architect's list: "maybe we introduce a simple recap as a placeholder and let's record the Beli thing as
something we want to do." The Beli idea is in `open-questions.md`.

## The work

**Decisions pinned:**

1. **`StayRecap`**, a pure value made by `StayRecap.make(stay:…)` in `BrightLightsPlaces` from the stay, the
   listings with their reactions, the place visits, places, labels, list entries, and every visit before the
   stay. The stay's days are its New York days, an open departure seven days, as elsewhere.
2. **What it holds**, each item left out when it's zero or empty:
   - **Shows:** listings marked went whose start falls in the stay, by start, with the count.
   - **Places:** distinct places with a visit in the stay, how many were **new** (no visit before the stay), and
     the meals among them.
   - **New neighborhoods:** Neighborhood labels of places visited in the stay that no earlier visit carried.
     Shown as "New neighborhood: Greenpoint".
   - **New cuisines:** the same, for the Cuisine facet.
   - **Lists:** for each list with a place visited in the stay, its tried count before and after: "NYT 100: 31 →
     34". A place counts as tried on a list as the list screen counts it.
   - **Regulars:** places whose visit in this stay is their third or later: "Lilia, 4th visit".
   - **Got away:** listings marked interested in the stay that weren't marked went.
3. **Where it shows:**
   - At the top of an **ended** stay's plan, a **Recap** section above Didn't get to: one headline line ("3 shows ·
     6 places, 4 new · 2 new neighborhoods") and then the items above as short rows. Tapping a place or listing
     opens it.
   - On the **Stays** list, an ended stay's row gains the headline line.
   - The current stay shows a **So far** version of the same section, from the days that have passed.
4. **Nothing to show**, a stay with no shows and no visits: the section is left out, not shown empty.
5. **Not now:** quarters and years, sharing as an image, pictures, and anything that ranks or compares Jon's and
   Wendy's opinions. Those wait for the fuller recap in `open-questions.md`.

## Tests

- `StayRecap.make` with fixtures (invented places and venues): a stay with shows and new and repeat places; a new
  neighborhood and one seen before; a list moving from 31 to 34; a fourth visit; an interested listing not went;
  an open departure; a stay with nothing; a current stay counting only past days.

## Done when

- Tests pass, the builds are green through `quiet-run`, and SwiftLint is clean.

## Device pass

On TestFlight on the iPad, open the last ended stay's plan: the recap's numbers match what you remember, and each
row opens what it names. Tell the architect what you'd want next from a recap.
