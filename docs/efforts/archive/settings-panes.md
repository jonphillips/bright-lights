# Effort — Settings in panes, and the checker says what it's doing

**Status:** Ready · **Summary:** Settings is one long form of more than a dozen sections. On the Mac it doesn't scroll, so
everything below Chat access (the model key, the last manual pass's report) is out of reach. It becomes a short list of
panes, each a grouped form that scrolls, the same on every device. On the checking Mac, the Source checking pane shows
whether a pass is running and what the last one did, scheduled or manual, so Jon can tell whether the mini is checking.
No schema change.

**Implements:** [ADR-0001](../../decisions/0001-house-stack-and-targets.md) (one app on iPad, iPhone and Mac) and
jon-platform `docs/ios/ui-and-platforms.md` § A screen inside the app shell brings no navigation container of its own.
Branch `effort/settings-panes`. Queued after [mini-reads-calendar](mini-reads-calendar.md).
**Model:** `SettingsView` (`BrightLights/SettingsView.swift`) and `CheckerRuntime` (`BrightLights/CheckerRuntime.swift`).

## Why

What Jon saw on 2026-12-16, on the mini: Settings in the default macOS `.columns` form style, cut off at the window's
bottom with no scroll. He had pressed Check all now, which gives no sign that it's running. Its report is drawn in
"Last manual pass", below the fold. A scheduled pass leaves no report at all, and pressing Check all now during one
quietly does nothing (`CheckerRuntime.check` returns `[]` while `isChecking`).

## The work

### A — Panes

1. **The Settings root is a list of panes**, each a `NavigationLink` pushed on the shell's stack (no container of its
   own). In this order, with today's sections moved as they are:
   - **Sources and checking:** the Sources link with its flagged count, then Source checking (B).
   - **Household:** Sync, Household, People.
   - **Taste and labels:** Labels, Taste.
   - **Errands and calendar:** Errands, and Calendar on iOS.
   - **Model:** provider and key.
   - **Chat access.**
   - **About and debug:** About, Debug.
   Each row shows one line of state on the right where there is one: flagged sources, the sync status, the provider.
2. **Every pane is `Form` with `.formStyle(.grouped)`**, so it scrolls on the Mac as on iOS.
3. **⌘, on the Mac** opens Settings: a `CommandGroup(replacing: .appSettings)` item that selects the sidebar's
   Settings screen through the app router.

### B — The checker says what it's doing (macOS, this Mac the checker)

1. `CheckerRuntime` publishes its state to the view: `idle` or `checking(startedAt:trigger:)`, and the last finished
   pass (trigger, start, duration, sources checked, failures, model calls, rows written), whichever trigger ran it. An
   enum, not flags. In memory for this launch; the household-wide "Last household check" row stays as it is.
2. The pane shows "Checking now, started 10:52 AM (scheduled)" with a small progress indicator while a pass runs, and
   "Idle" otherwise. Check all now is disabled while a pass runs, so it never silently does nothing.
3. "Last manual pass" becomes "Last pass", for either trigger, with today's per-source rows.
4. Other devices keep today's two rows (Checking Mac, Last household check).

## Tests

- `CheckerRuntime`'s state, through its seam: a pass moves `idle` → `checking` → `idle` and records the last pass with
  its trigger. A second request during a pass is refused and the state says why (Check all now is disabled).
- A UI test on the iOS simulator: Settings → each pane opens, and Model's key field is reachable.

## Done when

The tests pass, `scripts/check-drift.sh` passes, and closeout (ADR-0005 D16) appends the device gate below.

## Device gate (Jon)

1. The mini → Settings: the panes list. Open each pane; the long ones scroll. ⌘, opens Settings.
2. The mini → Sources and checking → Check all now: "Checking now" shows and the button greys out. When it ends,
   Last pass shows the run.
3. iPad → Settings: the same panes, and Share household still works from Household.
