# Effort — The store moves into an app group

**Status:** Ready · **Summary:** Before a share extension can write places, the store moves from the app's
Application Support into an app group, once, on launch: the store, its WAL files and the sync metadatabase, moved
rather than copied. A store in a shared container also needs Galavant's handling for iOS suspending the app, so
that controller is lifted into `CloudSyncKit` and adopted here. Nothing visible changes. No schema change.

**Implements:** [ADR-0016](../../decisions/0016-map-search-and-the-share-sheet.md) D4 and D5. jon-platform
`persistence-and-sync.md` § Capture into a shared container and § The Dev variant. Branch
`effort/app-group-store`, plus a jon-platform package PR first (`agent-collaboration.md` § Dispatches whose code
lands in jon-platform).

**Order of work:** A (the package PR in jon-platform), then Galavant's [adoption PR](https://github.com/jonphillips/galavant/pull/269),
then B and C in the Bright Lights app PR, opened after both predecessors merge.

## The work

### A — Lift the suspension controller into `CloudSyncKit` (jon-platform PR)

- The shape is `SEAM-LEDGER.md` § "Suspending a shared database around a running sync engine". Galavant's fix is
  in `GalavantLibrary/Sources/GalavantSchema/Database.swift` (`observesSuspensionNotifications`, the
  `syncStartGate`, and `repeatBootstrapSuspensionIfExpired`). The reasons are in Galavant's
  `docs/efforts/archive/launch-lock-suspension.md`. Stop the engine, then suspend. Resume, then start. Gate starts
  so a stop can't land in the middle of one (the ledger's "Patched SQLiteData" row, defect 4).
- Lift the controller and its pure plan into `CloudSyncKit`, with the plan's tests. Nothing in it names Galavant or
  Bright Lights.
- Update the ledger row: the trigger fired on 2026-12-05 (Bright Lights adopts it), and the package is the home.
  Galavant adopts it in its companion PR after A merges. The jon-platform PR title names this effort, and its body
  links this brief.

### B — The app group, and the move

- `project.yml`: the app gets an app group per configuration, `group.com.jonphillips.BrightLights` for Release and
  `group.com.jonphillips.BrightLights.dev` for Debug, through a `BRIGHT_LIGHTS_APP_GROUP` setting carried into
  `Info.plist`, as Galavant's `GalavantAppGroupID` is. Entitlements gain the group. Nothing else about identity
  changes. There's no Dev variant in this effort.
- `BrightLightsStorage` resolves the store URL in the group container and keeps today's file names
  (`BrightLights-Production.sqlite`, and `SQLiteData.db` for Debug).
- **The move**, before `bootstrapBrightLightsDatabase` opens anything:
  - A pure plan takes the old directory's and the group's file lists and returns what to do: **nothing** (the group
    has the store already, or there's no old store), **move** (the list of files), or **conflict** (both places
    have a store). The files to move are the store, its `-wal` and `-shm`, and the hidden metadatabase sibling
    (`.<store name without its extension>.metadata-<container>.sqlite`, e.g.
    `.BrightLights-Production.metadata-iCloud.com.jonphillips.BrightLights.sqlite`, and its own `-wal` and `-shm`).
  - **Move**, one file at a time with `FileManager.moveItem`. If any file fails, move the ones already moved back,
    open the old location, log it, and show it in Settings → Sync. The next launch tries again.
  - **Conflict** never deletes anything. Open the group's store, log it, and show it in Settings → Sync, so Jon can look.
- Both stores never stay in use. After a successful move, the old directory holds no store files.

### C — Adopt the controller

- `bootstrapBrightLightsDatabase` uses `CloudSyncKit`'s controller for a store in a shared container, the way
  Galavant's bootstrap does after A: observe suspension, and gate the engine's start.

## Tests

- The plan: no old store, already moved, a move with and without WAL files and metadatabase, a conflict.
- The move against real temporary directories: every file arrives, a failure halfway puts every file back, and the
  store opens and reads its rows from the new place.
- A's plan tests, in `CloudSyncKit`.
- Test data is invented: the repo is public.

## Not in this effort

- The share extension. It's the next effort, and it starts only after this one passes its device gate.
- A Dev variant (a second app on the same device).
- Any schema change.

## Done when

- A has merged in jon-platform, Galavant has adopted the package in its companion PR, and B and C are built on
  it.
- The tests above pass, the build is green through `quiet-run`, and SwiftLint is clean.
- No simulator driving and no screenshots. The move's real test is the device gate.

## Device gate (Jon)

On every device that runs Bright Lights, updating over the current build: Jon's iPad and iPhone and Wendy's phone
on TestFlight, and the Mac mini (its store moves too, into `~/Library/Group Containers`):
1. Open the app. Every place, list, stay and reaction is still there. Settings → Sync shows no error.
2. Change a place's standing on the iPad. It shows on the iPhone. Change it back on the iPhone. It shows on the iPad.
3. Leave the app in the background for an hour, then open it. It opens normally, with no crash since the update.
4. On the mini, after Bright Lights has opened once and `install-mcp-helper` has run, ask Claude or ChatGPT for a
   few places through Bright Lights' chat access. It answers, with no "would like to access data from other apps"
   prompt.
