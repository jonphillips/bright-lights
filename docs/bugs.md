# Bugs

Open bugs, one line each, until a fix or a brief takes them (jon-platform `docs/agent-collaboration.md` § Conventions, "A found bug has one home").

## Open

- **source-merge-loses-reactions:** When two devices each add the same registry source and one merges them, the other devices lose the reactions under it. Same cause as jon-platform `docs/bugs.md`, **sync-deletes-first**; `Household.repoint` has the same shape for visits. `SourceRegistry.converge` also drops the duplicate's start and capture pages. Giving registry sources an ID derived from household and registry ID prevents new duplicates. Tests `convergingADuplicateSource…` (2), `mergingTwoPrivateHouseholdsKeepsVisitsOnTheOtherDevices` · [2026-12-24 bug hunt](reviews/2026-12-24-bug-hunt.md) (found in the 2026-12-24 hunt)
- **chat-kind-repair:** Places a chat import created between 2026-12-07 (#116) and #240 are still stored as Other, so they stay out of the Food filter, their hours are never read, and Try for a table isn't offered. #240 fixes only new imports. A repair would look up each Other place's `mapItemIdentifier` in Apple Maps and map its category. Nothing on a place says a chat added it, and an Other chosen by hand looks the same, so it should list what it would change for Jon to confirm (found in #240, 2026-12-24)
