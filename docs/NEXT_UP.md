# Next Up — M6 · S2b: List photos

**Slices:** M6 · S2b
**Briefs:** [docs/milestones/M6-pictures-and-labels.md § S2b](milestones/M6-pictures-and-labels.md#s2b--list-photos)
**Done when:** per the brief
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** A list's places get the list's own photos: at import for entries new to the list, and through **Add list photos** for lists imported before pictures existed. Every write goes through S2a's `addIfNone` with source `list`, one photo at a time after the import, with `robots.txt` read once per host per run and a pause between requests. No schema change, so the architect merges. Every list's text, URL and image in tests is invented: the repo is public.
