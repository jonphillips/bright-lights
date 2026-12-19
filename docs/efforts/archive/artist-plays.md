# Effort — Artists Jon plays, on a listing

**Status:** Ready · **Summary:** The mini reads Vinyl Fever's artist file in each checking pass, matches it to
upcoming listings' performers by exact name, and syncs only the artists that match, in a new `artistPlays` table.
Rows in Events to Review and a listing's detail say "Jon played 214× · Big Thief · Selections 2024", and Likely first
puts those listings first. No model.

**Implements:** [ADR-0022](../../decisions/0022-artists-jon-plays.md). Branch `effort/artist-plays`. One PR.
**Model:** `TasteCounts` (`BrightLightsTaste/TasteCounts.swift`: `normalized`, `performerNames`, `sorted`,
`result(for:)`), `TastePrompt` (its evidence lines), `ScreenList` (the evidence line at its row), `ListingDetailView`
(`BrightLights/AppContainer.swift`), `CheckerRuntime.performCheck` and `SourceChecker.runPass` (where the hours read
runs), `SettingsView`'s Last pass section, and the `placeLenses` migration as the pattern for a household table
(`DatabaseMigrations.swift`, `SyncEngine`'s table list, `cloudkit-expected-fields.txt`).

**Merges.** It adds a synced table, so the architect imports its fields to Development at review and escalates; Jon
merges and deploys `artistPlays` to Production.

## Why

Jon, 2026-12-16 and 2026-12-18, in the ADR: artist interest from Vinyl Fever, without tokens.

## Decisions pinned in this plan

1. **The file, `ArtistPlaysFile`,** in `BrightLightsTaste`: `Codable`, the ADR's version 1 exactly (`version`,
   `generatedAt`, `artists` of `names`, `plays`, `selectionsYears`, `replayYears`). `decode(_ data: Data) throws`
   (typed errors) gives `.newerVersion(Int)` when `version > 1` and `.invalid` when it doesn't decode or an artist
   has no names.
2. **The match, `ArtistPlaysMatch`,** pure, in `BrightLightsTaste`:
   `matches(file: ArtistPlaysFile, listings: [Listing], now: Date, calendar: Calendar) -> [ArtistPlaysMatch.Artist]`,
   where `Artist` has `key`, `name`, `plays`, `selectionsYear: Int?`, `replayYear: Int?` (the latest of each).
   - `key(_:)`: `TasteCounts.normalized`, then a leading "the " dropped. Every name in `names` maps to its artist.
     When two artists share a key, the one with more plays wins.
   - A listing counts when `closesAt ?? startsAt` falls on today or later in New York.
   - Its names are `TasteCounts.performerNames(performers)`, minus empty ones. With none, the whole title, then its
     parts split on " with ", " w/ ", " + ", " / " and ", ".
   - A one-word key from the title matches only an artist with `plays >= 25` or a Selections or Replay year.
   - The result: each matched artist once, sorted by key.
3. **The table, `artistPlays`,** in `BrightLightsSchema`, a migration like `placeLenses`':

   | Column | Type | Notes |
   | --- | --- | --- |
   | `id` | TEXT PK, UUID | |
   | `householdID` | TEXT, FK `households` ON DELETE CASCADE | its one foreign key |
   | `artistKey` | TEXT NOT NULL | ADR-0022 D3's key |
   | `name` | TEXT NOT NULL | the file's display name |
   | `plays` | INTEGER NOT NULL | |
   | `selectionsYear` | INTEGER | nullable |
   | `replayYear` | INTEGER | nullable |
   | `updatedAt` | TEXT NOT NULL | |

   An index on `householdID`, and no unique index. It joins `SyncEngine`'s table list and
   `cloudkit-expected-fields.txt`. `ArtistPlay.canonical` picks one row per `artistKey`, lowest `id.uuidString`.
4. **The write, `ArtistPlayOperations.apply(_ matches:, householdID:, now:, makeID:, in db:)`,** one transaction:
   insert a new key, update a row only when `name`, `plays`, `selectionsYear` or `replayYear` differ (setting
   `updatedAt`), delete rows whose key isn't in `matches`, and delete duplicates past the canonical row. It returns
   the counts (new, changed, deleted).
5. **The read on the mini.** An `artistPlaysFileClient` dependency: `read() async -> Result<Data, ArtistPlaysFileError>`.
   - Live on macOS: the container `iCloud.com.jonphillips.platform` via `FileManager.url(forUbiquityContainerIdentifier:)`,
     then `Documents/Vinyl Fever/Exports/artist-plays.json`, read with `NSFileCoordinator`. `.missing` when the
     container or file isn't there. On iOS it's unimplemented and never called.
   - `CheckerRuntime.performCheck` calls it after `runPassWithHours`, inside the same lease check, before the
     second `syncChanges()`. Decode, match against `Listing.canonical`, then `apply` for the household. A failed
     read or decode writes nothing.
   - The macOS entitlement files, Development and Production, add `iCloud.com.jonphillips.platform` to both container
     lists. `project.yml`'s Info.plist properties add ADR-0013 D1's `NSUbiquitousContainers` entry, with its values
     identical.
6. **Its status.** `CheckerRuntime.Pass` gains `artists: ArtistPlaysStatus` (`.matched(count:, generatedAt:)`,
   `.missing`, `.newerVersion`, `.invalid`). Settings' Last pass adds one line: "Vinyl Fever: 41 artists matched,
   from Dec 18", "Vinyl Fever: no artist file", "Vinyl Fever: artist file is a newer version" or "Vinyl Fever:
   artist file can't be read". The check report's record gains the same status as a string.
7. **The line.** `ArtistPlaysLine.line(for listing: Listing, plays: [ArtistPlay]) -> String?` in `BrightLightsTaste`
   matches the listing's names (D2's rules, without the date filter) against the rows' keys and picks the most
   plays: "Jon played 214× · Big Thief", plus " · Selections 2024" or else " · Replay 2025". `ScreenList` shows it
   under ADR-0010's evidence line, in the same style, and `ListingDetailView` shows it under the performers. Both
   read rows with `@FetchAll(ArtistPlay.canonical)`.
8. **The order.** `TasteCounts.sorted` takes `artistKeys: Set<String>`. Under Likely first, after the verdict rank:
   a listing with a matched artist comes first, unless its `result(for:).evidence` is a show or performer key with
   `picked * 2 < decided`. Then score, then date. By date is unchanged. `ScreenList` passes the canonical rows' keys.
9. **The prompt.** `TastePrompt`'s evidence lines for a row add the D7 line when there is one.

## Tests

In `BrightLightsTasteTests` and `BrightLightsSchemaTests`, with every artist and listing invented:
- `ArtistPlaysFile`: version 1 decodes; version 2 is `.newerVersion(2)`; a missing field and empty `names` are
  `.invalid`.
- `ArtistPlaysMatch`: a performer matches with and without "The"; an alias in `names` matches; a title-only listing
  matches whole and by a " with " part; "Simon & Garfunkel" doesn't split; a one-word title part needs 25 plays or a
  year, and a one-word performer doesn't; a listing that ended yesterday doesn't count and a run closing today does;
  two artists sharing a key keep the one with more plays.
- `ArtistPlayOperations.apply`: insert, an unchanged row isn't rewritten (same `updatedAt`), a changed count is, an
  unmatched row is deleted, and seeded duplicates converge to the lowest id.
- `ArtistPlaysLine`: the Selections suffix wins over Replay; none without a year; the most-played performer is named.
- `TasteCounts.sorted`: a matched listing outranks an unmatched one with the same score; a matched listing whose
  performer key is kept 1 of 5 doesn't; By date ignores matches.

## Done when

The tests pass, `scripts/check-drift.sh` passes, and closeout (ADR-0005 D16) appends the device gate below.

## Device gate (Jon)

Before it: Jon adds `iCloud.com.jonphillips.platform` to Bright Lights' App IDs, deploys `artistPlays` to
Production, installs on Phillips-Mini with `scripts/install-bright-lights`, and Vinyl Fever on the mini has written
`artist-plays.json` (vinyl-fever `effort/artist-plays-export`).
1. On the mini → Bright Lights → Settings → Sources and checking → Check all now → Last pass reads "Vinyl Fever:
   N artists matched, from" today.
2. TestFlight, iPad → Events to Review at a music venue → a show by an artist you play reads "Jon played …×" under
   its row, and sits above shows you don't play. Open it → the same line is under the performers.
3. Wendy's iPhone → the same show shows the same line.
