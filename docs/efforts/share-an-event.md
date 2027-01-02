# Effort — Share an event

Status: Blocked
Summary: Share an event's page from Safari, check the title, venue and dates in Bright Lights, and add it as a kept event, even for a venue we don't follow. It comes in two steps. The first only reads one event page, and is tried on about five real pages you'd want to share. The share flow is built only if that reading holds up. No schema change.

**Implements:** [ADR-0016 Amendment 1](../decisions/0016-map-search-and-the-share-sheet.md#amendment-1--share-an-event-proposed-2027-01-02).

- [ ] Dispatch 1: read one event page. Close out with `--keep-brief`.
- [ ] Dispatch 2: the share flow. Not started until the trial below has passed.

## Dispatch 1: read one event page

Package only, in `BrightLightsExtraction`. Nothing in the app changes.

- **One entry point** beside `extract`: a page's HTML and URL in, event candidates out, the page's own event first.
  Leave the listing prompt and ladder as they are.
- **A candidate** has a title, an optional venue name, an optional ticket link, and its dates as one enum: one date
  (with or without a clock time), a run (opens and closes), closes only, or unknown. No source ID and no stable key.
- **Ladder.** JSON-LD `Event` data first: venue from `location.name`; an event whose URL is the page's comes first. If
  the page's event has no title or no date, **one** model call over the visible text (the first 30,000 characters) and links, with its own prompt
  and schema. The prompt asks for the event the page is about, and then any others. Same rules on dates as the listing
  prompt: New York time, never guess a time, infer a missing year as the closest.
- **Code validates** the model's dates. A date it can't parse is unknown, never dropped with the whole event.
- **Probe test,** enabled only when `BRIGHT_LIGHTS_SHARED_PAGES` names a folder: reads each `.html` file there with
  the live model, using the key in `ANTHROPIC_API_KEY`, and prints each candidate and which rung found it. Neither the
  pages nor the key are committed.

**Tests** (invented fixtures): JSON-LD with venue; the page's own event ahead of a related one; no JSON-LD goes to the
model; "Through March 14" gives closes only; a bad date leaves the title and venue; one model call for a long page.

## The trial (architect, with Jon)

Jon saves about five pages from Safari on a Mac (File → Save As → Page Source) into one folder, starting with
[El Museo's Teddy Sandoval exhibition](https://elmuseo.org/exhibition/teddy-sandoval-and-the-butch-gardens-school-of-art/),
and runs the probe. **It passes** when title, venue and dates are right on at least four. A miss that a prompt or
validation fix cures is fixed and rerun. Otherwise stop and tell Jon what it got wrong.

## Dispatch 2: the share flow

### The extension

- A shared web page shows **Place | Event**. It starts on Event when the page has JSON-LD `Event` data, else Place.
  Apple Maps places and contact cards show no choice.
- **Place** works as it does now.
- **Event** writes the page (HTML, URL, title, when it was shared) to an inbox folder in the app group, one file per
  share, and says "Saved. Open Bright Lights to check it." No model call, no database write.

### In the app

- When the app becomes active with a page waiting, it reads it (dispatch 1) and shows a sheet, oldest first: title,
  venue, one date or a run, optional time, ticket link. **Add**, **Later** (keeps the file), **Discard** (deletes it).
- With more than one candidate, the sheet starts on the first and lets Jon pick another.
- **Blanks are Jon's to fill.** With no model key, offline, or nothing found, the sheet opens with the page's title and
  the rest blank. Closes only starts the run today. **Add** needs a title, a venue and a date. Something with no end is
  a place, not an event.
- **The venue field** is prefilled from a followed venue or presenter when the page's host is one of its registered
  hosts, else from the reading.

### Add

One function in the package, one write transaction:

- **Source:** an active source whose name matches the venue (`PlaceNameNormalization`). Otherwise insert one with
  registry ID `shared:<normalized venue>`, type `shared`, mode manual, no registered hosts, its UUID derived from the
  household and registry ID as seeded sources' are.
- **Listing:** through `Listing.reconcile` (`capturedBy: .browser`, `complete: false`). The shared page's URL, without
  tracking parameters, is its event URL and its identity, so sharing it again updates one listing. `rung` is what read
  it, and `.model` when typed by hand: **no new enum case,** because an older build couldn't decode it.
- **Kept:** no reaction, cleared or pass becomes kept, with its taste record. Interested, booked and went stay.
- Delete the inbox file only after the write succeeds.

### Shared sources

- `SourceRegistry`'s apply never retires a `shared:` source. Bump `registry_version`, so a build without that rule
  writes no registry fields.
- `RoundsProjection` leaves them out of every group and the badge.

### Tests

- **Package:** a new venue makes one shared source; a matching name reuses the followed source; sharing twice makes one
  listing; a cleared listing becomes kept and a booked one stays booked; an added event isn't in `NewProjection`;
  registry apply leaves shared sources active; Rounds leaves them out.
- **App unit:** inbox files are read oldest first, Later keeps one, Discard and a successful Add delete it, and a
  failed Add keeps it.

## Done when

Each dispatch: its tests pass, `scripts/verify` is green, and closeout has run.

**Device pass (dispatch 2):** (risk) TestFlight, your iPhone. In Safari, share an exhibition page → Bright Lights →
Event. Open Bright Lights → title, venue and dates are there → Add. It shows under its venue on the trip or on Possible
Bookings, not in Events to Review, and Capture doesn't list the venue. Quit and reopen: it's still there.

## Out of scope

- Bare links with no page, posters and photos, shared text.
- The Mac mini reading or rechecking anything.
- Following a shared venue from the app, or merging it if the registry adds that venue later.
- Getting-home times for a shared venue: it has no location.
