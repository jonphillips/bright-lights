# M8 — Lenses

*Architect, 2026-12-08. Arc: from browsing places only through a published list or the Places filters, to saved
ways of looking at our places, such as "Chinese takeout" or "Funky shopping". A lens is a base query and ordered
shelves. It sits beside the lists on the Lists screen with the same score ("been to 8 of 23"), and it's built on its
own screen from counts, never by a model. Decision: [ADR-0015](../../decisions/0015-place-lenses.md), after Yes Chef's
ADR-0050 Amendments 1 and 2. It follows M7, M9 and M10, all merged. The repo is public, so every fixture uses
invented places, labels and lists.*

## Slice ledger

- [x] **S1** — One place query
- [x] **S2** — Lenses on the Lists screen
- [x] **S3** — Any shelf, and Fix

Each slice is one dispatch, in this order.

**Merges.** S1 changes no schema, so the architect merges it on approve. S2 adds two synced tables to the
household's share tree, so the architect escalates it with its schema analysis, imports the fields to Development at
review, and Jon merges it and deploys them to Production. S3 changes no schema.

**Device passes.** S1 changes no behavior anyone can see, so it owes none: its tests prove the Places filters and
`find_places` answer as before. S2 and S3 each owe one. Neither of the later slices waits on an earlier pass.

**The chat helper.** S2's migration is one the installed helper doesn't know, so after S2 is on the mini, Jon runs
`install-mcp-helper` there, or every chat read fails with "newer than its chat helper".

**Nothing is lifted.** `SEAM-LEDGER.md`'s "A saved query with shelves over a library" row stays noticed. Its
trigger is code in common, not shape, and the S2 review records whether it found any.

## The query, pinned now

**`PlaceQuery`**, a value with six members, each a set. The value and its encoding live in `BrightLightsSchema`,
beside `PlaceDossier`, so the label and list operations can re-point it. Resolution, matching and counts live in
`BrightLightsPlaces`.

| Member | Holds | Within it | Matches a place when |
| --- | --- | --- | --- |
| `labelIDs` | label IDs, faceted or loose | a facet's labels OR; loose labels AND | per ADR-0013 D9, as `PlaceLabelFilter` does today |
| `kinds` | `PlaceKind` | OR | its kind is one of them |
| `meals` | `Meal` | OR | it serves one of them |
| `standings` | `toTry`, `tried`, `notForUs` | OR | its standing is one of them (`tried` is any verdict) |
| `listIDs` | list IDs | OR | it's a current entry (no `leftOn`) on one of them |
| `text` | a string, or nil | — | `PlaceLabel.normalized(name)` contains it, normalized |

Across members it's AND. An empty member constrains nothing, so the empty query matches every place, not-for-us
included, as a list's detail does.

- **Facets are read, not stored.** The query holds label IDs only. Which facet a label is in comes from the
  vocabulary when the query is evaluated, so a label moved between facets, or a facet renamed, needs no rewrite.
- **Resolution is separate from matching.** `PlaceQuery.resolve(in: PlaceQueryContext) -> PlaceQueryResolution`
  maps each label ID through `PlaceVocabulary.survivorIDs` and each list ID through `PlaceListSurvivors.survivorIDs`,
  so a duplicate that converged still means the same thing. It returns `.resolved(ResolvedPlaceQuery)`, or
  `.broken([PlaceQueryProblem])` naming each label or list that no longer exists. Matching only takes a resolved
  query. A broken query is never matched as if the missing part weren't there.
- **`PlaceQueryContext`** carries what matching needs and `PlaceFilter` already takes: the vocabulary, each place's
  label IDs, and each place's list memberships.
- **The encoding** is JSON with sorted keys and sorted arrays, so the same query always encodes to the same text:
  `{"v":1,"labels":[…],"kinds":[…],"meals":[…],"standings":[…],"lists":[…],"text":…}`, with empty members and a nil
  `text` left out. `PlaceQuery.decode(_:) throws -> PlaceQuery` is loud. Malformed JSON throws `.unreadable`. A `v`
  above 1, or a kind, meal or standing this build doesn't know, throws `.newer`. Neither ever decodes to the empty
  query, which would match everything and look like a working shelf. Decoding happens in the feature, never in a
  migration.

**`PlaceQueryCounts`**, pure, in `BrightLightsPlaces`: given a query, a set of places and the context, a count for
every value the query could hold (each kind, meal, standing, list, and each facet and loose label). **Counts within
an OR member exclude that member's own selections.** With `Cuisine: Chinese` and `Kind: Food` chosen, Thai's count
is the food places labeled Thai, not the places labeled both Chinese and Thai, which would be close to zero. A loose
label's count is the places matching the whole query that also carry it. The text applies to every count. This is
the first test written in S1.

## The schema, all of it, pinned now

**Migration "Add place lenses v18"** (v16 is M10's dossier, v17 is Device-pass round 3's `listings.eventURL`), two synced tables:

| `placeLenses` | Type | Notes |
| --- | --- | --- |
| `id` | TEXT PK | |
| `householdID` | TEXT, FK `households` ON DELETE CASCADE | its one foreign key |
| `name` | TEXT NOT NULL | |
| `baseQuery` | TEXT NOT NULL | `PlaceQuery`'s encoding |
| `showsRemainder` | INTEGER NOT NULL | Everything else; 1 when created |
| `position` | INTEGER NOT NULL | the gallery's order |
| `createdAt`, `updatedAt` | TEXT NOT NULL | |

| `placeLensShelves` | Type | Notes |
| --- | --- | --- |
| `id` | TEXT PK | |
| `lensID` | TEXT, FK `placeLenses` ON DELETE CASCADE | its one foreign key |
| `title` | TEXT | nil means the title is derived from the query, so it follows a label's rename |
| `query` | TEXT NOT NULL | `PlaceQuery`'s encoding |
| `position` | INTEGER NOT NULL | |
| `createdAt`, `updatedAt` | TEXT NOT NULL | |

Indexes on `placeLenses.householdID` and `placeLensShelves.lensID`. No unique index (CloudKit law 3), and no
convergence: two lenses with the same name are two lenses. **Order** is `position`, then `createdAt`, then
`id.uuidString`, so two devices that reorder offline land on the same order. Both tables join `SyncEngine`'s list
after `PlaceLabelAssignment`, and every column goes in `cloudkit-expected-fields.txt`. `title` is nullable, so a
build alone won't create its field: the architect imports both record types with `cktool` at S2's review
(jon-platform `persistence-and-sync.md`, "Adding a synced table or column").

**Sharing.** Both tables descend from `households` through one foreign key each, so a lens and its shelves ride the
household's share to Wendy, as labels do (ADR-0015 D6). Nothing in them names a person.

## S1 — One place query

### Goal

The query above, its encoding, resolution and counts, and the Places filters and `find_places` re-pointed onto it.
No schema and no new screen: when S1 is done, "Cuisine: Sichuan" has one meaning in the code.

### The work

1. **`PlaceQuery`, `PlaceQueryContext`, `PlaceQueryResolution` and `PlaceQueryCounts`**, as pinned above: the value
   and its encoding in `BrightLightsSchema`, the rest in `BrightLightsPlaces`. `PlaceLabelFilter`'s logic moves into the label member's matching, and
   `PlaceLabelFilter` goes.
2. **`PlaceFilter` holds a `PlaceQuery`.** Its kind, meal, standing, list and label choices build the query, and
   `includes(_:)` resolves and matches it. What only a screen has stays on `PlaceFilter`: the open day, the season,
   Not for us, and today. Where the Places screen ignores a choice today (a meal with a kind other than Food), the
   filter builds the query without it. A label or list that no longer exists reads as unselected, as it does
   today: `PlaceFilter` drops the problems a resolution reports, because a device-local filter has nothing to fix.
   **`PlaceFilterTests` pass unchanged**, apart from the type names `PlaceLabelFilter`'s removal changes.
3. **`find_places` builds a `PlaceQuery`.** `name` becomes `text`, and `standing` becomes `standings`
   (`not_for_us` is `[.notForUs]`, replacing its post-filter). `not_yet` and `facet` stay as they are, as filters
   after the query. The tool's schema, descriptions and answers don't change, and its existing tests pass.

### Tests

- **Counts first**: the Chinese-and-Thai case above; a kind's count with another kind chosen; a loose label's count
  with another loose label chosen (AND); the text narrowing every count; counts over a subset of places.
- Matching: each member alone; two members together (AND); two labels in one facet (OR); two loose labels (AND);
  the empty query matches everything, not-for-us included; a list entry with `leftOn` doesn't count.
- Resolution: a label merged into its survivor resolves to it; a deleted label and a deleted list are each reported
  by name; a list that converged into the oldest resolves to it.
- The encoding: a round trip of a query with every member; the same query in two orders encodes to the same text;
  malformed JSON is `.unreadable`; `"v":2` and an unknown kind are `.newer`; neither is the empty query.
- `find_places`: one test each for `name` and `standing: not_for_us` through the query, giving the same places as
  before.

### Done when

- Tests pass, the build is green through `quiet-run`, and SwiftLint is clean.
- No call site constructs `PlaceLabelFilter`, and no code outside `PlaceQuery` matches labels for a filter.
- Closeout (ADR-0005 D16). No device gate.

## S2 — Lenses on the Lists screen

### Goal

ADR-0015 D1 to D6, apart from the query sheet and Fix: the tables, a lens evaluated into shelves, the Lists screen
as a gallery of list and lens cards, a lens's screen, and building one from a label or kind with the suggested
shelves.

### The work

**A — The core**

1. The migration, the two `@Table` types (`PlaceLens`, `PlaceLensShelf`) in `BrightLightsSchema`, the sync engine's
   table list, and `cloudkit-expected-fields.txt`. The query columns are `String` in the schema module. They're
   decoded in `BrightLightsPlaces`.
2. **`PlaceLensEvaluation`**, pure, in `BrightLightsPlaces`: given a lens, its shelves in order, the places and the
   context:
   - the **base**: `.resolved(places)`, or `.broken(problems)` when its query is broken or won't decode. A broken
     base leaves every shelf unevaluated;
   - each **shelf**: `matches(base) ∩ matches(shelf)`, as two evaluations, never one merged query (Yes Chef A1-D2),
     so base `Cuisine: Chinese` and shelf `Cuisine: Sichuan` give the Sichuan places among the Chinese ones. Its
     state is `.places([Place])`, `.empty`, or `.broken(problems)`, where an `.unreadable` or `.newer` decode is a
     problem too;
   - **Everything else**: the base's places on no shelf that isn't broken;
   - **the score**: `PlaceListScore(places:)` over the base's places;
   - a shelf's places in name order (`localizedStandardCompare`), and a shelf's **title**: its `title`, or else
     derived from its query: the label names joined with " · " ("Sichuan · Noodles"), then kinds, meals, standings
     and list short names, then the text in quotes.
   Shelves may overlap: a place can sit on two shelves.
3. **Suggested shelves**, pure: `PlaceQueryCounts` over the base's places with the empty query, as offers grouped
   by facet in position order, then loose labels, then lists, then kinds and meals. Within a group, count
   descending, then name. A value is left out when its count is 0, when every base place carries it (it divides
   nothing), or when a shelf already holds exactly that one value.
4. **`PlaceLensOperations`** in `BrightLightsSchema`, each one write that sets `updatedAt`: create a lens (a name, a
   base query, `showsRemainder` on, at the end of the gallery); rename; delete (its shelves go by cascade); set
   `showsRemainder`; add a shelf at the end; rename a shelf (an empty name clears `title`); remove a shelf; and
   move a shelf, rewriting `position` on that lens's shelves without changing any row's `id`. No delete and
   reinsert, ever.
5. **Merges re-point.** `PlaceLabelOperations.merge` (which label convergence also calls) and
   `PlaceListOperations.converge` delete the losing row, so in the same write they rewrite every lens base and shelf
   query in the household holding the loser's ID to hold the survivor's, through one `PlaceLensOperations.repoint`.
   A query that won't decode is left as it is. Deleting a label or a list rewrites nothing: the lens reports it
   broken, and S3's Fix repairs it (ADR-0015 D5).
6. **`PlaceMosaic`**, pure: up to four distinct cover image IDs from an ordered list of places, skipping places
   with no cover. A list's order is by rank, and a lens's is its shelves in order, then Everything else.

**B — The app**

7. **The Lists screen is a gallery**, as ADR-0015 D3 says. **Lists** first, then **Lenses**, each a section of
   cards in an adaptive grid (one column on compact width). A card has the mosaic (a 2×2 grid, one picture when
   there's one, or the kind's symbol when there are none), the title, a subtitle (a list's publisher; a lens's base
   in words, "Cuisine: Chinese"), and the score ring and "8 of 23" that the list rows have today. A list card keeps
   today's context menu. A lens card's menu has Rename and Delete, with a confirmation for Delete. The Lenses
   section, when empty, is one row: "Make a lens: a saved way of browsing, like Chinese takeout", with the New lens
   action.
8. **Navigation.** `AppRouter.listsPath` becomes `[ListsRoute]`, an enum with a list, a lens, and a lens's shelf
   (a shelf ID or Everything else). `router.capture`'s existing jump to a list keeps working.
9. **New lens** (a + in the toolbar) opens a sheet of the values a base can start from, each with its count over
   every place: the kinds, then each facet's labels, then the loose labels, with a search field. Choosing one
   creates the lens, named after the value ("Chinese", "Food"), and opens it in edit mode.
10. **A lens's screen** has, at the top, the base in words, the score line a list has ("8 of 23 · 3 our places · 1
   not for us"), and the same All / Not yet picker and Open menu, sharing the Open menu's stored day with lists.
   Below that, a Shelves / Map picker, on every width:
   - **Shelves, regular width:** each shelf is a row with its title, its count and **See all**, then a horizontal
     scroll of place tiles: the cover (or the kind's symbol), the name, and the standing's tint, as the list's pins
     use it. Then **Everything else**, when it's on and not empty. A tile's tap opens the place card, as a list
     row's does.
   - **Shelves, compact width:** each shelf is a section with its first five places as the list's rows, then See
     all.
   - **Map:** every place in the base, pinned as a list's pins are, with the card on a tap.
   - Not yet and Open narrow the places on every shelf, and a shelf they empty is hidden. With no shelves, the
     screen shows the base's places as the list's rows.
   - **See all** pushes the shelf (or Everything else) in the list detail's layout: list and map side by side on
     regular width, the picker on compact, with Been on a swipe. Generalize `PlaceListDetailView`'s panes over a set
     of places with an optional rank, rather than copying them.
   - A **broken base** replaces the shelves with "This lens's base names a label or list that's gone" and each
     problem as `PlaceLensEvaluation.problemTitle` words it: "Missing label" or "Missing list". The query holds IDs
     only, so a deleted label's name is gone with it, and a derived title says "Missing label" in its place
     (architect, #135). A **broken shelf** shows its title, "Its label is gone" ("Its list is gone", "This shelf
     couldn't be read", or "This shelf was made by a newer Bright Lights"), and Remove. S3 adds Fix to both.
11. **Edit mode** (Edit in the toolbar; Done leaves it; every change saves as it's made):
    - the name is a text field at the top, saved on submit;
    - **Suggested shelves** is a tray above the shelves, grouped as item 3 orders them, each offer a chip with its
      count ("Williamsburg 6"). A tap adds the shelf at the end, and its places show at once;
    - the shelves become a `List` of rows, each with its title as a text field, its count and a strip of its first
      few covers, reordered by dragging and removed by a swipe. An empty shelf shows with a count of 0, and a
      broken one with its problem;
    - **Everything else** shows with its count whether or not it's on, with its on/off toggle beside it. As shelves
      are added it shrinks, and what's left is the places the shelves don't cover yet;
    - **Delete lens** is in the toolbar's menu, with a confirmation.
12. **`LensModel`** in `BrightLightsPlaces` drives the screen, with one `Destination` enum for its sheets, alerts and
    the card (jon-platform `swift-style.md`), as `ListsModel` does.

### Tests

- Evaluation: a shelf with the same facet as the base (the Chinese and Sichuan case); a place on two shelves is on
  both and not in Everything else; Everything else with no shelves is the whole base; an empty shelf is `.empty`
  and not broken; a shelf whose label was deleted is broken and its places count toward Everything else; a shelf
  stored as malformed JSON is broken, not empty; a broken base leaves no shelf evaluated; the score; a derived
  title, and a renamed label changing it.
- Suggestions: the order; a value on every base place left out; a value already a shelf left out; zero counts left
  out.
- Operations: create, rename, delete with cascade, add, rename with an empty name clearing `title`, remove, and
  move keeping every `id`, against an in-memory database.
- Order: two shelves with the same `position` sort by `createdAt`, then `id`.
- Re-pointing: merging a label rewrites a base and a shelf that hold it, and leaves a lens that doesn't untouched;
  converging two lists rewrites a shelf that holds the loser; deleting a label rewrites nothing.
- The mosaic: fewer than four covers; a place with no cover skipped; a duplicate skipped.
- `LensModel`: New lens from a label creates and opens it in edit mode; adding a suggestion; Done.

### Done when

- Tests pass, the build is green through `quiet-run`, SwiftLint is clean, and both tables' fields are in
  `cloudkit-expected-fields.txt`.
- Closeout (ADR-0005 D16), with the device gate below.

### S2 device pass

Before it: Jon deploys `placeLenses` and `placeLensShelves` to Production, then runs `install-mcp-helper` on the
mini. TestFlight, iPad then iPhone; Wendy's phone for the last step.
1. Lists → + → Cuisine: Chinese (or any label with a few places) → the lens opens in edit mode with suggested
   shelves.
2. Tap two Neighborhood suggestions → each shelf appears with its places, and Everything else shrinks.
3. Rename one shelf, drag it first, swipe the other away, then Done → the shelves read as left.
4. Lists → the lens's card shows pictures and "n of m"; open it → shelves scroll sideways; See all → list and map.
5. Not yet → the tried places leave every shelf.
6. On the iPhone, within a minute or two → the same lens, as sections.
7. On Wendy's phone → the lens is there and opens.

## S3 — Any shelf, and Fix

### Goal

ADR-0015 D4's shelves and bases that aren't one suggested value, built in a sheet whose counts are the lens's own,
and D5's **Fix** for a broken base or shelf.

### The work

1. **The query sheet**, `PlaceQuerySheet` on a `PlaceQuerySheetModel`: a text field for a name match, then Kind,
   Meal (shown when Food is chosen, or nothing is), Standing, Lists, each facet's labels, and the loose labels, as
   chips that toggle. Each chip shows `PlaceQueryCounts` over the sheet's **scope**, and a chip with 0 that isn't
   chosen is dimmed. The scope is the base's places for a shelf (Yes Chef A2-D3: the numbers seen are the numbers
   the shelf will show) and every place for a base. A header reads "12 places" for the query as it stands. There's
   a title field for a shelf, empty meaning derived, and Cancel and Save.
2. **Where it opens:**
   - Edit mode's tray ends with **Custom shelf…**, which opens it empty;
   - a shelf row's context menu, in edit mode, has **Edit shelf…**, which opens it on that shelf;
   - the lens's toolbar menu has **Edit base…**, which opens it on the base;
   - New lens's sheet ends with **Custom…**, which opens it over every place, and Save creates the lens named after
     the query's derived title, open in edit mode.
   Saving writes one row: `PlaceLensOperations` gains set base query and set shelf query.
3. **Fix.** A broken shelf, in the lens or in edit mode, shows **Fix**, and a broken base shows it on its banner.
   Fix opens the sheet on that query with each missing label or list as a red chip, "Missing label" or "Missing list", that a tap
   removes. Save is enabled once no missing chip is left. A query that couldn't be read (`.unreadable`) opens the
   sheet empty, with the note "This shelf couldn't be read. Choose its places again." A `.newer` query shows no Fix:
   "Made by a newer Bright Lights. Update to edit it."

### Tests

- The sheet model: counts for a shelf are over the base's places, and for a base over every place; toggling a chip
  updates the header's count; Save writes one row and Cancel writes none.
- Fix: opening on a query with a deleted label shows it as missing; Save is disabled until it's removed; Save
  writes the query without it, and the shelf then evaluates; an `.unreadable` shelf opens empty; `.newer` offers no
  Fix.
- Custom lens: Save creates the lens with that base and the derived name.

### Done when

- Tests pass, the build is green through `quiet-run`, and SwiftLint is clean.
- Closeout (ADR-0005 D16), with the device gate below.

### S3 device pass

TestFlight, iPad.
1. Open a lens → Edit → Custom shelf… → the counts are within the lens (a Cuisine chip's count is no larger than the
   lens) → choose Lunch and a list → Save → the shelf shows those places.
2. Edit base… → add a second label in the same facet → the lens widens and its score changes.
3. Settings → Labels → delete a label one shelf uses → back in the lens, the shelf shows Fix → Fix → the missing chip
   → remove it, choose another label, Save → the shelf works again.
