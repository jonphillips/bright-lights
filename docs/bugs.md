# Bugs

Open bugs, one line each, until a fix or a brief takes them (jon-platform `docs/agent-collaboration.md` § Conventions, "A found bug has one home").

## Open

- **source-merge-loses-reactions:** When one device merges two copies of a registry source, or two unshared households, the other devices lose the reactions or visits under them. The cause is SQLiteData's order, deletions first, which jon-platform's `sync-updates-first` fixes. Its Bright Lights PR brings the tests `convergingADuplicateSourceKeepsReactionsOnTheOtherDevices` and `mergingTwoPrivateHouseholdsKeepsVisits…`, then deletes this line. The lost start and capture pages are in the brief [kinds-facts-and-sources](efforts/archive/kinds-facts-and-sources.md) · [2026-12-24 bug hunt](reviews/2026-12-24-bug-hunt.md) (found in the 2026-12-24 hunt)
