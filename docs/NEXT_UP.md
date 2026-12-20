# Next Up — The app tests run

**Slices:** effort `app-tests-run`
**Briefs:** [docs/efforts/app-tests-run.md](efforts/app-tests-run.md), [docs/verification.md](verification.md)
**Done when:** per the brief
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** `scripts/check-drift.sh`, plus the app and UI-test fixes for the eight tests that are red on `main`
(the brief's decision 5). A test changes only where a merged brief changed what it checks; otherwise the app does.
