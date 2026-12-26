# ADR-0014: Chat stages places — a helper on the Mac mini reads our vocabulary and stages labeled places for review

*Status: proposed — 2026-11-30; Amendment 1 (planning reads) proposed 2026-12-02; Amendment 2 (the helper is its
own package) proposed 2026-12-05; Amendment 3 (the helper reads a snapshot) proposed 2026-12-08; Amendment 4 (a chat can stage a crowd list) proposed 2026-12-13. Summary: A chat in ChatGPT, Claude or Codex can read what Bright Lights knows (the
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

   Been turned on for a place we already have to try marks it tried (2026-12-24). Otherwise a place we have keeps
   its standing.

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
  set is a set of places, and its title is a label for the review only. (Amendment 4 lets a chat stage a page it
  read, such as a Reddit thread, as a crowd list. A chat still never invents a list.)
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
   also returns its list mentions with rank and list size, and its position in On several lists (ADR-0011
   Amendment 6).
3. **`get_stay` is a new read.** It returns the current stay, or a named upcoming one: its dates, each day's booked
   listings (title, venue, venue address, time, and a warning when one was cancelled or is no longer listed), its
   booked runs, and the places pinned to each day and to the stay. Errands stay out, since the Mac doesn't read
   Reminders (ADR-0008).
4. **`find_listings` is a new read.** What's on in a date window, with venue, time and our reaction, so "a show and
   dinner nearby" is one conversation. Listings are observations of public pages, so nothing personal crosses
   beyond our reactions, which the stay plan shows anyway.
5. **No hours until M9.** The server instructions tell the model that Bright Lights doesn't know opening hours yet,
   so it must say so rather than claim a place is open. M9 adds hours, and the menu and booking links, to
   `find_places`.
6. **Answers are text. Nothing is pinned from the chat.** Jon pins a place to a day in the app, which is one tap.
   A `stage_plan` tool would need its own review, and that waits until using the chat shows it's wanted.

**Since M9 and the S4 plan (2026-12-08):** D5 is spent, because M9 put hours, `open_on` and the booking links in
`find_places`. Bright Lights stores no venue addresses, so D3's booked listings carry the venue's name and area, and
`near` places a venue by name through Apple Maps ([M7 § S4](../milestones/archive/M7-chat-staging.md#s4--the-chat-plans)).

**Considered and rejected:** an in-app planner calling `ModelClient`, because each question would cost an API call
and it would duplicate the chat. An in-app assistant (jon-platform `actionable-chat.md`) stays possible later, and
it would use these same reads.

**Consequences:** no synced schema change. M7 gains one slice for the planning reads, after the staging slices,
and its live pass asks the "where tonight" question against a real stay.

## Amendment 2 — the helper is its own package (2026-12-05)

Written with [M7](../milestones/archive/M7-chat-staging.md). D1 said the helper is embedded in the Mac app's bundle, and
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

## Amendment 3 — the helper reads a snapshot the Mac app writes (2026-12-08)

Written with [M7 S1b](../milestones/archive/M7-chat-staging.md#s1b--the-helper-reads-a-snapshot). Amendment 2-D3 made the
direct read the plan, to be proven by M7 S1's device pass. It failed. Every read returned "SQLite error 23:
authorization denied" (2026-12-08).

**Why.** ADR-0016 moved the Mac app's store into its app group (`~/Library/Group Containers/group.com.jonphillips.
BrightLights/`) so the share extension could reach it. macOS keeps other processes out of an app's group container.
The helper runs under `tunnel-client`, isn't signed with the app group, and has no "access data from other apps"
grant, so opening the store fails with `EPERM`, which SQLite reports as error 23. Amendment 2-D1's reasoning, that
the app isn't sandboxed so the helper can read the store by path, stopped holding when the store moved. A Claude
Code session on the mini gets the same refusal listing that folder.

1. **The Mac app writes a snapshot of its store, and the helper reads that.** This is D2's export. It's a SQLite copy
   of the main schema, made with `VACUUM main INTO` and without the picture bytes (`placeImages` rows), which no
   tool reads. It's written to `~/Library/Application Support/BrightLights/`, a folder the unsandboxed app owns and
   any process of Jon's can read without a grant. It's written to a temporary file, then renamed over the old one,
   so a reader never sees half a file.
2. **The format's version is the migration list it carries.** The snapshot keeps `grdb_migrations`, so Amendment
   2-D2's check runs unchanged against it. A helper older than the snapshot fails loudly, and so does one newer.
   Every read tool's code stays as it is. Only the path changes.
3. **It's as fresh as the mini's sync.** The Mac app writes it at launch and after its own tables change, a few
   seconds after a burst settles. That covers a change synced from Wendy's phone or Jon's iPad. Writes to the sync
   metadatabase alone don't trigger one. Only the Mac app writes it; the iPhone and iPad never do.
4. **A missing or failed snapshot is a status, not silence** (jon-platform `ui-and-platforms.md` § Mac privacy
   grants). The Mac app's Settings shows when it last wrote the snapshot, or the last failure. The helper's error
   for a missing snapshot tells the chat to open Bright Lights on the mini.

**Considered and rejected:**
- **Granting `tunnel-client` access to other apps' data.** Every app's helper runs under it, so every helper would
  reach every app's container. The grant also belongs to the one signed app that does the work, and an unattended
  Mac never waits on a prompt.
- **Signing the helper with the app group** (jon-platform ADR-0007 D2's first branch). On macOS a `group.`
  identifier needs a provisioning profile, which only a bundle carries. So the helper would become an app bundle
  with its own signing, which Amendment 2 chose against. Whether that read works silently is still unproven.
- **A derived JSON export holding only the fields the tools need.** That would mean a second copy of every read
  (vocabulary, filter, list score, and S4's stays and distances) written against a new format. A snapshot keeps one
  set of reads. D5's limits still hold at the tool boundary, where the model sees output.
- **Moving the store back out of the app group.** The share extension needs it there (ADR-0016).

**Consequences:** no synced schema change. M7 gains S1b ahead of S4, and S4 waits on S1b's device pass instead of
S1's. Reads lag the app by a few seconds. The snapshot is a second copy of our data on the mini, in a folder only
Jon's account reads, and it holds no pictures. jon-platform ADR-0007's Open item gets the finding.

## Amendment 4 — a chat can stage a crowd list (proposed 2026-12-13, revised 2026-12-14)

Jon asked on 2026-12-13 for a chat to read a Reddit thread of people's favorite bites in NYC, find the places, and
post them as a list. `stage_places` can already stage the places, but they arrive as a loose set, with no list
and no score. This decision's "Considered and rejected" ruled out chats creating lists, because a list is a
published thing read from its own page (ADR-0011 D6). A thread is a published page too. The only difference is
who reads it: the in-app browser reads a ranked list, and a chat reads a thread of comments, where knowing that "Joe's
on Carmine" and "Joe's Pizza" mean one place, and that a joke isn't a recommendation, takes judgment. So the
rejection stands: a chat never invents a list. What changes is that a chat may read a page and stage it as one.

Jon settled two points: a crowd list sits on the Lists screen with the published lists, and it's **sorted by how
many people recommended each place, not ranked**. He expects most places to be mentioned once.

**Revised 2026-12-14, before any of it was built.** The first version required a permalink and a quote for every
recommendation, and the app counted the permalinks. Jon's first real use broke it: ChatGPT mined a long r/FoodNYC
thread through search and archived copies, found about 140 places and what to order at each, and could not get the
comments' permalinks, so the contract refused the whole set. The permalinks were never checked by anyone; they
only made the chat's judgment look like the app's count. So the chat now reports its count, says how much of the
thread it read, and gives quotes and permalinks when it has them. The app still validates, merges, orders and shows,
and its merge never adds up two readings it can't tell apart. A crowd list also carries what to order.

1. **A crowd list is a list whose page is a discussion.** Its page URL is its identity, as in ADR-0011 D1, so
   staging the same thread again updates that list. Its publisher is where it was posted ("r/FoodNYC"), and the
   short name comes from that, as for any list. The score ("9 of 34") and the Been toggle work unchanged. The URL
   is the thread's own (Reddit's `/comments/<id>/…`), never a share link (`/s/…`), which Bright Lights can't
   resolve without fetching (D8), so the contract refuses one; and every Reddit form of a thread's URL
   canonicalizes to one, so a second reading finds the first one's list.
2. **`BL-PLACES` v1 gains optional fields.** All are additive, so v1 stays v1:
   - At the top level, `source`: `{"url": "https://…", "publisher": "r/FoodNYC", "coverage": "partial"}`. Its
     presence makes the set a crowd list, and `title` is the thread's title. `coverage` is required: `"whole"`
     when the chat read every comment, `"partial"` when it read some of them.
   - On each place, only with `source`:
     - `mentions` (required): how many different commenters the chat saw recommend the place, in what it read.
       It's a count of what was read, never an estimate of the rest.
     - `quotes` (optional, up to 3): `{"text": "…", "url": "https://…"}`, each in a commenter's words and 200
       characters at most, with the comment's permalink when the chat has it. There can't be more quotes than
       `mentions`.
     - `dishes` (optional, up to 8): `{"name": "Brown butter corn cake", "mentions": 6}`, what people say to
       order there, with its own count when the chat counted it. A dish name is 60 characters at most, and a
       dish's count can't exceed its place's, since every commenter who recommends a dish recommends the place.

   With `source`, a set may hold up to 150 places instead of 50. Any of the place fields without `source` is an
   error. The helper checks all of this with the app's decoder, as D4 has it.
3. **The model reads; the app validates, merges and orders.** The chat's job is the judgment: which comments
   recommend which places and dishes, which names are one place, and how much of the thread it read. The app's job is
   deterministic (jon-platform "deterministic before the model"): it checks the counts against each other, merges
   them, and orders the list, in pure steps after review. Nothing is ranked: `rank` stays nil.
4. **Every count is a floor, and floors merge by taking the larger.** A count says "at least this many people", and
   with `"whole"` coverage it's the whole thread's count. Two readings of one place can't be told apart, so the app
   never adds them up: a place read as 6 and then as 8 is 8, not 14. That holds for two staged rows the review matched
   to one Apple Maps place, for staging the thread again, and for sync's convergence. On restaging, an entry
   keeps its quote and its dishes when the new reading has none, and takes the new ones when it has them. A list's
   coverage becomes `"whole"` once any reading was whole.
5. **What's stored.** A crowd list's entries carry the count in a new nullable `mentions` column on
   `placeListEntries`. A published list's entries never set it, and a list is a crowd list when its entries carry
   it, with no list-level kind to drift from them. The list carries its coverage in a new nullable `coverage`
   column on `placeLists`, since coverage belongs to the reading, not to any place. The first quote is the entry's
   blurb. The dishes are written as one line into the entry's `detailsAsListed`, in the chat's order, such as
   "Brown butter corn cake 6+ · Summer tomato croissant", which the place card and the list row already show. The
   other quotes and every permalink aren't stored: the thread is one tap away.
6. **How it shows.** A crowd list orders its entries by mentions, most first, then by name. A row shows "6×" where a
   published list shows its rank, or "6+" when the list's coverage is partial, and nothing when the count is 1.
   Places shows the membership as "FoodNYC · 6+", or just "FoodNYC". The list's header says it was read by a chat
   from its publisher, with the date, and "part of the thread" when the coverage is partial, so a crowd list never
   passes for a critic's ranking or for a complete count (jon-platform `semantic-fidelity.md`).
7. **Staging the thread again adds and updates, and never marks an entry left.** A published list drops entries
   on purpose (ADR-0011 D5). A chat that rereads a thread can simply miss a place, so a crowd list's entries leave
   only when Jon deletes them. This also lets a big thread arrive in parts: each set with the same `source` adds to
   the same list.
8. **Review is D6's review, with the list on top.** A set with `source` opens in From Chat with a header naming
   the list it becomes and how much of the thread was read, and each row shows its count, its quotes (each linked to
   its comment when it has a permalink), and its dishes under the chat's reason. **Import** writes the places,
   labels and pictures as D6 does, and the list and its entries, in one transaction.
9. **Bright Lights never fetches the thread.** The chat reads it under its own terms, from the page or an archived
   copy. If it can't read the thread at all, Jon pastes its text into the chat, and the rest is unchanged. The
   server's instructions say so, and say how to fill the fields honestly.
10. **The reads report crowd lists.** `find_places`' list mentions carry a crowd entry's count and dish line, and
    `list_lists` marks a crowd list and its coverage, so "what's on the FoodNYC list near us?" works like any
    other list, and a chat restaging a thread can see what an earlier reading found.

**Considered and rejected:**
- **The chat ranks the places.** A thread has no ranks.
- **The app counts permalinks** (this amendment's first version). It made a permalink for every recommendation
  the price of importing anything, and the first real thread couldn't pay it. The count it gave was no more
  checked than the chat's own.
- **A per-place count quality** (exact, at least, unknown). Coverage is a fact about the reading, so it's stated
  once, for the list. "Unknown" on a crowd list is "at least one": the chat saw someone recommend the place, or it
  wouldn't stage it.
- **Adding counts across readings,** or across two rows matched to one place. The overlap is unknown, so the sum
  can claim people who don't exist. The larger floor is always true.
- **Storing permalinks to merge readings exactly.** A union of permalinks would beat the larger floor only when
  both readings had them all, which is the case that didn't happen.
- **A dish table.** Dishes are read, not queried. The line on the entry is what the screens show, and a table
  would be a menu model for a personal list.
- **Storing every mention.** A new synced table for quotes nobody rereads. The count and one quote are what the
  screen uses.
- **A list-level kind column.** It could disagree with the entries. The mentions column already says what kind
  of list it is; coverage only qualifies the counts.
- **Several threads in one list.** One page, one list, as ADR-0011 D1. Revisit if Jon wants a merged "best bites"
  list from several threads.
- **Reading the thread in the in-app browser.** Possible, but ADR-0011's reader expects a list of entries, and
  a thread of comments needs the judgment D3 gives the chat.

**Consequences:** two synced columns in one migration, so Jon merges the slice and deploys it to Production. The
migration is new to the helper, so `install-mcp-helper` runs on the mini after it. M13 builds it in one slice,
after M12.
