# NYC neighborhood boundaries

`nyc-neighborhoods.json` contains simplified residential Neighborhood Tabulation Areas from the NYC Department of City Planning's [2020 Neighborhood Tabulation Areas dataset](https://data.cityofnewyork.us/City-Government/2020-Neighborhood-Tabulation-Areas-NTAs-/9nt8-h7nd). Non-residential areas are excluded using the dataset's `NTAType` field. The boundaries are simplified in the download script to about 10 m in NYC.

Downloaded 2026-12-04. The source URL and date are also recorded in the JSON resource.

Regenerate with `scripts/nyc-neighborhoods`.
