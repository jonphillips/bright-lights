# M7 — Chat staging

*Architect, 2026-12-05. Arc: from places that come in only from a list or a tap on the map, to a chat in ChatGPT,
Claude or Codex that reads what Bright Lights knows, stages places labeled in our own vocabulary, and answers
"where tonight?" from our stays and lists. Decision: [ADR-0014](../../decisions/0014-chat-stages-places.md), with its
Amendments 1 to 3, under jon-platform ADR-0007 and its Amendment 2. It starts after M6. The repo is public, so
every fixture uses invented places.*

The order after it (Jon, 2026-12-02, and 2026-12-06): **M9** opening hours
([ADR-0017](../../decisions/0017-opening-hours.md)) runs before S3, then **M8** lenses
([ADR-0015](../../decisions/0015-place-lenses.md)). **M10**, chat refresh and booking
([ADR-0018](../../decisions/0018-chat-refreshes-places.md)), is proposed to follow S3, ahead of S4 and M8
(2026-12-07).

## Slice ledger

- [x] **S1** — The helper and its reads
- [x] **S2** — Staging places
- [x] **S3** — From Chat, on the devices
- [x] **S1b** — The helper reads a snapshot
- [x] **S4** — The chat plans

**Between S2 and S3** (Jon, 2026-12-05): the effort [device-pass-round-2](../../efforts/archive/device-pass-round-2.md) runs
first, because it fixes a crash and a Capture review that can't be saved. Then map search, the app-group store and the
share extension run ([ADR-0016](../../decisions/0016-map-search-and-the-share-sheet.md)), and S3 follows them. All four
have merged (the share extension last, #114, 2026-12-07), so S3 is next.

Each slice is one dispatch, in this order. Every slice is expanded below. S4 was expanded on 2026-12-08, after S1b's
device pass showed the reads work through the tunnel.

**Merges:** no slice adds synced schema, so the architect merges each on approve.

**Device passes.** S1's pass is the one that matters for the rest: it's the first time a helper launched by
`tunnel-client` opens the mini's database (ADR-0014 D2). S2 and S3 don't build on it, so they're dispatched without
waiting. S4 waits for it: if the direct read fails, the architect plans ADR-0014 D2's export as S1b instead.

**S1's device pass failed** (Jon, 2026-12-08): every read returned SQLite error 23, because the store now lives in
the app group, which a helper under `tunnel-client` can't open. S1b, below, is that export
([ADR-0014 Amendment 3](../../decisions/0014-chat-stages-places.md#amendment-3--the-helper-reads-a-snapshot-the-mac-app-writes-2026-12-08)).
S4 now waits for S1b's device pass, which reruns S1's. It passed on 2026-12-08, so S4 is next.

## What's settled for all of M7

- **The helper is `BrightLightsMCP`**, a top-level package with one executable product, `brightlights-mcp`, as
  Galavant's `GalavantMCP` is. `install-mcp-helper` builds it and installs it to `~/.local/bin` on the mini
  ([ADR-0014 Amendment 2](../../decisions/0014-chat-stages-places.md#amendment-2--the-helper-is-its-own-package-2026-12-05)).
  It depends on `BrightLightsLibrary` and on jon-platform's `MCPServerKit`, `ChatAccessKit` and `LLMHandoffKit` by
  path. Logic lives in a `BrightLightsMCPServer` library target, so tests reach it, and `main.swift` only starts
  the server.
- **Every rule the chat and the app share lives in `BrightLightsPlaces`**, never in the helper: the vocabulary
  (`PlaceVocabulary.read`), the place filter (`PlaceFilter`), the closest-label match
  (`LabelSuggestion.closestLabelID`), the list score (`PlaceListScore`), and from S2 the `BL-PLACES` decoder. The
  helper formats their results as JSON and nothing more.
- **Which store.** From S1b, the helper reads the snapshot the Mac app writes of its store, not the store
  itself (ADR-0014 Amendment 3). Release reads the Production snapshot, and `--development` reads the Debug one.
  Both paths come from one function in `BrightLightsSchema` (`BrightLightsStorage`), which the Mac app's snapshot
  writer also uses, so they can't drift. The same flag picks the Development chat folder, through
  `ChatAccessHelperFolder.isDevelopment(arguments:)`.
- **Read-only, always.** The helper opens the snapshot with GRDB's read-only configuration: no migrations, no
  `SyncEngine`, no metadatabase. It never writes it. The only thing it writes is a staged file (S2).
- **A helper older than the app fails loudly.** Before the first read on each call, the helper compares the store's
  applied migrations with `BrightLightsDatabaseMigrations`' identifiers. If the store has one the helper doesn't
  know, every tool returns `isError`: "Bright Lights on the Mac is newer than its chat helper. Run
  install-mcp-helper in the bright-lights checkout on the mini." If the store lacks one the helper knows, the
  error says the Mac app hasn't opened its database since an update. Both errors are written for the chat to pass
  on.
- **Which household.** The household the app shows: the same resolution the app uses at launch, survivor of
  convergence included (ADR-0009). With none, the tools return an error saying the Mac hasn't synced a household.
- **No IDs cross.** No UUIDs, people's names or notes about people go out (ADR-0014 D3). A place is its name and
  address; a label is its facet and name; a list is its title. A test asserts no output contains a UUID.
- **Size caps** (ADR-0007 D5): `find_places` returns at most 40 places, with `total` and, when cut, a line telling
  the chat to narrow the filter. No other read returns more than 200 rows.
- **The tunnel** is profile `brightlights`, health port **8083** (Vinyl Fever 8080, Yes Chef 8081, Galavant 8082),
  and it runs on the mini, beside the Mac app, whatever Mac hosts the other apps' tunnels.

## S1 — The helper and its reads

**Goal:** a chat in ChatGPT on Jon's iPad can ask what labels we use, which places we have and how they stand, and
which lists we follow, answered from the mini's own data. Nothing can be staged yet. Branch
`m7/s1-helper-and-reads`.

**What's there already.** Galavant's `GalavantMCP` is the shape: `Package.swift`, a server target whose `make(…)`
returns an `MCPServer`, and a three-line `main.swift`. `MCPServerKit`'s `mcp-hello` shows the tool API.
`PlaceVocabulary.read(householdID:in:)`, `PlaceFilter` and `PlaceLabelFilter`, `PlaceListScore` and
`PlaceListMembershipProjection` are what the Places screens already use.

### Decisions pinned in this plan

1. **`get_vocabulary`**, read-only, no input. Returns:
   - `facets`: in order, each `{name, labels: [{name, places}]}`;
   - `loose_labels`: `[{name, places}]`;
   - `kinds` (the eight `PlaceKind` names) and `meals` (the four `Meal` names), as the app spells them.

   Its description: "Call this before suggesting or filtering by labels. Use an existing label whenever one fits."
2. **`find_places`**, read-only. Every input is optional and they combine with AND, using `PlaceFilter`'s rules
   (ADR-0013 D9):
   - `name` (substring, case- and accent-insensitive), `labels` (`[{facet?, label}]`, matched by normalized name;
     an unknown one is an error naming the closest), `facet` (has any label in it), `kind`, `meal`, `standing`
     (`to_try`, `tried` or `not_for_us`, each covering its priorities or verdicts), `list` (title or short name),
     `not_yet` (true: not been, as the Places filter has it).
   - Not for us places are left out unless `standing` asks for them, as the Places screen does.
   - Each place: `name`, `address`, `neighborhood` (its Neighborhood label, if any), `kind`, `meals`, `standing`
     (in the check sheet's words, "to try · someday", "tried · our place"), `website`,
     `labels` (`[{facet?, label}]`), `lists` (`[{list, rank?, of}]`, "of" being the list's entry count),
     `last_visit` (date only), `season` when it has one.
   - Sorted by name. At most 40, with `total`.
3. **`list_lists`**, read-only, no input. Each list: `title`, `short_name`, `publisher`, `entries`, and its score
   as the app shows it (`been`, `of`).
4. **Server instructions, S1's version.** The first 512 characters stand alone: what Bright Lights is (Jon and
   Wendy's NYC places and shows), that it names places by name and address, and every tool by name. Then: call
   `get_vocabulary` first; Bright Lights doesn't know opening hours, so never say a place is open; if a call fails
   or times out, say so rather than guess. S2 adds the staging rules.
5. **Setup doc.** `docs/chat-access-setup.md`, modeled on Galavant's: `install-mcp-helper` in the bright-lights
   checkout on the mini, `scripts/mcp-tunnel init brightlights <tunnel> ~/.local/bin/brightlights-mcp
   --health-port 8083`, `install-agent brightlights`, the ChatGPT plugin step, and the one Files and Folders prompt
   for `tunnel-client` if S2's staging raises it. Linked from `docs/README.md`.
6. **Drift control.** `scripts/check-drift.sh` gains `swift test --package-path BrightLightsMCP`, through
   `quiet-run` like the library's.

### The work

1. `BrightLightsStorage` gains the Debug store's path, and `bootstrapBrightLightsDatabase` uses both paths from it.
2. The `BrightLightsMCP` package: the server target, the three tools, the migration check, the household
   resolution, and the instructions.
3. The setup doc, the drift line, the `docs/README.md` link. Closeout.

### Tests

In `BrightLightsMCP`, against a temporary database migrated with `BrightLightsDatabaseMigrations` and seeded with
invented places, labels and lists. Calls go through `MCPServer`'s tool handlers, not the functions behind them.

- `get_vocabulary`: facets in order with counts, loose labels, kinds and meals; a merged-away duplicate label
  isn't listed twice.
- `find_places`: each filter alone and two together; Not for us hidden by default; an unknown label is an error
  naming the closest; 41 matches return 40 and `total` 41 with the narrowing line; a place on two lists shows both
  with rank and size.
- `list_lists`: the score matches `PlaceListScore` for the same rows.
- No output from any tool contains a UUID.
- The migration check: a store with an extra identifier, and one missing the newest, each make every tool return
  `isError` with its message; a store opened read-only is never written (its file's modification date and size are
  unchanged after every tool runs).
- The instructions' first 512 characters name every tool.

### Done when

- `scripts/check-drift.sh` passes, with the new package's tests, and CI is green.
- Closeout (ADR-0005 D16), with a device gate whose check is § S1 device pass.

### S1 device pass

Jon, on the mini, after merge:
1. Install the Mac app from `main` with `scripts/install-bright-lights`, then follow `docs/chat-access-setup.md`:
   create the `brightlights` tunnel at platform.openai.com, `install-mcp-helper`, `mcp-tunnel init` and
   `install-agent`. `mcp-tunnel status brightlights` reads live and ready.
2. In ChatGPT on the iPad, add the plugin and ask "What labels do we use in Bright Lights?" The answer lists our
   facets and labels with counts, matching Settings → Labels.
3. Ask "Which places in Williamsburg haven't we been to?" and "How are we doing on the NYT list?" The places and
   score match the app's Places filter and Lists card.
4. Tell the architect if any call failed to open the database. That answer decides S4 (see Device passes, above).

**Not in S1:** staging, the review on devices, stays, listings and distances (S4), and an export fallback (only
if the device pass needs it).

## S2 — Staging places

**Goal:** a chat stages a set of places, each with labels in our vocabulary, a reason and its own picture, and
learns before Jon sees it which labels matched. The set waits as a file in Bright Lights' iCloud Drive inbox.
Nothing shows on the devices until S3. Branch `m7/s2-staging-places`.

### Decisions pinned in this plan

1. **The contract, `BL-PLACES` version 1** (ADR-0014 D4). The text is a line `BL-PLACES v1`, then one JSON object:
   - `title` (required, 1–80 characters), `note` (optional);
   - `places` (1–50), each with `name` (required), `area`, `address`, `website`, `image_url`, `image_page`, `why`
     (required, the chat's reason), and `labels` (`[{facet?, label}]`, at most eight).
   - `image_url` needs `image_page`, the published page it came from (jon-platform ADR-0007 Amd 2-D4), and both
     must be `https`.
   - A missing contract line is accepted when the JSON is otherwise valid, since models drop it (Galavant
     ADR-0052's lesson); the decoder reports it as a warning, not an error.
2. **`BLPlacesContract`** in `BrightLightsPlaces` decodes and validates it, with errors written for a chat to act
   on ("place 3 has no why"). The helper (S2) and the paste door (S3) both call it.
3. **The label check**, `BLPlacesLabelCheck` in `BrightLightsPlaces`, pure, over `PlaceVocabulary`:
   - each label matched by `PlaceLabel.normalized` within its facet, or among loose labels;
   - **an unknown facet is an error** (a chat never creates a facet: Amd 2-D1);
   - a label that matches nothing is new, with its closest existing label in the same facet from
     `LabelSuggestion.closestLabelID`.
   - An unreadable vocabulary skips the check and never blocks staging (Amd 2-D2).
4. **`stage_places(text)`**, not read-only and not destructive, so ChatGPT asks first (ADR-0007 D3):
   - decode, then check labels; any error returns `isError` and stages nothing;
   - otherwise stage the text unchanged with `HandoffInbox` into the Chat Access inbox, extension `blplaces`,
     named for the title;
   - return `{staged: "6 places · Sichuan in Flushing", labels: {matched: [...], new: [{label, did_you_mean?}]},
     next: "Jon reviews them in Bright Lights → Places → From Chat."}`. When any label is new, `next` adds: "If a
     new label means an existing one, stage again with it; the newer set replaces this one."
   - **A re-stage replaces**: staging a set with the same title within an hour overwrites the earlier file, so a
     corrected set doesn't land twice. Any other title is a new file.
5. **The inbox folder.** The Mac app makes sure the Chat Access folder exists at launch (Production in Release,
   Development in Debug), through `ChatAccessFolder` on its ubiquity container, which it already opens for check
   reports. The helper finds it with `ChatAccessHelperFolder.existing`; if it's missing, the error says to open
   Bright Lights on the mini once.
6. **Server instructions, complete.** S1's text plus the contract, with one worked example using invented places,
   and the rules: call `get_vocabulary` first; use an existing label whenever one fits, and send a new one only
   when nothing does; never invent a facet; give every place a reason; `image_url` only from the place's own site
   or the published page the chat read, sent with that page, never a generated, stock or search-result image;
   call `stage_places` rather than printing the set. They end with the fallback: if the call fails or times out,
   print the `BL-PLACES` text so Jon can paste it into Bright Lights. The first 512 characters still name every
   tool.

### The work

1. `BrightLightsPlaces`: `BLPlacesContract` and `BLPlacesLabelCheck` (1–3).
2. `BrightLightsMCP`: `stage_places` and the instructions (4, 6).
3. The Mac app: the folder at launch (5).
4. `docs/chat-access-setup.md`: the Files and Folders prompt on the first stage. Closeout.

### Tests

- `BLPlacesContract`: a valid set decodes; a missing title, a place with no why, 51 places, nine labels, an
  `image_url` without `image_page`, and an `http` image each fail with a message naming the place; a missing
  contract line decodes with a warning.
- `BLPlacesLabelCheck`: "sichuan" and "Sichuán" match Sichuan; "Szechuan" is new with Sichuan as closest; an
  unknown facet is an error; a loose label matches only loose labels; an empty vocabulary makes every label new
  and nothing fails.
- `stage_places` through the server, with a temporary inbox: a valid set writes one `blplaces` file whose text is
  the input; an invalid one writes nothing and returns `isError`; the result lists matched and new labels; the same
  title within the hour replaces the file, and after it adds a second.
- The instructions' first 512 characters name every tool, and the worked example decodes with
  `BLPlacesContract`.

### Done when

- `scripts/check-drift.sh` passes, and CI is green.
- Closeout, with a device gate whose check is § S2 device pass.

### S2 device pass

On the mini, `install-mcp-helper` from `main` (it restarts the tunnel). In ChatGPT on the iPad: "Find five Sichuan
places in Flushing we don't have, and stage them in Bright Lights." ChatGPT calls `get_vocabulary`, asks before
`stage_places`, and reports matched and new labels. On the mini, the chat inbox under
`~/Library/Mobile Documents/iCloud~com~jonphillips~BrightLights/` holds one `.blplaces` file. Ask it to fix a new label to an existing one and stage again: still one
file.

**Not in S2:** anything on the devices (S3), and a staged set with no places.

## S3 — From Chat, on the devices

**Goal:** a staged set shows at the top of Places on Jon's iPad and iPhone, opens in the same review a list import
uses, and one tap imports its places with their labels and pictures. A paste works the same way. Branch
`m7/s3-from-chat`.

**What's there already.** `IncomingPlaces` was written for "every source of incoming places", and its
`IncomingPlaceOrigin` has one case, `.list`. `ListImportModel` and `ListImportReviewView` run the review: Apple
Maps matching, Been, skip, and one import transaction. S3's `PlaceLabelOperations` assign labels, S2a's operations
add pictures with `sourceKind` `chat` already in the schema, and Galavant's `ChatInboxModel` shows how a device
watches the inbox with `ChatInboxWatcher`, reads with `ChatInboxFileClient`, and claims a file into `Processed/`.

### Decisions pinned in this plan

1. **iCloud Drive on iOS.** The iOS entitlements, Debug and Release, gain `CloudDocuments` and the ubiquity
   container, as the Mac's already have. The executor confirms the provisioning profiles pick it up in both
   configurations and says in the PR what `testflight` needed, if anything.
2. **The inbox model**, `ChatInboxModel` in `BrightLightsPlaces`, after Galavant's: it watches the inbox for
   `blplaces` files, decodes each with `BLPlacesContract`, and lists sets newest first with title, place count
   and staged time. A file that doesn't decode shows as unreadable, with **Dismiss**. No setting turns it on: the
   inbox is per iCloud account, so it's empty on Wendy's devices, and the banner shows only when it has a set.
   Unclaimed files expire after 30 days, as `ChatInboxRetention` does for Galavant.
3. **The banner.** At the top of Places, list and map alike: "From Chat · 2 sets", opening a list of sets. With
   one set it opens that set's review directly. The list's toolbar holds **Paste**.
4. **The review is ADR-0011 D8's.** `IncomingPlaceOrigin` gains `.chat(title:note:fileURL:)`, and the chat's set
   flows through `IncomingPlaces`, matching, Been and skip unchanged. A chat place matches Apple Maps through `ListMatching`'s existing steps (address, then area,
   then name), with the contract's `address` and `area` as a list entry's. A
   chat row adds, under the match:
   - the chat's **why**, in full;
   - the **picture**, fetched when the review opens, with its page's host and **Remove**. A failed fetch shows
     nothing and the place imports without one (Amd 2-D4);
   - **label chips**: existing labels start accepted, new ones start off and read "New: Szechuan", with "Sichuan?"
     beside a new one that has a closest (ADR-0013 D6; Amd 2-D3). A tap toggles.

   A row whose match is a place we already have says "Already ours", with its standing, and Been starts at that
   standing.
5. **Import**, one transaction, in `PlaceStagingOperations.importStaged` in `BrightLightsPlaces`:
   - a new place is `toTry(.someday)` (ADR-0011 D2), with kind from Apple Maps, `websiteURL` from the contract
     when Apple has none, and marked tried, as a list import does, when Been is on;
   - an existing place keeps its standing and fields, and gains only what's new: accepted labels it lacks, and the
     picture when it has fewer than four;
   - accepted new labels are created in their facet first, with the derived ID, so two devices creating
     "Szechuan" make one row;
   - the picture is processed by `ImagingKit` and saved with `sourceKind` `chat` and `sourceURL` the image's page.
     Pictures are fetched before the transaction opens, never inside it;
   - then the file is claimed into `Processed/`. **Dismiss** claims it without importing.
6. **No model call.** The review never asks the app's model for more labels: the chat's labels are the suggestion
   (Amd 2-D3). The detail's own suggestions (M6 S4) still work afterwards, as for any place.
7. **Paste.** **From Chat → Paste** reads the clipboard through `BLPlacesContract` and opens the same review with
   `.chat(…fileURL: nil)`. A decode error shows its message. Import from a paste claims nothing.

### Settled since this plan was written (2026-12-07)

S3 was planned on 2026-12-05. Since then, list import has gained list-wide labels, ratings and address-assisted
matching, the share extension has shipped, and M10 has been planned on top of this inbox. These points add to the
decisions above, and win where they differ.

8. **One inbox, two kinds of file, one of them now.** M10 S3 adds `blrefresh` files and `BL-REFRESH` paste to this
   same From Chat (ADR-0018 D5). So `ChatInboxModel` watches through a list of `ChatInboxItemKind`s, holding only
   `blplaces` for now, and each entry is an enum, `ChatInboxEntry`, with the cases `.places(BLPlacesContract,
   staged: Date, fileURL: URL)` and `.unreadable(fileURL: URL, reason: String)`. M10 adds a case and a kind. Paste
   chooses its decoder by the contract line, and with no line it tries `BL-PLACES`, so M10 adds a branch without
   changing this one. Nothing for refresh is built here.
9. **A chat set's review drops the list's parts.** `ListImportReviewView` switches on the origin:
   - `.chat` shows a header with the set's title and note, where a list shows the **List** section (title and
     publisher) and the **Updating** line;
   - **Labels** keeps **Add neighborhoods**, since a chat's `area` isn't a label, but drops **Labels for every
     place**, because each row carries its own chips (decision 4);
   - there's no line saying where the entries were read from, no **Rating** line and no **Left the list**;
   - the title is "From Chat" and the button is "Import N places". Nothing creates a `PlaceList`.
10. **Entitlements, concretely.** The iOS and Mac apps share the App ID `com.jonphillips.BrightLights`, and the Mac
    already uses iCloud Documents with it, so the identifier should need no change in the developer portal. Only
    the iOS app's two entitlements files change. `BrightLightsShare`'s don't, because the extension never reads the
    inbox.
11. **The Mac shows From Chat too.** It's the same Places screen, and the Mac's entitlements already reach the
    container. Importing on the mini is allowed, and it's the same transaction.
12. **No hours on import.** A chat place comes in with no hours, the same as a place added from the map.

### The work

1. Entitlements (1).
2. `BrightLightsPlaces`: `ChatInboxModel` and `ChatInboxEntry`, the `.chat` origin, the review's chat state (why,
   picture, chips), `PlaceStagingOperations.importStaged` (2, 4, 5, 7, 8).
3. The app: the banner, the sets list with Paste, and the chat rows in `ListImportReviewView` (3, 4, 9, 11).
   Closeout.

### Tests

Package, with invented places and generated images:
- `ChatInboxModel` with a stub file client: sets newest first; an unreadable file shows as unreadable; a claimed
  file leaves the list; a file of another extension in the folder is ignored (8).
- Paste: text with no contract line decodes as `BL-PLACES` (8).
- The review: existing labels start accepted and new ones off; a toggle sticks; Remove drops the picture; "Already
  ours" rows start Been at their standing.
- `importStaged`: new places are to try, someday, with labels and a `chat` picture; an existing place gains only
  missing labels and keeps its standing; a fifth picture isn't added; a new label is created once when two rows
  carry it; a failed picture fetch still imports the place; a skipped row writes nothing; it's one transaction (a
  forced failure leaves no rows).
- Paste: valid text opens the review; invalid text shows the decoder's message.

### Done when

- `scripts/check-drift.sh` passes, and CI is green.
- Closeout, with a device gate whose check is § S3 device pass.

### S3 device pass

On TestFlight, after S2's pass has left a staged set:
1. On the iPad, Places shows "From Chat"; open the set. Each place shows its match, the chat's reason, its picture
   and label chips, existing ones on and new ones off.
2. Turn on one new label, remove one picture, mark one place Been, skip one, and Import. The places appear in
   Places as to try with those labels, the Been one as tried, and the banner is gone.
3. On the iPhone, the same places and labels show, and no banner.
4. On Wendy's phone, the places show; she never sees a banner.
5. In a chat that can't reach the mini (or with the tunnel stopped), ask for the `BL-PLACES` text, copy it, and
   use **From Chat → Paste** on the iPad: the same review opens.

**Not in S3:** a synced staging table or Wendy's own staged sets (ADR-0014, rejected), the planning reads (S4), and
creating lists from a chat.

## S1b — The helper reads a snapshot

**Goal:** the reads S1 built answer in ChatGPT again, from a snapshot the Mac app writes of its store, because the
helper can't open the store in the app group. Branch `m7/s1b-the-helper-reads-a-snapshot`.

**What's there already.** `BrightLightsStorage.macDatabaseURL(home:isDebug:)` is the helper's path today, and
`BrightLightsMCPServer.make` opens it with a new read-only `DatabaseQueue` for each call, so a file replaced between
calls is picked up with no change. `stageVocabulary` reads the same path. `bootstrapBrightLightsDatabase` attaches
the sync metadatabase, so it isn't part of the main schema. No table has a persistent trigger: SQLiteData's sync
triggers are temporary. The Mac app's Settings has Sync, Source checking and Booking reminders sections to copy.

### Decisions pinned in this plan

1. **The path.** `BrightLightsStorage.chatSnapshotURL(home:isDebug:)` returns
   `~/Library/Application Support/BrightLights/chat-snapshot.sqlite`, or `chat-snapshot-development.sqlite` for
   Debug. The helper's `storeURL` returns it, and `macDatabaseURL` is no longer used by the helper. The folder isn't
   the old store's folder (the store used to sit directly in Application Support), so the legacy store move can't
   mistake it for a store.
2. **Writing it.** `BrightLightsChatSnapshot.write(from: any DatabaseReader, to: URL)` in `BrightLightsSchema`:
   - `VACUUM main INTO` a temporary file in the same folder. It runs outside a transaction, since SQLite refuses it
     inside one, and it works on a read-only connection.
   - Open the copy alone, `DELETE FROM "placeImages"`, then `VACUUM`. The copy is in rollback-journal mode, so a
     read-only open never needs `-wal` or `-shm` files. A test pins that.
   - Rename it over the snapshot, creating the folder if it's missing. On any failure, remove the temporary file and
     throw. The old snapshot stays.
3. **When.** A `ChatSnapshotWriter` in `BrightLightsSchema`, started only by the Mac app (`#if os(macOS)`, in the
   live context only, so never in tests or previews; Release and Debug alike):
   - It writes once at launch, after the migrations run.
   - It watches the app's own tables, not the attached metadatabase, and writes 5 seconds after the last change, so
     a burst writes once. It never runs two writes at once.
   - It uses `@Dependency(\.continuousClock)` and `\.date`, so tests drive the debounce.
4. **Status.** The writer keeps `lastWritten: Date?` and `lastFailure: String?`. The Mac app's Settings gains a
   **Chat access** section (macOS only): "Snapshot written 2 minutes ago", or the failure in words with the time it
   happened. Failures are also logged under the `ChatSnapshot` category.
5. **The helper's errors.** A missing snapshot: "Bright Lights on the mini hasn't written its chat snapshot yet. Open
   Bright Lights on the mini, then try again." A snapshot missing a migration the helper knows: "Bright Lights on the
   mini hasn't written a snapshot since an update. Open Bright Lights on the mini, then try again." The newer-app
   error is unchanged. `stageVocabulary` keeps treating an unreadable vocabulary as "skip the label check", so
   staging never needs the snapshot.
6. **Docs.** `docs/chat-access-setup.md` says the tools read a snapshot the Mac app writes, so Bright Lights must be
   running on the mini, and its troubleshooting gains the two new errors and Settings → Chat access.

### The work

1. `BrightLightsStorage.chatSnapshotURL`, `BrightLightsChatSnapshot.write`, and `ChatSnapshotWriter`, with tests.
2. The Mac app starts the writer, and Settings gains Chat access.
3. The helper reads the snapshot, with the new errors and tests.
4. The setup doc. Closeout, whose device-pass line replaces M7 S1's.

### Tests

In `BrightLightsSchema`, against a temporary store migrated with `BrightLightsDatabaseMigrations` and seeded with
invented places, a label, a list and a picture:

- The snapshot opens read-only and holds the places, labels, lists and `grdb_migrations`. It has no `placeImages`
  rows, and it's in rollback-journal mode with no `-wal` or `-shm` beside it after a read-only open.
- Writing over an existing snapshot replaces it, and a connection opened before the write still reads the old one.
- A write that fails (an unwritable folder) leaves the old snapshot and no temporary file, and throws.
- The writer: launch writes once; three changes within 5 seconds write once, 5 seconds after the last; a change
  during a write leads to one more write; a failure sets `lastFailure`, and the next success clears it.

In `BrightLightsMCP`: the existing tool tests run against a snapshot made by `BrightLightsChatSnapshot.write`, not
the migrated store. A missing snapshot, and one missing the newest migration, each make every read tool return
`isError` with its message, while `stage_places` still stages.

### Done when

- `scripts/check-drift.sh` passes and CI is green.
- Closeout (ADR-0005 D16), with a device gate whose check is § S1b device pass, replacing M7 S1's line.

### S1b device pass

Jon, on the mini, after merge:
1. `scripts/install-bright-lights`, open Bright Lights, then `install-mcp-helper`. Settings → Chat access says the
   snapshot was written moments ago.
2. In ChatGPT on the iPad, rerun S1's device pass: "What labels do we use in Bright Lights?", "Which places in
   Williamsburg haven't we been to?", "How are we doing on the NYT list?" Each matches the app, and none fails.
3. On the iPad, mark one of those Williamsburg places tried. Within a minute or so, ask the second question again:
   that place is gone from the answer.
4. Tell the architect whether every read answered. That decides S4.

**Not in S1b:** pictures for the chat, a snapshot on the iPhone or iPad, and any change to staging.

## S4 — The chat plans

**Goal:** in a chat, "where should we eat before the Bell House on Friday?" or "what's unvisited near our
apartment?" gets an answer from our stays, our booked shows, our lists and real walking times, with no model call
paid by the app ([ADR-0014 Amendment 1](../../decisions/0014-chat-stages-places.md#amendment-1--the-chat-also-plans-proposed-2026-12-02)).
Branch `m7/s4-the-chat-plans`.

**What's there already.** `BrightLightsMCPServer.make` holds every tool, and injects `now` as a parameter, so tests
drive it. `find_places` already returns hours, `open_on`, list ranks with list sizes, and M10's facts.
`places_to_refresh` already resolves `stay` as `next` or a date. `StayPlanProjection` builds a stay's days, booked
listings, pinned places and undated pins, and `WhatsOnProjection` holds What's on's visibility rules, privately.
Every place has a latitude and longitude. `NYCNeighborhoods` holds the polygons the Neighborhood labels come from.
`MapPlaceSearchClient` (MapPlacesKit) searches Apple Maps, and `PlaceSearchRegions.newYork` is the app's region.
Nothing in the code asks MapKit for a walking time yet. A source has a name, a type and an area, but no address.

### Decisions pinned in this plan

Settled since the goal was written (2026-12-08): M9 shipped hours, so the "no hours" rule is gone, and Bright
Lights stores no venue addresses, so a venue is placed by name through Apple Maps (ADR-0014's Amendment 1 notes
both).

1. **`find_places` gains `near` and `within`.** `within` is walking minutes, 15 by default, from 1 to 30. `near`
   is resolved in this order, and the first match wins:
   - **a place we have**, by normalized name: an exact match, or a sole `contains` match. Several contain matches
     are an error that names up to five, so the chat can pick one;
   - **a Neighborhood label**, at the centre of its area in `NYCNeighborhoods`: the mean of the outer ring of its
     largest polygon. That's a new `NYCNeighborhoods.center(named:)`, with a test;
   - **a venue**: a household source whose type is `venue`, `presenter` or `festival`, by normalized name. Apple
     Maps finds it with `searchPointsOfInterest("<name> <area>", .regions([PlaceSearchRegions.newYork]))`, and
     the first result is it;
   - **anything else** is an address or a landmark: `search` in the same region, first result.

   No result is an error: "Couldn't place '<near>' in New York. Give a street address or a place we have." A
   MapKit failure says so in words. The result echoes what `near` became: `"near": {"as": "place" | "neighborhood"
   | "venue" | "address", "name": …, "address": …}`, so the chat can say what it measured from.
2. **Walking times.**
   - **The radius.** After the other filters, the helper keeps places whose straight-line distance is at most
     `within` × 90 metres, since no walk beats the straight line at that pace.
   - **The times.** It asks MapKit for walking ETAs to the 25 nearest of those, at most four requests at once,
     through a `WalkingTimeClient` in `BrightLightsMCPServer`. The live value uses `MKDirections.calculateETA`
     with `.walking`, and a failed request is `nil` for that place, never an error for the call.
   - **What it returns.** Each place gains `walk_minutes`, rounded up. Places over `within` are dropped, and the
     rest sort by `walk_minutes`, then name. A place whose request failed gets an estimate, straight-line metres ×
     1.3 ÷ 80, rounded up, with `walk_estimated: true`. If any were estimated, `note` says "Some walking times are
     estimates: Apple Maps didn't answer."
   - **The cap.** If more than 25 places were in the radius, `note` says "Timed the 25 nearest of N. Narrow the
     filter to see others." The 40-place cap and `total` are unchanged. Without `near`, `find_places` is exactly
     what it is today.
   - **Injection.** `make` takes `placeSearch: MapPlaceSearchClient` and `walkingTimes: WalkingTimeClient`,
     defaulting to their live values, as it takes `now`. The helper's package gains `MapPlacesKit` by path.
3. **`get_stay`**, read-only. Input `stay`: `current`, `next`, or a date (`yyyy-MM-dd`) within a stay. With
   none, the current stay, else the next one. With no stay to return, the result says so: it isn't an error. It
   is built from `StayPlanProjection`, the app's own, and returns:
   - `today`: the New York date and weekday, so "Friday" resolves against the same day the app uses;
   - the stay's `arrives`, `departs` (absent when open) and `departure` (`booked`, `tentative` or `open`);
   - `days`, each with its date and weekday, `booked` listings (title, `venue` as the source's name, `area`, room,
     time as `HH:mm` in New York), and `places` pinned to it (name, address, neighborhood, meal, `visited`);
   - `undated`, the stay's pins with no day, in the same shape.

   No errands (ADR-0008). Its description tells the chat to pass a booked listing's `venue` to `find_places`'s
   `near`.
4. **`find_listings`**, read-only. Inputs: `from` and `to` (`yyyy-MM-dd`, inclusive), and `everything`.
   - **The window.** With no dates, it's the current stay, else the next one, else today and the 13 days after.
     A window longer than 62 days is an error.
   - **What crosses.** By default, listings with a picked reaction: kept, interested, booked or went. With
     `everything`, every listing What's on would show in that window. Either way, passed, cleared, cancelled and
     missing listings never cross. The rule is What's on's own: `WhatsOnProjection`'s visibility check becomes a
     public static in `BrightLightsSchema`, and What's on calls the same function.
   - **Each listing:** title, `venue`, `area`, room, `date`, `time`, `runs_through` for a run, `reaction` or
     null, `sold_out`, `on_sale` when that's still ahead, and `ticket_url`. Sorted by start.
   - **The cap.** At most 60, with `total` and, when cut, a `note` telling the chat to narrow the window.
5. **The instructions** gain the planning rules, kept short:
   - Call `get_stay` first for anything about a stay or a day.
   - Walking times come from `find_places` with `near`, never from the model's own guess. Say when one is
     estimated.
   - For a given day, pass `open_on`. Unknown hours aren't closed: say "check it's open".
   - Answers are text. Nothing is pinned from a chat: Jon pins in the app (Amendment 1-D6).

   The tool list in the first line gains `get_stay` and `find_listings`.
6. **No IDs cross**, as everywhere in M7. The no-UUID test covers the new tools' output.

### The work

1. `NYCNeighborhoods.center(named:)` and `WhatsOnProjection`'s public visibility function, with tests. What's on
   uses the function, with no change in behavior.
2. `WalkingTimeClient`, `near` resolution and the walking radius in `find_places`, with tests.
3. `get_stay` and `find_listings`, with tests.
4. The instructions. `docs/chat-access-setup.md` lists the two new tools.
5. Closeout.

### Tests

In `BrightLightsMCP`, against a snapshot from `BrightLightsChatSnapshot.write`, seeded with invented places at
known coordinates, an invented venue source, a stay with a booked listing on one day and pins on two, a kept
listing, a passed one and a missing one. Fixed `now`, a `placeSearch` that returns a fixed point, and a
`walkingTimes` that returns set minutes or `nil`:

- `near` resolves a place by exact name, a place by its sole contains match, a Neighborhood label, a venue by
  name (the search sees "<name> <area>"), and an address. Several contain matches is an error naming them, and
  no search result is the "Couldn't place" error.
- The radius drops a place beyond `within` × 90 m without asking for its time. A place timed over `within` is
  dropped. The rest sort by `walk_minutes`. A `nil` time returns the estimate with `walk_estimated` and the note.
  With 30 places in the radius, only 25 are timed, and the note says so.
- `find_places` without `near` returns what it does today: the existing tests pass unchanged.
- `get_stay`: `current`, `next` and a date each pick the right stay. With no input, it's the current stay
  during one and the next one between stays. The
  booked listing sits on its day with its venue and `HH:mm` time, and the pins sit on their days and in
  `undated`. With no stay, it says so without an error.
- `find_listings`: the default window is the current stay. The default shows the kept listing only, and
  `everything` adds the unreacted one. The passed and the missing never cross. A 63-day window is an error, and
  the 60 cap sets `total` and the note.
- No output of the new tools contains a UUID.

In `BrightLightsLibrary`: `center(named:)` for one invented square polygon and an unknown name, and the shared
visibility function against What's on's existing cases.

### Done when

- `scripts/check-drift.sh` passes and CI is green.
- Closeout (ADR-0005 D16), with a device gate whose check is § S4 device pass.

### S4 device pass

Jon, on the mini, after merge, with a stay that has a booked show:
1. `install-mcp-helper` in the bright-lights checkout.
2. In ChatGPT on the iPad: "Where should we eat before <the show> on <its day>?" The answer names the venue,
   gives walking minutes, and says which lists each place is on. Check two of the times in Apple Maps: each is
   within a few minutes. If the answer calls a time an estimate, MapKit didn't answer under `tunnel-client`, so
   tell the architect.
3. "What's unvisited within 10 minutes of <a place we have>?" Every place is to try, and none is further.
4. "What have we kept for our next stay?" The answer matches What's on.
5. Tell the architect whether the walking times and the list commentary felt right.

**Not in S4:** a `stage_plan` tool, transit times, and the grand tally (`open-questions.md`; `find_places`
returns list ranks and sizes, so the tally can join later without a new read).
