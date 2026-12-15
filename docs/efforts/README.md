# Efforts

Briefs for work outside a milestone's slices (jon-platform ADR-0005 D4), handed to the executor through
[NEXT_UP.md](../NEXT_UP.md). A brief is a dispatch document: the reasons live in the ADR it implements.

**The root holds only live briefs** (ADR-0005 D10). A live brief's header opens with `Status:` **Designed**,
**Ready**, **Dispatched** or **Blocked**, then a one-line `Summary:`. Finished briefs move to [archive/](archive/)
with `jon-platform/scripts/archive-brief`. **The table's row order is the queue** (D12).

| Brief | Implements | Status |
| --- | --- | --- |
| [One install for the Mac app and its chat helper](one-install.md) | ADR-0014 | Dispatched |
| [Chat sets match in the background](background-matching.md) | ADR-0014 | Ready |
| [A list's every entry and full text, and its page from its header](list-text-and-link.md) | ADR-0011, ADR-0004 | Ready, after background-matching |
| [The place's dossier over the map](places-dossier.md) | ADR-0007 | Ready, after list-text-and-link |
