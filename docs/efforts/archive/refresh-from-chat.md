# Effort — Refresh from chat

Status: Ready
Summary: A chat gets a place refresh right on its first call and never gets the same batch twice, then says what it looked for, so a place refreshed for hours alone still comes back for its status and booking. Two slices: the typed tool and the queue's waiting places, then a looked-up date per field, a note for Jon, and "nothing found" shown apart from "confirmed". No schema change.

**Implements:** [ADR-0018 Amendment 1](../../decisions/0018-chat-refreshes-places.md#amendment-1--the-tool-says-its-own-format-and-a-refresh-says-what-it-looked-for-2026-12-23).
Read the amendment, and D2 to D8 above it.

- [ ] **S1** — Right the first time
- [x] **S2** — What was looked for

Each slice is one dispatch and one PR, in this order. S1's PR sets `NEXT_UP.md` to S2. Every fixture is invented.

## S1 — Right the first time

**Model:** `BLRefreshContract.swift`, `PlaceRefreshQueue.swift`, and in `BrightLightsMCPServer.swift` the two refresh
tools, `placesToRefresh`, `removeRecentReplacement` and `instructions`.

1. **Typed arguments.** `stage_place_updates` takes `places`, an array of 1–25 objects, and no longer takes `text`. The
   schema gives every `BLRefreshContract.Place` field its type, required keys, allowed values and limits, with a
   `description` on each. `booking.rule` is one flat object: `kind` as an enum, the other keys optional, each saying which
   kinds need it. The descriptions carry the rules:
   - tool: "Stage what you found for places from places_to_refresh. Jon reviews it in the app, so call it without
     asking first. Leave out a field to change nothing; nothing can be cleared."
   - `hours.lines`: days, then 24-hour ranges or closed. "Tu-Th 17:30-22:00", "Fr 12:00-15:00, 17:30-23:00",
     "Mo closed", "Sa 18:00-02:00" past midnight. A day can appear on more than one line. Leave out a day the page
     doesn't give.
   - `hours.quote`: copy every hours line the page prints, not only the first.
   - the rest of the BL-REFRESH paragraph in `instructions`, each rule on the field it governs.
2. **The file is unchanged:** `BL-REFRESH v1`, then `{"places": …}` from the arguments. Build it with an encoder, never by
   joining strings.
3. **All problems at once.** `BLRefreshContract.decode` collects every problem and throws one `ContractError` with a line
   for each: "place k3f9a2c1: hours line 2, …". Decode place by place and field by field, so one bad field doesn't hide
   the next. The helper adds unknown refs and name mismatches to the same list. Any problem stages nothing. The app's
   reader and Paste use the same decoder.
4. **Ignored fields.** The helper compares the keys it was sent with the schema's, at every level, and returns the
   extras as `ignored: ["k3f9a2c1: address"]`. They don't stop staging. The app's decoder keeps ignoring unknown keys
   silently, because an accepted file carries its undo record as one.
5. **Hours quotes up to 600 characters.** Other quotes stay at 300.
6. **Waiting places aren't due.** `placesToRefresh` reads the `blrefresh` files in the inbox (not `Processed/`), and
   `PlaceRefreshQueue.due` takes the waiting refs and leaves them out, whatever their tier. The result gains `waiting`, the
   number of places. A file that can't be read is skipped, and a missing inbox means none are waiting.
7. **Staging again.** After a set is staged, remove a waiting `blrefresh` file from the last hour (`replacementWindow`)
   when every place in it is in the new set. The result says so. Sets that only overlap both stay.
8. **Closed for good is never due,** in any tier.
9. **Instructions.** Delete the BL-REFRESH example and its paragraph. Keep: call `places_to_refresh`, look each place up,
   stage without asking, then offer the next batch; and if staging fails, print a line `BL-REFRESH v1` and then the
   same JSON. Remove "ask Jon before calling" from this tool only. The first 512 characters still name every tool.

**Tests.**
- Contract: a set with four problems in two places reports all four; every existing single-problem message still reads the
  same; a 600-character hours quote passes and 601 fails.
- Through the server: typed arguments stage one file that decodes to the same places; `null` for an optional field reads
  as absent; an unknown key is listed as ignored and the set is staged; an unknown ref and a bad hours line come back
  together and nothing is staged.
- Hours lines: split service on two lines and on one, different closing times by day, past midnight, a week with
  only some days.
- Schema: its property names match the contract's coding keys at each level, so neither can gain a field alone.
- Queue: a waiting place is left out, even when pinned; `waiting` counts it; it returns once the file is gone; a
  closed place is left out.
- Staging the same set twice leaves one file; a set covering one of two places leaves both files.

**Done when:** the tests pass, `scripts/verify` is green, and closeout (ADR-0005 D16).

**Device pass:** Install the TestFlight build on the iPad first, then on the mini `scripts/install-bright-lights --yes`.
In ChatGPT, open the Bright Lights plugin and tap **Refresh** so it reads the new tool. In a new chat:
1. "Refresh some places." It stages on its first try, with no format error and no question beyond ChatGPT's own prompt.
2. "Next batch", before you review anything: ten different places.
3. Tell the architect if any call failed, with its error.

## S2 — What was looked for

**Model:** `PlaceDossier` in `PlaceFacts.swift`, `PlaceMergeOperations.swift`, `PlaceRefreshOperations`,
`PlaceRefreshQueue`, `RefreshDiff`, `PlaceRefreshReviewModel`, `RefreshReviewView`, and the two refresh tools.

1. **`PlaceDossier.lookedUp`,** a date for each `RefreshField`: `status`, `hours`, `website`, `price`, `known_for`,
   `ratings`, `menu`, `booking`. The dossier stays version 1. **Decode it as optional:** a dossier written before
   today has no such key, and a required one would fail to decode, read as empty and lose the place's facts on the next
   write. `isEmpty` counts it.
2. **Merging places.** `PlaceMergeOperations` keeps the copy's dossier only when the kept one is empty. A kept dossier
   holding nothing but looked-up dates counts as empty there.
3. **The contract** gains `not_found`, a list of `RefreshField` names, and `note`, at most 300 characters. A field both
   found and in `not_found` is a problem. A place needs a finding, a `not_found` or a `note`. The tool's schema drops
   `nothing_found`. When a place has no findings, the helper writes `nothing_found: true` into the file as well, so an
   older build can read it. The decoder reads `nothing_found` as every field not found only when the place has neither
   `not_found` nor `note`.
4. **Accept** sets `lookedUp` to now for each field with a finding, whether its line was on, off or unchanged, and for each
   in `not_found`. It sets nothing for the rest, or for a place with only a note. `refreshedAt` is written as today.
   **Undo** restores each date that still holds what the refresh wrote.
5. **When a field was last looked up** is the later of `lookedUp` and its value's own date (`hoursReadAt`, the source's
   date, `foundAt`). Walk-in only has no date of its own, so it uses `refreshedAt`.
6. **The queue.** A place is due when its status, hours or booking was never looked up, or not in the last 60 days. Booking
   counts only for food and drink. Changes to the order in D2:
   - a place pinned to an upcoming stay with no rule comes first only if booking wasn't looked up in the last 14 days;
   - a place marked Try for a table comes next until booking has been looked up since the switch went on, where today any
     refresh ends it.
   The other tiers don't change.
7. **`places_to_refresh`** gives each place `why`, one of "pinned to <stay>, no booking rule", "trying for a table",
   "never refreshed" and "last looked up <date>", and `look_for`, the fields of all eight that are due.
8. **`stage_place_updates`** returns `unanswered`: each place's `look_for` fields it neither found nor listed, as
   "k3f9a2c1: booking, price". The set is staged anyway, and those fields stay due.
9. **The review.** `PlaceDiff.confirmed` becomes an outcome: changed, confirmed or nothing found.
   - A place's note shows under its name. A place with a note and no lines gets a **Notes** section after Flags.
   - "9 places confirmed, nothing new" and "3 places, nothing found" are separate folded rows, and the summary line counts
     both.
   - With no lines on, the button reads "Mark 12 looked up".

**Tests.**
- Dossier: one saved before this slice decodes with its facts whole; one with only dates round-trips; the merge case in 2.
- Contract: `not_found` alone, `note` alone, a field in both, an unknown field name, an old file with only
  `nothing_found`, and `nothing_found` beside a note, which marks no field looked up.
- Accept and Undo: dates for a line on, a line off, an unchanged value and a `not_found`; none for a field not mentioned.
- Queue: refreshed for hours only, and still due for status and booking; everything not found, and due again on day 60; a
  pinned place on days 13 and 14; Try for a table after an hours-only refresh; a museum isn't due for booking.
- Review model: a note with no lines, confirmed beside nothing found, the button's words.
- Through the server: `why`, `look_for` and `unanswered`.

**Done when:** the tests pass, `scripts/verify` is green, and closeout (ADR-0005 D16).

**Device pass:** Update the iPad, then the mini, then tap **Refresh** on the plugin, as in S1. In ChatGPT: "Refresh ten
places, with their booking rules."
1. The review has status and booking lines as well as hours, or says nothing was found.
2. Places with nothing found aren't called confirmed, and any note reads clearly.
3. Accept, wait a few minutes, and ask for the next batch: none of the ten come back unless ChatGPT skipped a field.
4. Tell the architect how long ten places took to review.
