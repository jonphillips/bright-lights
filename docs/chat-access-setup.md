# Bright Lights Chat Access setup

Bright Lights Chat Access lets a chat read Jon and Wendy's places, lists, stays and listings, and stage places for review.
The helper runs on the always-on Mac mini and reads a read-only snapshot that the Mac app writes from its local
database. Bright Lights must be running on the mini for the snapshot to stay current. Tunnel setup follows
[jon-platform's MCP access guide](../../jon-platform/docs/ios/mcp-access.md).

## First-time setup

For an SSH install of the Mac app, run `scripts/install-bright-lights --yes` from this checkout. Without `--yes`,
the installer asks in the terminal before quitting a running app.

1. **Install the helper** from this checkout on the mini:

   ```sh
   install-mcp-helper
   ```

   The installer builds `BrightLightsMCP` and installs `~/.local/bin/brightlights-mcp`.
2. **Create the tunnel** at platform.openai.com → Settings → Organization → Tunnels. Name it `brightlights`, link it
   to the Platform organization and ChatGPT account, then copy the tunnel ID.
3. **Create and start the tunnel profile** (Bright Lights uses health port 8083):

   ```sh
   ~/code/jon-platform/scripts/mcp-tunnel init brightlights tunnel_XXXX ~/.local/bin/brightlights-mcp --health-port 8083
   ~/code/jon-platform/scripts/mcp-tunnel install-agent brightlights
   ~/code/jon-platform/scripts/mcp-tunnel status brightlights
   ```

   Status should show live and ready. If no other app tunnel has stored the shared runtime key, follow the key setup
   in the MCP access guide first.
4. **Add the MCP server in ChatGPT.** Add a custom server named Bright Lights, choose Connection **Tunnel**, select
   `brightlights`, and choose No authentication. Refresh its tools; it should list `get_vocabulary`, `find_places`,
   `list_lists`, `get_stay`, `find_listings`, and `stage_places`. On the first staging call, macOS asks you to grant the tunnel helper Files and
   Folders access to Bright Lights' iCloud Drive inbox. Approve that prompt so staged sets can be written.
5. **Try a read.** Ask “What labels do we use in Bright Lights?” or “Which places in Williamsburg haven't we been
   to?” The tools read the Production snapshot. A Debug helper uses the Development snapshot via `--development`.

After updating the checkout, run `scripts/install-bright-lights` (add `--yes` over SSH). It installs the app, then
rebuilds the helper and restarts any tunnel profile that runs it. For a change only to `BrightLightsMCP`, run
`install-mcp-helper` from this checkout instead.

## Troubleshooting

- If a tool says the snapshot is missing, open Bright Lights on the mini. Check Settings → Chat access for its last
  write or failure.
- If a tool says Bright Lights is newer than its chat helper, run `scripts/install-bright-lights` from this checkout
  on the mini. Over SSH, add `--yes`.
- If a tool says Bright Lights is older than its helper or hasn't run since an update, run
  `scripts/install-bright-lights` from this checkout on the mini. Over SSH, add `--yes`.
- If no household is available, open Bright Lights on the mini and let CloudKit sync complete.
- If `status` reports no health port, run the `mcp-tunnel init` command above.
