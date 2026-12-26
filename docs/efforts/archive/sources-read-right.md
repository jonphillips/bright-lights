# Effort — Sources read right

Status: Ready
Summary: Three source bugs: a show that ends after midnight reads as a two-day run, event titles keep HTML codes such as `&amp;`, and a device on an older build can undo a newer build's source list at launch. No schema change, and no listing loses its reaction.

Takes `docs/bugs.md` **late-show-run**, **event-entities** and **old-build-registry**. The failing tests are in the
[2026-12-24 bug hunt](../../reviews/2026-12-24-bug-hunt.md): `HuntLateShowTests`, and
`anOlderBuildThatLaunchesBeforeFetchingDoesNotRetireANewerBuildsSource`. Move each into the suite for its type and see it
fail first.

**Implements:** [ADR-0004 Amendment 1](../../decisions/0004-one-extraction-engine.md) item 5 and
[ADR-0009](../../decisions/0009-production-and-wendy.md) point 5, both amended 2026-12-25. One dispatch, one PR. Every fixture is
invented.

- [ ] Dispatch 1 — D1 to D4

## Decisions

1. **late-show-run.** In `ExtractionEngine.listing(from:)`, an end on a later New York day is still one performance when
   the start and the end both print a clock time and the end is less than 12 hours after the start. A date-only end always
   makes a run: "ends 2027-01-10" means a second day, though it parses as midnight.
2. **event-entities.** The same function decodes entities in the title, performers and room, through
   `ExtractionEngine.decodeEntities`. URLs and dates aren't touched.
3. **Neither fix changes a stable key.** An event with no URL or `@id` is keyed on a hash of its title, room and time. Hash
   those exactly as they are today: the undecoded text, and the opening and closing dates of what used to be a run. With a
   new key the old listing goes missing with Jon's reaction on it, and a second one arrives unscreened.
4. **old-build-registry.** At launch, a device that is going to sync leaves the registry alone unless its household has no
   `registryVersion` yet. `reconcileHouseholdAndSync` already writes it after the first fetch, when the stored version is
   the real one. "Going to sync" is `BrightLightsSyncPolicy.isEnabled` and `syncEngineAvailable`. Without sync (Debug
   without the opt-in, previews, UI tests) launch writes the registry as it does now. Put the choice in a function beside
   `syncFromRegistry` that takes it as an argument, so a test can call it.
   **What this costs:** a device signed out of iCloud keeps its last source list until it signs in, and after an update
   new sources appear when the first sync ends rather than at launch.

## Tests

The hunt's three tests for these labels. In the registry one, the launch call becomes the new function with sync on, and the
stored version is still 1.5 after it. Plus:

- Times: 22:30 to 00:30 is a performance; Friday 20:00 to Saturday 22:00 is a run; a timed start with a date-only end the
  next day is a run; an end exactly 12 hours later is a run.
- Keys: for an event with no URL, the key equals today's, for an encoded title and for a late show. Write the expected
  keys down from `main` before changing the code.
- Reconciling a stored run that now reads as a performance keeps its row and its reaction, and clears `closesAt`.
- Registry: a new household is seeded at launch with sync on; with sync off, launch updates the registry.

**Done when:** the tests pass, `scripts/verify` is green, and closeout (ADR-0005 D16).

**Device pass:** none.
