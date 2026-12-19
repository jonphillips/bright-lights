# ADR-0022: Artists Jon plays — Vinyl Fever's evidence on a listing

*Status: proposed — 2026-12-18. Summary: Vinyl Fever, on the mini, writes a small versioned file of the artists Jon
plays: names, library plays, and the years each is in Jon's Selections or Replay. Bright Lights' Mac app, on the same
mini, reads it in each checking pass. It matches it to upcoming listings' performers by exact normalized name and
stores only the artists that match, in one synced table. A row then reads "Jon played 214× · Big Thief ·
Selections 2024", and Likely first puts those listings first unless our own decisions on the show or performer say
mostly no. No model, no tokens, nothing new on iPhone or iPad but the line and the order.*

## Context

Jon, 2026-12-16: "how we could incorporate artist interest with Vinyl Fever behavior without using 1,000,000
tokens". On 2026-12-18 he chose it as the next plan, and said Phillips-Mini runs Vinyl Fever's poller.

- **The evidence already exists, in Vinyl Fever.** Its library snapshot holds every track's play count and every
  playlist's members (vinyl-fever `docs/taste-intelligence.md`). Its playlist roles mark Jon's Selections
  (`keepers`) and Replay years (`replay`), and `ArtistIdentity` groups an artist's spellings and aliases.
- **Both apps run on the mini.** Vinyl Fever's home is the mini: the app, its polling and its tunnel
  (jon-platform `docs/always-on-mac.md`, decided 2026-11-26). Bright Lights' checking pass runs there too
  (ADR-0003).
- **Wendy's devices can't read Jon's iCloud Drive**, and neither can any iPhone or iPad without a person picking a
  folder. So the mini reads the file and syncs only what matched.
- **Performers are already a key.** ADR-0010 D2 counts decisions per performer across sources, with
  `TasteCounts.normalized` as the key. A listing's performers are a JSON array, often empty when the title is the
  act.

## Decision

1. **Vinyl Fever writes the file; its format is Vinyl Fever's.** `jon-platform/Vinyl Fever/Exports/artist-plays.json`
   in the shared container (jon-platform ADR-0013), written atomically after each library snapshot. Version 1:

   ```json
   {
     "version": 1,
     "generatedAt": "2026-12-18T09:00:00Z",
     "artists": [
       { "names": ["Example Band", "The Example Band"], "plays": 214,
         "selectionsYears": [2024], "replayYears": [2023, 2025] }
     ]
   }
   ```

   - `names`: the display name first, then every spelling and approved alias Vinyl Fever groups under the same
     `ArtistIdentity` key.
   - `plays`: library play counts summed over the artist's tracks, as Vinyl Fever's `top_artists` sums them.
   - `selectionsYears`, `replayYears`: the years, 2018 on, of playlists with the `keepers` and `replay` roles that
     hold at least one of the artist's songs. Ascending.
   - An artist is in the file when it has at least 5 plays, or any Selections or Replay year.
   - The brief is vinyl-fever `docs/efforts/artist-plays-export.md`.
2. **The mini reads it in every checking pass.** Bright Lights' Mac build carries the shared container
   `iCloud.com.jonphillips.platform`, as ADR-0013 D1 sets out, and opens the file through it, so no privacy grant is
   needed. Only the Mac that holds the checking lease reads it (ADR-0003).
   - **A newer version is a typed error,** reported, and nothing is written (jon-platform `semantic-fidelity.md`).
   - **A missing, unreadable or invalid file is a status, not a failure** (jon-platform `ui-and-platforms.md` §
     Mac privacy grants). Settings' checking pane shows one line: "Vinyl Fever: 41 artists matched, from Dec 18",
     or "Vinyl Fever: no artist file", or "Vinyl Fever: artist file is a newer version". Rows already stored stay.
3. **Matching is exact and deterministic.**
   - The key is `TasteCounts.normalized`, with a leading "the " dropped, on both sides.
   - A listing's names are its performers. When it has none, they're its whole title and then the title's parts,
     split on " with ", " w/ ", " + ", " / " and ", ". "&" and "and" don't split, so "Simon & Garfunkel" stays whole.
   - A name from the title that's one word matches only an artist with at least 25 plays or a Selections or Replay
     year. Performers always match exactly, whatever their length.
   - Listings counted: every canonical listing that hasn't ended (`startsAt`, or `closesAt` for a run, is today or
     later in New York).
4. **Only matched artists are stored, in one synced table, `artistPlays`.** One row per artist key: `id`,
   `householdID` (its one foreign key), `artistKey`, `name` (the file's display name), `plays`, `selectionsYear`
   and `replayYear` (the latest of each, nullable), `updatedAt`.
   - **The key is the one that matched a listing.** Devices can't read the file, so they match a listing's names
     against the rows' keys. An artist matched under two of its names on two listings gets two rows, both with the
     same `name`, `plays` and years. There's no alias column. The status counts artists, not rows (2026-12-19, PR
     #190).
   - **The mini is the only writer.** It upserts by `artistKey`, writes a row only when a value changes, and deletes
     rows whose artist no longer matches any counted listing or has left the file. With no unique index (CloudKit
     law 3), reads pick one row per key, lowest `id.uuidString` first, and the writer deletes the rest.
   - **The table is household data,** so Wendy's devices get it through the share, like every other table.
5. **The line on a row.** Where a row shows ADR-0010's evidence (Events to Review, the screen after a capture, a
   listing's detail), a matched listing also shows "Jon played 214× · Big Thief", then " · Selections 2024" when
   it has a Selections year, otherwise " · Replay 2025" when it has a Replay year. With several matched
   performers, the one with the most plays. It says "Jon" because the plays are Jon's and Wendy reads it too.
6. **Likely first puts them first.** Within a verdict rank (ADR-0010 D4), a listing with a matched artist sorts
   before one without, unless ADR-0010 D2's evidence for it is its show or a performer key and that key is mostly
   no (picked × 2 < decided). Then score, then date, as now. "By date" is unchanged. The model's evidence per row
   (ADR-0010 D5) gets the same line.
7. **Nothing new leaves the mini but the matched rows.** Jon's whole artist list stays in his iCloud Drive. It never
   goes into a prompt or a chat tool's answer (ADR-0014). The matched rows reach the chat tools only as part of a
   listing's evidence line, if a later change adds it.

## Considered and rejected

- **A model reading Jon's listening.** Jon's ask rules it out, and an exact name match answers it.
- **A column on `listings`.** Listings are written by the mini and by captures on any device (ADR-0005). A column
  would be overwritten by a capture or need a second writer. A table keyed by artist is written by one Mac, and
  every listing, wherever it was captured, picks up its line from it.
- **Syncing the whole artist file.** Thousands of artists Jon plays, on Wendy's devices, for the few dozen that are
  ever on a New York stage.
- **Reading the file through iCloud Drive's Files and Folders grant.** It works, but the house rule keeps data where
  no grant is needed, and the shared container is how Jon's apps already reach `jon-platform`.
- **Lifting `ArtistIdentity` into a jon-platform package now** so both apps share one key. The file carries every
  spelling Vinyl Fever knows, so Bright Lights needs no alias rules of its own. The two normalizers are recorded in
  jon-platform's `SEAM-LEDGER.md`, and a lift waits for its trigger.
- **Recent plays from the listening log.** They only start when polling began (October 2026), and library plays
  already count device plays through Sync Library on the mini.

## Consequences

- **A new synced table,** so the PR that adds it is escalated, and Jon deploys `artistPlays` to Production before
  the next TestFlight (jon-platform `persistence-and-sync.md` § Adding a synced table or column).
- **The Mac's App ID gets `iCloud.com.jonphillips.platform`** in the developer portal, Jon's step before the build
  that reads it (ADR-0013 D1).
- **The device gate waits on Vinyl Fever's export.** Bright Lights builds against an invented file. The line appears
  once the mini's Vinyl Fever has written its first one.
- **The open question "Artist interest from Vinyl Fever" is answered** and leaves `open-questions.md`.
