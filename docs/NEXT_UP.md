# Next Up — M7 · S1: The helper and its reads

**Slices:** M7 · S1
**Briefs:** [docs/milestones/M7-chat-staging.md § S1](milestones/M7-chat-staging.md#s1--the-helper-and-its-reads)
**Done when:** per the brief
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** M7's first slice. A new top-level `BrightLightsMCP` package (executable `brightlights-mcp`, Galavant's `GalavantMCP` shape) opens the Mac app's store read-only and answers three read tools: `get_vocabulary`, `find_places` and `list_lists`. Every rule comes from `BrightLightsPlaces`; the helper only formats. No IDs cross, and a store with migrations the helper doesn't know is an error, never a guess. Read § What's settled for all of M7 first. No schema change, so the architect merges. Every place and list text in tests is invented: the repo is public.
