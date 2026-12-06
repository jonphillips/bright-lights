# Next Up — Labels for a whole list

**Slices:** effort
**Briefs:** [docs/efforts/list-labels.md](efforts/list-labels.md)
**Done when:** per the brief
**Owed:** see [device-passes.md](device-passes.md)
**Notes:** From Jon, 2026-12-06: the Greenpoint list's places got no Neighborhood. This runs ahead of share-extension, which still waits on the app-group store's device gate, and M7 S3 follows that. Do A first: the bulk write takes the neighborhood lookup as a function, because `BrightLightsSchema` can't import `BrightLightsPlaces`. No schema change, so the architect merges on approve. This effort's completing PR sets this file back to "nothing dispatched", or to share-extension if its gate has passed.
