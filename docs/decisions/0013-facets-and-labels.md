# ADR-0013: Facets and labels — facets are rows, a label belongs to one or to none, and the model only suggests

*Status: proposed — 2026-11-30. Summary: Places get **labels**. A label either belongs to a **facet**, such as
Neighborhood or Cuisine ("Cuisine: Sichuan"), or is **loose** ("takeout", "funky", "date night"). Facets are rows
of their own from the start, which is where Yes Chef ended up after its first design. Neighborhood and Cuisine are
seeded, and Jon and Wendy can add more. Suggestions come from Apple Maps, from a list's details line, and from the
model, always matched against the labels already in use, and a tap accepts them. Kind and meals stay as they are.*

*Amended 2026-12-04 (Amendment 1, below) while planning M6 S4: Neighborhood suggestions come from NYC's own
neighborhood map, bundled in the app, not from Apple Maps.*

*Amended 2026-12-06 (Amendment 2, below): a list's import, and a list already imported, can label all its places
at once, with Neighborhoods from the map and any labels Jon chooses for the whole list.*

## Context

Jon asked on 2026-11-30 for "a mix of facets and freeform", as in Yes Chef: facets such as neighborhood and cuisine,
"something else I don't know right now", and free-form labels. He wants lenses over places, such as Chinese takeout
or funky shopping (ADR-0015), and chats that stage places with labels "that match what's already in our world"
(ADR-0014).

What Bright Lights has: a place's **kind** (eight fixed values) and **meals** (a set of four), both columns that the
map's filters use (ADR-0007 D4, D5). Nothing else describes a place, except its note.

What Yes Chef learned:

- **ADR-0049 D1** first made the parent of a label its dimension ("Cuisine" is the parent of "Mexican"), with
  parentless labels as loose tags. **Amendment 2** reversed that: a parentless row was "six things at once" (a
  dimension, an unfiled value, a harvested keyword, a loose label, a grouping), and adding "Taco > Birria" quietly
  promoted Taco to a dimension. A facet became its own row, and a label carries an optional facet.
- **The model proposes and a tap writes** (ADR-0049 D2). A wrong suggestion costs one tap. **Vocabulary drift**,
  the model inventing "quick" when "Weeknight" exists, poisons every browse, so proposals are anchored to the
  existing labels.
- **The publisher's own labels are free data** (ADR-0049 D6). For places, that's a list's details line.
- **ADR-0050 D2** filters with OR inside a facet and AND across facets and loose labels.

## Decision

1. **Facets are rows.** A facet has a name and an order, and is household data that Wendy edits too (ADR-0002). A
   **label** has a name and either one facet or none. One with no facet is **loose**. A label can't belong to two
   facets, and a facet can't be put on a place, only its labels can.
2. **Neighborhood and Cuisine are seeded** in every household, with IDs derived from the household so that two
   devices seeding offline make one row. Others are added as rows: Vibe, Price, whatever comes up. A seeded facet
   can be renamed but not deleted.
3. **A place has any number of labels.** One label per facet is a convention of the editor, not a rule of the
   schema: Neighborhood's picker chooses one, and Cuisine's allows several ("Pakistani, Indian").
4. **Kind and meals don't change.** They're fixed columns that the map's chips and meal filter depend on. Labels sit
   beside them and never replace them.
5. **Suggestions, never automatic writes.** A place's detail shows suggested labels as chips, and a tap accepts one.
   **Accept all** takes every suggestion for a place. Sources, in order:
   - **Neighborhood from Apple Maps,** when the place's address data names one. *(Amendment 1: from NYC's
     neighborhood map instead.)* It's matched to an existing
     Neighborhood label, or offered as a new one.
   - **The list's own words.** An entry's details line ("Pakistani, Indian · $ · Queens") is split and matched
     against Cuisine and Neighborhood labels. This reads the list's words without copying them into the place, so
     ADR-0011 D9 holds.
   - **The model.** Given the place's name, kind, website summary, list blurbs and notes, plus the **vocabulary**
     (D8), it returns labels. It must use an existing label when one fits, and mark anything else as new.
6. **A new label takes an extra tap.** A suggestion that matches an existing label (ignoring case, accents and
   punctuation) shows as that label. One that doesn't shows as **New: Szechuan**, with any close existing label
   beside it ("Sichuan?"). Accepting a new label creates it. That's the guard against drift.
7. **Managing the vocabulary** is in Settings → Labels: rename, merge two labels (the places of one move to the
   other), move a loose label into a facet or out of one, delete (it leaves its places), and add or reorder facets.
   Moving "Taco" into a facet is an edit, never something that happens by accident.
8. **One vocabulary, read by everything.** A single Core function returns the facets, their labels and the loose
   labels, each with how many places carry it. The in-app suggester and the chat tools (ADR-0014) use the same
   function, so a chat sees exactly the labels the app does.
9. **Filtering.** Places' filters gain facets and labels: OR inside a facet, AND across facets and loose labels, as
   in Yes Chef ADR-0050 D2. Lenses (ADR-0015) use the same rules.

## Considered and rejected

- **The parent as the dimension.** Yes Chef built it and reversed it (Context).
- **A fixed cuisine list in code, like `PlaceKind`.** "Something else I don't know right now" rules out a closed
  set, and a cuisine list long enough for New York would be mostly unused.
- **Folding kind and meals into labels.** They'd lose their fixed values, and the map's filters and the stay plan's
  meal logic are built on them.
- **Writing model suggestions directly, even confident ones.** Drift is invisible until browsing breaks. The tap
  is cheap.
- **Labels for each person.** The standing is shared, and so is the vocabulary.

## Consequences

- **Three new synced tables:** `placeFacets`, `placeLabels` and `placeLabelAssignments`. The M6 plan pins them.
- **Lenses become possible** (ADR-0015), and so does a chat that labels what it stages (ADR-0014).
- **Coverage is the real work,** as Yes Chef found (ADR-0050 D6). M6 includes a pass that suggests labels for the
  places that already exist, so the first lenses aren't empty.

## Amendment 1 — Neighborhood from NYC's map (2026-12-04)

**Why.** MapKit's current address API (`MKAddressRepresentations`, iOS 26) names a city and its borough ("Brooklyn"),
not a neighborhood. Only the old placemark's sub-locality did, and `MKMapItem.placemark` is deprecated since iOS 26.

**Decision (Jon, 2026-12-04).** The Neighborhood suggestion comes from NYC's **2020 Neighborhood Tabulation Areas**,
the Department of City Planning's public map on NYC Open Data, bundled in the app as simplified boundaries. A place's
pin is looked up in it on the device: offline, free, and the same answer every time. Parks, cemeteries and airports
give no suggestion. Outside NYC the map has nothing, and the model may propose a Neighborhood as it does other labels.
The rest of D5 and D6 holds: the name is matched against the Neighborhood labels in use, or offered as **New**.

**Rejected:** the deprecated placemark (it warns now and may go), and the model alone (it guesses at the edges of
neighborhoods, where a lens most needs it to be right).

## Amendment 2 — Labels for a whole list (2026-12-06)

**Why.** Jon imported The Infatuation's Greenpoint guide and none of its places got a Neighborhood. Each place
showed a "Greenpoint" chip from the map, but D5 needs a tap per place, so a list of thirty places stays unlabeled
unless someone goes through them one at a time. He asked for a way to say "everything on this list should have
these labels" when capturing it.

**Decision (Jon, 2026-12-06).**

1. **Neighborhoods come from the map in bulk, not from the list's title.** Importing a list shows each row's
   Neighborhood from NYC's map (Amendment 1), and one switch, **Add neighborhoods**, on by default, accepts them all
   when Jon imports. A "Greenpoint" guide will include a few places across the line in Williamsburg or Long Island
   City, and the map gets them right where the title wouldn't. A map name with no label yet is created on import:
   D6's extra tap guards against names a model invents, and the map's names come from a fixed public set.
2. **A list-wide label is Jon's choice, not a suggestion.** The review has a **Labels for every place** row, using
   the same picker, and the labels chosen there are written to every place being imported. This is for lists
   about something other than place ("cheap eats", "date night"). Choosing labels for the list is one explicit
   action for all its places, so D5 still holds: nothing is written that Jon didn't pick or see.
3. **The list doesn't remember its labels.** Nothing is stored on the list. **Update list** shows both controls
   again, and they apply only to the entries new in that update. A later import never labels anything on its own.
4. **The same two controls work on a list that's already imported.** **Label places…** on a list applies them to
   every place currently on the list.
5. **A bulk write never replaces a Neighborhood.** Neighborhood holds one label per place (D3), so the bulk paths
   skip any place that already has one. Other labels are added alongside the ones a place already has.

**Rejected:** a list that carries labels and applies them on every update (the list-magic Jon ruled out);
multi-select on Places with **Add label** (the list is already the group, and nothing else needs multi-select yet);
taking the Neighborhood from the list's title (the edge problem Amendment 1 rejected the model for).
