# ADR-0014: Chat stages places — a helper on the Mac mini reads our vocabulary and stages labeled places for review

*Status: proposed — 2026-11-30; Amendment 1 (planning reads) proposed 2026-12-02; Amendment 2 (the helper is its
own package) proposed 2026-12-05. Summary: A chat in ChatGPT, Claude or Codex can read what Bright Lights knows (the
facets and labels in use, the lists, and which places we have and how they stand) and **stage** a set of places,
each with suggested labels in our own vocabulary, an image link and a reason. The staged set waits on Jon's devices
in the same review that imports a list (ADR-0011 D8), and one tap imports it. The helper is embedded in Bright
Lights' Mac app, which already runs on the always-on mini. It follows jon-platform ADR-0007: reads only, writes
only stage, and a person's tap is the only commit.*

## Context

Jon asked on 2026-11-30 for "a staging area for the chat tool to put ideas into Bright Lights", as Galavant has, and
said that the chat should see "our facet and freeform taxonomy" so the places it stages "come in with suggested tags
that match what's already in our world".

What exists:

- **jon-platform ADR-0007** puts app data in front of chat assistants through a local stdio MCP server, built on
  `MCPServerKit`. Read tools are read-only. A write tool only **stages** into an inbox, and the app's review is the
  only commit. The contract a paste would carry is the contract the tool stages, checked by the same decoder.
- **Galavant ADR-0052** is the closest instance: `stage_trip_return` checks the return with the paste door's code
  and stages a file in its iCloud Drive inbox (`ChatAccessKit`, jon-platform ADR-0009). A **From Chat** row then
  imports the set with one tap. Read tools (`list_trips`, `get_trip`) work from an exported copy of the data,
  because Galavant doesn't run on the Mac.
- **Bright Lights runs on the Mac mini** (ADR-0003), and the mini is meant to host every app's chat connection
  (jon-platform `mcp-access.md`). So Bright Lights can use ADR-0007 D1 as written: a helper embedded in the Mac
  app's bundle.
- **ADR-0011's review** already handles a batch of incoming places: match each to Apple Maps, mark the ones we've
  been to, and import in one transaction. **ADR-0013** gives places labels and one shared vocabulary function.

## Decision

1. **`brightlights-mcp` is embedded in the Mac app** (jon-platform ADR-0007 D1) and registered on the mini with
   `scripts/install-mcp-helper` and a `brightlights` tunnel profile.
2. **Reads come from the mini's own data.** The helper reads the Mac app's database read-only, if a helper launched
   by `tunnel-client` can open it, which ADR-0007 lists as unproven. If it can't, the Mac app writes a derived
   export whenever its data changes. M7's first slice finds out which, and either way the reads are as fresh as the
   mini's sync.
3. **The read tools:**
   - **`get_vocabulary`** returns ADR-0013 D8's vocabulary: each facet with its labels and how many places carry
     them, the loose labels with counts, the eight kinds, and the four meals. Its description tells the model to
     call it before suggesting labels.
   - **`find_places`** filters by name, labels, facet, kind, meal, standing and list, using ADR-0013 D9's rules.
     For each place it returns the name, neighborhood, kind, standing, labels, the lists it's on with rank, and the
     last visit. It's capped in size, as ADR-0007 D5 requires.
   - **`list_lists`** returns each list with its score.

   No internal IDs, notes about people, or pictures cross. Places are named by name and address.
4. **One write tool, `stage_places(text)`,** where `text` is a **`BL-PLACES`** contract, version 1:

   ```json
   {"title": "Sichuan in Flushing", "note": "…",
    "places": [{"name": "…", "area": "Flushing", "address": "…", "website": "…", "image_url": "…",
                "why": "…", "labels": [{"facet": "Cuisine", "label": "Sichuan"}, {"label": "takeout"}]}]}
   ```

   - **The helper checks it with the app's own decoder** and returns any error with `isError`, so the model fixes
     it in the chat (Galavant ADR-0052 D3).
   - **The result reports labels against the vocabulary:** which matched, which are new, and the closest existing
     label for each new one ("new: Szechuan; did you mean Sichuan?"). The model can correct itself and stage again
     before Jon ever sees it.
   - **`image_url` is the place's own picture or nothing:** the image on the place's website or on the published
     page the chat read, never a generated, stock or search-result image (jon-platform ADR-0007 Amendment 2-D4).
   - The tool isn't read-only, so ChatGPT asks first. That's the second checkpoint (ADR-0007 D3).
5. **The inbox is Bright Lights' iCloud Drive container, through `ChatAccessKit`,** as for Galavant, so a set
   staged on the mini reaches the iPad and iPhone. Staged sets are Jon's: Wendy sees the places once they're
   imported.
6. **Review is ADR-0011 D8's review, for incoming places from any door.** A **From Chat** banner at the top of
   Places lists the staged sets, newest first. Opening one shows each place with its Apple Maps match, a **Been**
   toggle, the chat's reason, its picture, and its labels as chips:
   - existing labels start accepted;
   - new labels start off, and need a tap, as ADR-0013 D6 requires.

   **Import** writes the places (to try, someday, as ADR-0011 D2 has it), their accepted labels and their pictures
   (ADR-0012) in one transaction, and moves the file to `Processed/`. **Dismiss** moves it without importing.
7. **Paste is the fallback.** The same `BL-PLACES` text pasted into **From Chat → Paste** goes through the same
   decoder and the same review (ADR-0007 D6). A chat that can't reach the mini still works.
8. **The contract travels with the server.** The server's instructions carry the contract and its rules: call
   `get_vocabulary` first, use an existing label whenever one fits, and give a reason for each place. Their first
   512 characters stand alone and name every tool (jon-platform ADR-0007; Yes Chef ADR-0060 Amendment 2-D6), and
   they end with Yes Chef's fallback: if a call fails or times out, print the `BL-PLACES` text for Jon to paste.

This ADR is the first instance of jon-platform ADR-0007 Amendment 2 (proposed alongside): the vocabulary tool,
the label check, and new labels needing a tap. Yes Chef adopts the same rules in its ADR-0060 Amendment 6.

## Considered and rejected

- **A standalone helper reading an export, as Galavant does.** Bright Lights is on the Mac already, so the export
  is only the fallback.
- **The helper writing places directly.** ADR-0007 D3 forbids it, and a staged set may be wrong in ways only a
  person catches, like a match to the wrong restaurant.
- **Chats creating lists.** A list is a published thing read from its page in Jon's session (ADR-0011 D6). A chat's
  set is a set of places, and its title is a label for the review only.
- **A synced staging table, so Wendy sees staged sets too.** It adds schema for something only Jon does. Revisit if
  Wendy starts using chat.

## Consequences

- No synced schema change: places, labels and pictures already exist by M7.
- The mini gains a helper and a tunnel profile, recorded in jon-platform `always-on-mac.md`'s "What runs" table.
- M7 builds it, after M6.

## Amendment 1 — the chat also plans (proposed 2026-12-02)

Jon asked on 2026-12-02 for planning questions ("where should we go tonight?", "we'll be in these areas, what's
unvisited?") with commentary on which lists each place is on, and asked that the reasoning run in a chat rather
than as API calls the app pays for. The tools above can stage places but can't answer those questions: they know
nothing about stays, booked shows or distance.

1. **Planning runs in the chat, never as an in-app model call.** The chat's own subscription pays for the
   reasoning, and Bright Lights pays nothing per question. The app's own model calls stay where they are: reading
   venue pages (ADR-0004), reading lists (ADR-0011) and screening (ADR-0006).
2. **`find_places` gains `near` and `within`.** `near` is an address, a place we have, a Neighborhood label, or a
   booked listing's venue. `within` is a walking distance, about 15 minutes by default. The helper works out the
   distance with MapKit and returns it on each place, because a chat model guesses distances badly. Each place
   also returns its list mentions with rank and list size, and once the grand tally exists (`open-questions.md`),
   its tally position.
3. **`get_stay` is a new read.** It returns the current stay, or a named upcoming one: its dates, and each day's
   booked listings (title, venue, venue address, time) and the places pinned to that day and to the stay. Errands
   stay out, since the Mac doesn't read Reminders (ADR-0008).
4. **`find_listings` is a new read.** What's on in a date window, with venue, time and our reaction, so "a show and
   dinner nearby" is one conversation. Listings are observations of public pages, so nothing personal crosses
   beyond our reactions, which the stay plan shows anyway.
5. **No hours until M9.** The server instructions tell the model that Bright Lights doesn't know opening hours yet,
   so it must say so rather than claim a place is open. M9 adds hours, and the menu and booking links, to
   `find_places`.
6. **Answers are text. Nothing is pinned from the chat.** Jon pins a place to a day in the app, which is one tap.
   A `stage_plan` tool would need its own review, and that waits until using the chat shows it's wanted.

**Considered and rejected:** an in-app planner calling `ModelClient`, because each question would cost an API call
and it would duplicate the chat. An in-app assistant (jon-platform `actionable-chat.md`) stays possible later, and
it would use these same reads.

**Consequences:** no synced schema change. M7 gains one slice for the planning reads, after the staging slices,
and its live pass asks the "where tonight" question against a real stay.

## Amendment 2 — the helper is its own package (2026-12-05)

Written with [M7](../milestones/M7-chat-staging.md). D1 said the helper is embedded in the Mac app's bundle, and
D2 left open whether a helper launched by `tunnel-client` can read the app's database.

1. **The helper is `BrightLightsMCP`, a top-level package with one executable, installed by `install-mcp-helper`,**
   as Galavant's is. That script is the one installer for every app (jon-platform ADR-0009 D2): it finds the repo's
   `*MCP` package and installs to `~/.local/bin`, a path `tunnel-client` accepts. Embedding would need a second
   Xcode target, a copy phase and its own signing, for nothing the helper uses: Bright Lights' Mac app isn't
   sandboxed, so the helper reads the database by path, and it writes the iCloud Drive inbox by path, as
   Galavant's helper does.
2. **The cost, and its guard.** Installing the app no longer updates the helper. So the helper compares the store's
   applied migrations with its own before every call, and a mismatch is an error that tells the chat to run
   `install-mcp-helper` on the mini. A helper that reads a newer schema never guesses.
3. **D2's direct read is the plan.** The helper opens the app's store read-only, from the same path function the app
   uses. M7 S1's device pass is the first time it runs under `tunnel-client`. Only if that fails does D2's export
   become a slice.

**Considered and rejected:** embedding as D1 had it, for the reason in point 1. A helper that ships inside the app
would update with it, but the migration check gives the same safety with one installer.
