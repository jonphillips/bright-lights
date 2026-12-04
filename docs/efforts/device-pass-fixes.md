# Effort — Device-pass fixes

**Status:** Ready · **Summary:** Fixes for what the first round of device passes turned up. On the iPad, Add place
can't be reached from a tapped Apple Maps place, because Apple's detail popover is modal and dismissing it clears
the place the button would add. The toolbar's Add place also fails while that popover is up. The eight-night check
report (2026-11-27 to 2026-12-04) shows Gotham Comedy Club still cut off at the token limit, three sites refusing robots.txt with HTTP 429, and six sources that come back empty. This effort makes the map's Add place
a non-modal action on one `PlaceDestination`, gets Gotham's listings (an adapter if the page has structured data,
otherwise a split model call), and settles each refusing or empty source as fixed or manual. No schema change.

**Implements:** M4 S3's pinned map behavior ([M4](../milestones/archive/M4-places.md) § S3, Galavant ADR-0044),
jon-platform's one-`Destination`-per-feature rule, and [ADR-0004](../decisions/0004-one-extraction-engine.md)
(adapters first, the model last). Branch `effort/device-pass-fixes`.

## Part A — Add place from the map

### Why

M4 S3 pinned it: tapping an Apple Maps point of interest shows Apple's detail "with an **Add place** action beside
it". On the iPad today:

- Tapping a place sets `selectedMapItem`. That shows Apple's detail through `.mapItemDetailPopover(item:)` and the
  Add place bar above the map (`PlacesView.mapPane`).
- A popover is modal on the iPad: everything behind it is dimmed, which is why the button looks grayed out. The
  first tap outside only dismisses it. Dismissing writes nil through the same binding, so the bar disappears and
  `addSelectedMapItem` never runs. As built, the button can never be pressed. The iPhone's
  `.mapItemDetailSheet(item:)` has the same coupling.
- Tapping the toolbar's **⋯ → Add place** while the popover is up sets `showingSearch`. The sheet can't present
  over a popover that's still showing, so nothing happens. `PlacesView` holds four independent presentation states
  (`destination`, `showingSearch`, `showingLabelFilter`, `selectedMapItem`), and they collide.

Starting from Add place with nothing else showing works, and stays as is.

### Decisions pinned in this plan

- **One destination.** `PlaceDestination` gains `.search`, `.labelFilter` and `.mapItem(MKMapItem)`, and
  `showingSearch`, `showingLabelFilter` and `selectedMapItem` go. Setting a destination replaces whatever's
  presented, so the toolbar's Add place always opens search.
- **Apple's detail stays, and Add place is one tap from it on both sizes.** Pick whichever of these works on
  device:
  1. Apple's in-map selection accessory (`.mapFeatureSelectionAccessory(.callout)` on regular width, `.sheet` with
     a detent that leaves the bar uncovered on compact). The map feature stays selected while it shows, and the bar
     reads **Add <name>**.
  2. Our own popover or sheet holding Apple's detail with an **Add place** button in it.

  Whichever you choose, dismissing Apple's detail never swallows the add. On the iPad, one tap on Add place while
  the detail shows adds the place and opens its detail. Write the choice and the reason in the PR.
- **A place already saved** (its `mapItemIdentifier` matches) shows **Open place** instead of Add place, and opens
  that place. `PlaceOperations.add` already returns the existing place, so this is only the label.

### The work

1. Fold the three presentation states into `PlaceDestination` and route every presenter through it.
2. Rework the map's point-of-interest path as pinned, for regular and compact widths.
3. Make the bar's title depend on whether the map item is already saved.

### Tests

- A unit test over whatever logic is pulled out of the view (for example, the bar's title for a new place and for a
  saved one) using invented places.
- Drive it in an iPad simulator with the `device-interaction` skill: tap a point of interest, then tap Add place,
  and check the new place's detail opens. Then, with the detail showing, choose ⋯ → Add place, and check search
  opens. The PR includes those two screenshots.

## Part B — Sources from the check report

### Why

`scripts/check-report --days 8` (2026-11-27 to 2026-12-04, 29 sources) shows:

| Source(s) | What the report shows |
| --- | --- |
| Gotham Comedy Club | Empty and dropping: latest 0 against an earlier median of 36, "Model output hit the token limit". The 16,000-token cap from Source health isn't enough. |
| The Bell House, Brooklyn Paramount, Irving Plaza | "robots.txt returned HTTP 429" on both weekly checks, and failing now. |
| Baby's All Right, Forest Hills Stadium | Empty: "Model extraction returned no usable listings." |
| Playwrights Horizons | Empty: "Dropped 5 model listings with invalid dates or times." The page lists theater runs, not single showtimes. |
| Time Out New York, Vulture, The New Yorker Goings On | Empty. These are editorial sources. The New Yorker is registered as `rss_ical` with a web page as its `listing_url`. |

The 401 "invalid x-api-key" failures were a key problem on the Mac around 2026-12-02. They have already cleared,
and nothing in this effort deals with them.

### Decisions pinned in this plan

- **Fetch each page once, by hand,** from the checking Mac, at most one request per site per run of this effort,
  following robots.txt. Write each finding in the PR as a short table: source, what the page holds, and the
  resolution.
- **Gotham: an adapter if the page has structured data.** If the page embeds JSON-LD `Event`s or a JSON event array,
  read it with an adapter (or the existing JSON-LD route), as ADR-0004 prefers. If it has neither, **split the model
  call**:
  - Cut the cleaned page text into parts small enough that each reply fits under the cap. Cut at a boundary between
    listings, not in the middle of one.
  - Extract each part, and merge the results with duplicates removed by identity.
  - A part whose reply is still cut off keeps Source health's warning and marks the check incomplete.

  This lifts Source health's "splitting large pages" exclusion, for every model source.
- **A robots.txt 429 gets one retry, then the source goes manual.** The check treats a robots.txt 429 as it does
  today: a failure, with no retry in the same night. If the one manual fetch above still gets 429 from the checking
  Mac, the source becomes `manual` with a weekly cadence, as UCB did. Nothing works around a site that refuses.
- **Every empty source ends up fixed or manual.** A fix is a corrected `listing_url`, a feed (The New Yorker's RSS,
  if one exists), or an adapter. A source whose listings can't be read reliably becomes manual.
  - **Playwrights Horizons:** if it lists runs ("Through Jan 12"), it goes manual. Supporting runs is a product
    question (`open-questions.md`), not this effort's.
  - **The editorial three:** they stay automated only if the fetch shows dated listings the model can read.
- **Registry 1.5**, in both copies, byte-identical, with `as_of` set to the day you change it.

### The work

1. The Gotham fix, as pinned.
2. The registry 1.5 changes for every source in the table.
3. Add an `open-questions.md` entry for theater runs if Playwrights goes manual.

### Tests

Package tests with invented venues and titles (the repo is public):

- **For an adapter:** listings from a small invented page, and none from a page without the data.
- **For splitting:** an invented page too long for one reply is split at listing boundaries. Results from two
  parts that share a listing merge to one. A part cut off at the token limit marks the check incomplete.
- Seeding from the 1.5 registry gives each changed source its new mode, URL or adapter.

## Not in this effort

- Theater runs as a content type.
- Getting past any bot challenge or rate limit.
- The old `13fed41` copy of the app that checked sources on 2026-11-30. Jon will find and remove it.

## Done when

`scripts/check-drift.sh` passes, including the registry check, and CI is green. The PR has the two Part A screenshots
and the Part B findings table. Then closeout (ADR-0005 D16), appending the device gate below and removing the
**source-health** line from `device-passes.md`, because this gate replaces it.

**Merges:** no schema, sync or sharing change. The architect merges on approve.

## Device gate (Jon)

Install TestFlight on the iPad and iPhone. On the iPad, tap an Apple Maps restaurant: Add place sits beside Apple's
detail, and one tap adds it and opens the new place. Tap the same restaurant again: the button says Open place. With
Apple's detail showing, choose ⋯ → Add place: search opens. Repeat the tap-and-add on the iPhone's Map. On the
checking Mac, install the build with `scripts/install-bright-lights` and let one night run. Then run
`scripts/check-report --days 1`, and after a week `--days 8`, and ask the architect how the checks are doing.
Gotham, Union Hall and The Greene Space should show listings. No source should show a robots.txt 429. Empty should
list none of the sources this effort fixed, and UCB should be gone.
