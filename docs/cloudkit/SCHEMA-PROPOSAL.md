# CloudKit Development schema proposal

The full proposal starts from a fresh Development export captured on 2026-12-11; the schema already contains `tasteRecords` from its earlier import. `development-schema-proposal.diff` shows only the new `sources.capturePages` field and its SQLiteData modification-time field; `development-schema-proposed.ckdb` is the complete schema file to import after approval.

The earlier 2026-11-20 proposal added the checker lease fields, source checking fields, and initial listing, stay, reaction, and taste record types. Those fields are now present in the fresh Development export; this proposal changes only the capture pages column and its SQLiteData modification-time field.

The `tasteRecords` proposal passed `cktool validate-schema` against Development on 2026-11-20 and was imported into Development the same day, on Jon's approval. The capture pages addition passed `cktool validate-schema` against Development on 2026-12-11. Its import awaits Jon; no Production schema operation was run.
