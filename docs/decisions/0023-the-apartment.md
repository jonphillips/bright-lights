# ADR-0023: The apartment

*Status: proposed — 2026-12-20. Summary: The household stores where the apartment is: an address line and a
coordinate, chosen from Apple Maps in Settings → Household, synced so Wendy has it too. A house pin marks it on the
Places map and the trip's map, which frames it with the stay's pins. **Near the apartment** filters places by
distance from it, on any device and with no location permission. The address never goes into the repo, a model or
the chat tools.*

## Context

Jon, 2026-12-20: "Adding the apartment location would be fun." It was an open question from ADR-0008 Amendment 3
D4: the trip's map had nothing to anchor it, and "getting home" (PRODUCT, Later) has no origin. The candidates were a
household setting or a place marked as home.

What already exists:

- `PlaceNearness` (ADR-0021) filters and sorts places by distance from any coordinate. Near me feeds it the
  device's position.
- `MapPlacePicker` searches Apple Maps in the New York region and returns a `MapPlace` with a name, an address and a
  coordinate.
- `Household` is the shared root (ADR-0009). It already carries household-wide settings (`checkerDeviceID`,
  `registryVersion`), and Wendy reads it through the share.
- The repo is public, so an address can't be a fixture, a seed or an example in a doc.

## Decision

1. **The apartment is a household fact, not a place.** Three nullable columns on `households`: `homeAddress`
   (TEXT, the address line as Apple Maps gives it), `homeLatitude` and `homeLongitude` (REAL). All three are set or
   all three are nil. They sync with the household, so both of us have them and either can change them.
   - **Not a place:** a place is somewhere to go. It would show in Places, lists, lenses, the check sheet and the
     chat, and each would need to leave it out.
   - **Not device-local:** Wendy plans on her own phone, and her map should have it too.
2. **Set in Settings → Household → The apartment.** **Choose…** opens `MapPlacePicker`. Picking a result stores
   its address line and coordinate. The row shows the address, with **Change…** and **Remove**. Unset, it reads
   "Not set".
3. **A house pin on the maps.** The Places map and the trip's map (ADR-0008 Amendment 3 D4) show a house marker at
   the apartment. It isn't a place: it doesn't open a dossier, isn't selectable and isn't in any list. The trip's map
   frames the apartment with the stay's pins. The Places map shows it but doesn't frame on it.
4. **Near the apartment.** A Places filter beside Near me, with the same radii (¼, ½ and 1 mile), that keeps places
   within the radius of the apartment, nearest first, with distances. It works on every platform and needs no
   location permission. Near me and Near the apartment are one choice: turning one on turns the other off. Like Near
   me, it starts off and isn't saved in a lens. With no apartment set, the chip isn't shown.
5. **The address stays out of the repo, the models and the chat.** No fixture, seed or doc holds a real address. The
   tests invent one. No model prompt carries it, and no chat tool returns it.

## Consequences

- One migration and three CloudKit fields on `households`, which need an import to Development and Jon's deploy to
  Production before a build that writes them ships (jon-platform `persistence-and-sync.md` § Adding a synced table or
  column).
- Getting home now has an origin. Walking times from the apartment, and the chat's `near` taking "the apartment",
  are later choices, in `open-questions.md`.
- Two devices that set the apartment offline converge the household way: the later edit wins, per column. Setting
  all three columns in one write keeps a mixed result unlikely, and a read treats a partial set as unset.
