# M9 — Opening hours

*Architect, 2026-12-06. Arc: from places with no hours, to places whose days and times are read from their own
websites by the Mac at night, shown on every card, corrected by hand when wrong, and filtered to what's open on a
day. Decision: [ADR-0017](../../decisions/0017-opening-hours.md). It runs next, ahead of M7 S3 and M8 (Jon,
2026-12-06), after the [list-ratings](../../efforts/archive/original-list-ratings.md) effort. Booking windows and menu and booking links
are now part of M10, chat refresh and booking (ADR-0018). The repo is public, so every fixture uses invented places and pages.*

## Slice ledger

- [x] **S1** — Hours on a place
- [x] **S2** — The Mac reads hours
- [x] **S3** — What's open

Each slice is one dispatch, in this order. All three are expanded below.

**Merges:** S1 adds synced schema, so Jon merges it and deploys the columns to Production. The architect merges S2
and S3, and S1's jon-platform PR, on approve.

**The chat helper.** S1's migration is one the installed helper doesn't know, so after S1 is on the mini, Jon runs
`install-mcp-helper` there (M7's "A helper older than the app fails loudly"). Each slice's gate says so where it
applies.

## The schema, all of it, pinned now

**Migration "Add place hours v15"** (v14 is list-ratings' `ratingAsListed`). Six nullable columns on `places`:

| Column | Type | Notes |
| --- | --- | --- |
| `hours` | TEXT | `WeeklyHours.encoded()`, nil when nothing is asserted |
| `hoursSource` | TEXT | `website` or `hand`; nil with no hours |
| `hoursSourceURL` | TEXT | the page a website reading came from |
| `hoursAsPrinted` | TEXT | the hours as the page states them, at most 500 characters |
| `hoursReadAt` | TEXT | when the hours were read or edited |
| `hoursCheckedAt` | TEXT | when the Mac last tried, found or not |

`Place` reads them through one value, `PlaceHours?` (`hours`, `source`, `sourceURL`, `asPrinted`, `readAt`), so a
`hand` source with a URL can't be built. `hoursCheckedAt` stays a separate property. Add all six to
`cloudkit-expected-fields.txt`.

## S1 — Hours on a place

### Goal

The column, the lifted value type, the display, and the hand editor. Nothing fills hours automatically yet.

### The work

**A — `OpeningHoursKit` (jon-platform PR first)**

1. A new package, `packages/OpeningHoursKit`, holding Galavant's `Weekday`, `OpenInterval`, `ServicePeriod`,
   `DayHours`, `WeeklyHours` and `WeeklyHoursParser`, with their tests, and the package's own `Meal` (the same four
   raw values). It has no dependencies.
2. **The model rung's text half**, from Galavant's `HoursExtractor`: the structured instructions, a function from
   page text to a `ModelRequest`, and the reply parser to `WeeklyHours?`. It takes a `String`, not `ParsedPage`. This
   part depends on `LLMClientKit`, so it's a second library product, `OpeningHoursModel`, so the value types stay
   dependency-free.
3. A `SEAM-LEDGER.md` row, "Weekly opening hours", marked lifted, naming both apps. Galavant's move onto the package
   is queued in Galavant's `NEXT_UP` or backlog, not done here.
4. **Check MapKit.** Note in the PR whether `MKMapItem` exposes opening hours in the current SDK. If it does, the
   architect revisits ADR-0017 before S2.

**B — The app**

5. The migration and `PlaceHours` (pinned above). `PlaceOperations` gains `setHours(_:for:now:)` (a hand edit: source
   `hand`, URL and words cleared, `hoursReadAt` now) and `clearHandHours(for:)` (source nil, `hoursCheckedAt` nil, so
   S2 picks it up first). `Meal` maps to and from `OpeningHoursKit.Meal` by raw value.
6. **The detail's Hours section,** after Place: seven rows, Monday first, each with the day's display ("Closed",
   "—", "Open", "Dinner 17:30–22:30"). A caption under it: "From their site, Dec 6" with the page as a link, or
   "Edited by hand", or nothing. Then **Edit hours**, and with a hand edit, **Read from website again**.
7. **The editor,** `PlaceHoursEditor` on a model in `BrightLightsPlaces`: each day is a three-way choice, Open,
   Closed or Unknown. An open day can add periods, each with an optional meal and optional times. Mine Galavant's
   editor in `IdeaDetailView` for its states, not its layout. Follow jon-platform `swiftui-forms.md`. **Save**
   calls `setHours`. Saving all-unknown stores nil.
8. **One line on cards and rows** (`PlaceHoursSummary`, pure, tested): with no hours, nothing. Otherwise, today's
   state first ("Open today 17:00–23:00", "Closed today", "Hours unknown today"), then the closed days
   ("Closed Mon, Tue") when there are any. The Places row and the place card show it under the existing lines.

### Tests

- `PlaceHours` round-trips through the row, and a `hand` source never keeps a URL.
- `setHours` and `clearHandHours` write what item 5 says.
- `PlaceHoursSummary`: no hours; open today with times; open today without times; closed today; unknown today; a
  week with two closed days; Sunday-first calendars still put Monday first.
- The editor model: setting a day closed, adding and removing a period, saving all-unknown gives nil.

### Done when

- A's PR has merged in jon-platform and B is built on it.
- Tests pass, the build is green through `quiet-run`, SwiftLint is clean, and the fields are in
  `cloudkit-expected-fields.txt`.

### S1 device pass

Deploy the six `places` columns to Production, run `install-mcp-helper` on the mini, then on TestFlight on the iPad:
1. Open a restaurant: no Hours caption, every day "—". **Edit hours**: set Monday Closed, Tuesday to Sunday Open
   with Dinner 17:30–22:30. Save.
2. The detail says "Edited by hand", the row says "Closed Mon" and, on a Tuesday, "Open today Dinner 17:30–22:30".
3. On the iPhone, within a minute or two, the same place shows the same.
4. In ChatGPT, `find_places` still answers (the helper is current).

## S2 — The Mac reads hours

### Goal

ADR-0017 D3 and D4: each night, after the source checks, the Mac reads hours for up to 25 places from their
websites and writes what it finds, with its source.

### The work

1. **`PlaceHoursReader`** in `BrightLightsChecking`, pure in its decisions and injected in its fetching:
   - **Which places** (`PlaceHoursQueue.next(places:now:limit:)`, pure): kind food, drink or coffee; standing not
     Not for us; a `websiteURL`; `hoursSource` not `hand`. First those with no `hoursCheckedAt`, by `createdAt`, then
     those checked over 30 days ago, oldest first. At most 25.
   - **Fetching:** through the checker's existing politeness: `RobotsRules` per host, the pass pacer's one second
     between requests, no rendering, and a challenge or 403 counts as nothing found. The home page first. If it
     gives no hours, at most one more same-host page, chosen by `HoursPageLink.best(in:)` (pure): link text or path
     containing hours, visit, location, contact or about, in that order.
   - **Reading a page:** `JSONLDReader` for `openingHours` strings or `openingHoursSpecification` objects on a
     Restaurant, LocalBusiness or Place, turned into lines `WeeklyHoursParser` takes. If there are none, it's
     nothing found. **No model call** ([ADR-0017 Amendment 1](../../decisions/0017-opening-hours.md#amendment-1--the-mac-reads-structured-hours-only-a-chat-refresh-finds-the-rest-2026-12-07)):
     the places it can't read wait for a chat refresh (ADR-0018, M10).
   - **What it writes**, in one write per place: found, the hours, source `website`, the page URL, the words (the
     JSON-LD lines joined), `hoursReadAt` and `hoursCheckedAt` now. Not found,
     `hoursCheckedAt` only. A place whose `hoursSource` became `hand` since the queue was read is skipped at write
     time.
2. **`CheckerRuntime`** runs the reader after `runPass`, inside the same lease and activity, before the sync that
   follows the pass. A failed place never stops the others.
3. **The check report** (`CheckReportRecord`) gains one line per night: places tried, found, nothing found, and
   blocked by robots. `scripts/check-report` prints it.

### Tests

- `PlaceHoursQueue.next`: kinds, standings, no website, hand hours, never-checked first, the 30-day boundary, the
  limit.
- `HoursPageLink.best`: invented home pages with an "Hours & Location" link, a `/visit` path, an off-host link
  (ignored), and none.
- Reading invented pages: `openingHoursSpecification` objects, `openingHours` strings, and a page with hours only as
  text, which is nothing found and makes no model call.
- Writing: found, not found (older hours kept), and a place turned to `hand` between queue and write.
- Robots: a disallowed home page is never fetched and counts as blocked.

### Done when

- Tests pass, both builds are green through `quiet-run`, and SwiftLint is clean.
- No live fetching in tests. The first real run is the gate.

### S2 device pass

On the mini, install the build with `scripts/install-bright-lights`, and let one night run. Then:
1. `scripts/check-report --days 1` shows the hours line, with up to 25 tried.
2. On the iPad, open three places it found: each shows "From their site" with a date and a working link, and the
   hours match the site.
3. Edit one by hand, and check after the next night that it's still yours.
4. Tell the architect the counts from the report and any place whose hours were wrong.

## S3 — What's open

### Goal

ADR-0017 D6: filter places and lists by what's open on a day, and give the chat the hours.

### The work

1. **`PlaceFilter` gains `open: OpenDay?`** (`today`, or a `Weekday`), pure: a place passes when its day isn't
   closed. With meals chosen, it passes when the day serves any chosen meal, by `WeeklyHours.serves(_:on:)`, or the
   answer is unknown. A place with no hours passes. `today` resolves with `@Dependency(\.date.now)` and the current
   calendar.
2. **The Open menu** beside the meal filter in Places, on the map and in the list: Any, Today, then Monday to
   Sunday. The choice is device-local `@Shared(.appStorage("brightLightsPlaceOpenFilter"))`, as the label filter
   is. A row that passes only because its day is unknown shows "Hours unknown" in its hours line.
3. **A list's detail** gets the same Open menu beside Not yet, using the same filter.
4. **The chat.** `find_places` in `BrightLightsMCPServer` includes each place's hours (the seven days' display
   strings, and the source and date) and takes an optional `open_on`
   (`today` or a weekday name) through the same `PlaceFilter`. M7's server instruction that there are no hours
   becomes: hours come from the place's website and can be wrong, unknown isn't closed, and say when a day is
   unknown.

### Tests

- `PlaceFilter.open`: closed, open, unknown and no hours, each with and without a meal; `today` on a fixed date.
- The MCP tools: a place's hours in the output, and `open_on` filtering, on an invented store.

### Done when

- Tests pass, both builds and the helper's are green through `quiet-run`, and SwiftLint is clean.

### S3 device pass

On TestFlight on the iPad, and the mini's helper reinstalled:
1. In Places, choose Open → Monday with Dinner: a place closed Mondays disappears, and one with no hours stays with
   "Hours unknown".
2. On a list, the same menu narrows it the same way.
3. In ChatGPT: "what on our lists is open for dinner on Monday in Greenpoint?" The answer names hours and says which
   are unknown.
