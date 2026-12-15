# Effort — One install for the Mac app and its chat helper

**Status:** Dispatched · **Summary:** `scripts/install-bright-lights` installs the Mac app and then the chat helper,
so a schema change can't leave one ahead of the other. The helper's two version-mismatch errors both name that one
command, and the "snapshot is behind" error no longer says that opening the app is enough. No schema change.

**Implements:** [ADR-0014](../../decisions/0014-chat-stages-places.md) (the helper reads the app's snapshot) and the
[Install on the Mac](mac-installer.md) effort's script. **Model:** the current `scripts/install-bright-lights`, and
`jon-platform/scripts/install-mcp-helper`.

## Why

On 2026-12-14, after M13 S1 merged, the chat helper on the mini was reinstalled and knew `Add crowd lists v20`.
`/Applications/BrightLights.app` was still the Dec 11 build (`fc542c2`), so the snapshot it kept writing stopped at
v19. Every tool failed the helper's migration check, including `get_vocabulary`. The error said "Open Bright Lights
on the mini," but the app was already open; it was just the old build.

The app and the helper share the schema. Any merge that registers a migration needs both reinstalled, and nothing
in a merge shows whether it registered one. One command that always does both removes that judgment call. The helper
build is incremental, so running it on every install costs little.

## The work

1. **`scripts/install-bright-lights` runs both installers, the app first.** It stays a thin wrapper:
   - Run `../jon-platform/scripts/install-mac-app "$@"` as today, but not with `exec`. If it fails, stop there and
     exit with its status; don't install the helper.
   - Then run `../jon-platform/scripts/install-mcp-helper` from the repo root, with no arguments, so it finds
     `BrightLightsMCP`, builds and installs `brightlights-mcp`, and restarts the `brightlights` tunnel.
   - Order matters: the reopened app writes a snapshot with the new migrations, and then the restarted helper
     reads it.
   - With `-n` (dry run), print the app plan and then one line saying it would next run `install-mcp-helper`, which
     builds `BrightLightsMCP` and restarts every tunnel that runs it. Build nothing. `check-drift.sh` already runs
     `-n`, and that must stay fast.
   - `-h` prints `install-mac-app`'s usage plus that same line about the helper.
   - If the app installs and the helper fails, exit non-zero with one line: the app is installed, the helper isn't,
     and to rerun `install-mcp-helper` from this checkout.
   - Add no flag for skipping the helper. Running `install-mcp-helper` alone still covers a change only to
     `BrightLightsMCP`.
2. **The helper's version-mismatch errors** (`checkMigrations` in `BrightLightsMCPServer.swift`):
   - Snapshot has a migration the helper doesn't know (the app is newer): "Bright Lights on the mini is newer than its
     chat helper. Run scripts/install-bright-lights in the bright-lights checkout on the mini."
   - Helper knows a migration the snapshot lacks (the app is older, or hasn't run since an update): "Bright Lights on
     the mini is older than its chat helper, or hasn't run since an update. Run scripts/install-bright-lights in the
     bright-lights checkout on the mini; it installs the app and reopens it."
   - Leave the missing-snapshot error as it is.
3. **Docs.** In `docs/chat-access-setup.md`, "After updating the checkout" says to run
   `scripts/install-bright-lights` (`--yes` over SSH), which installs the app and then the helper. Add that
   `install-mcp-helper` alone is enough for a change only to `BrightLightsMCP`. Both troubleshooting lines about a
   version mismatch name `scripts/install-bright-lights`. Add one sentence to `README.md`'s "Install on the Mac"
   saying the script also installs the chat helper.

## Tests

- `BrightLightsMCPTests`: the existing mismatch test (the `extraURL` / `missingURL` pair) asserts the new wording for
  both directions, and that both name `install-bright-lights`.
- `check-drift.sh` passes. Its `-n` run must not build the helper.

## Not in this effort

- jon-todo's after-merge line still says "run install-mcp-helper," which is what caused the miss above. Once this
  lands, the architect changes it in jon-platform to name the app's own installer when the repo has one.
- Moving "install the helper too" into `install-mac-app` as a config key. Bright Lights is the only app with both a
  Mac app and a helper; add a `SEAM-LEDGER.md` row if a second one appears.

## Done when

`scripts/check-drift.sh` passes; closeout (ADR-0005 D16), appending the device gate below.

## Device gate (Jon)

On the mini, from a clean `main`, run `scripts/install-bright-lights --yes`. The app summary passes, then the helper
installs and the `brightlights` tunnel reports ready. Settings → About shows the merge commit. In ChatGPT,
`get_vocabulary` returns the labels.
