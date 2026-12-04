# Next Up — M6 · S3: Facets and labels

**Slices:** M6 · S3
**Briefs:** [docs/milestones/M6-pictures-and-labels.md § S3](milestones/M6-pictures-and-labels.md#s3--facets-and-labels)
**Done when:** per the brief
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** Places get labels, in a facet or loose, with Neighborhood and Cuisine seeded. `PlaceLabelOperations` is the only writer, and `PlaceVocabulary` the one read that S4 and M7 will use. No unique indexes are possible under CloudKit, so derived IDs, a dedup-on-read survivor rule and a launch `converge` pass keep one label per name. Adds three synced tables: the architect runs the CloudKit steps at review, and Jon merges. Every name in tests is invented: the repo is public.
