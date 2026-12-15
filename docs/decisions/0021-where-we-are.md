# ADR-0021: Where we are — the blue dot and Near me

*Status: proposed — 2026-12-15. Summary: The Places map shows where the device is, and a **Near me** filter keeps
the places within half a mile (or a quarter, or a mile), nearest first. Location follows Galavant's ADR-0046 whole:
when-in-use only, asked for on first use, never stored or synced, and silent when denied. It's also never sent to a
model or the chat tools. Near me is off at launch and never saved in a lens. iPhone and iPad only.*

## Context

Jon, 2026-12-15: "On the Places map, I need a blue dot of where my location is, and then perhaps a near me filter
that shows me places within, let's say, half a mile."

Bright Lights has no location capability: no usage string, no `CLLocationUpdate`, no `UserAnnotation`. Galavant
added its first in ADR-0046 and holds the pattern: a `LocationClient` dependency (`Galavant/LocationClient.swift`)
and a view-scoped `DeviceLocationModel` (`Galavant/DeviceLocationModel.swift`) with four states: offered, asking,
tracking and withheld.

A stay is in New York. At home, every place is hundreds of miles away, so Near me can only be useful during a stay.

## Decision

1. **Galavant's ADR-0046 holds here.**
   - **When-in-use only.** Location is read through `CLLocationUpdate.liveUpdates()`, and nothing runs in the
     background.
   - **Asked for on use.** The prompt comes from the first tap on the map's location button or the Near me filter,
     never at launch.
   - **Never persisted and never synced.** The device's position lives in the Places screen's state while the
     screen is up. It's never a column, a row or a stored setting.
   - **Denied or restricted means nothing is shown.** There's no blue dot, no button, no Near me filter and no
     message.
2. **Location never leaves the device.** It's never put into a model prompt, a chat tool's answer (ADR-0014) or
   anything sent to the mini.
3. **The blue dot.** With location allowed, the Places map draws the device's position. Before the first ask, the
   map controls hold Bright Lights' own location button, and tapping it asks. Once allowed, it's the system's
   `MapUserLocationButton`.
4. **Near me is a filter.** It keeps places whose straight-line distance from the device is within the chosen
   radius: **¼ mi, ½ mi** (the default, Jon's number) or **1 mi**. It combines with the other filters. While it's on,
   each standing group sorts nearest first, each row shows its distance, and the map frames the device with the places found.
5. **Near me isn't saved.** It's off at launch and is never part of a lens's query (ADR-0015). A saved "near me"
   would show nothing at home and would put a position into a stored setting.
6. **iPhone and iPad only.** The Mac app shows neither the dot nor the filter. A desktop's position says nothing
   about a stay, and the Mac's sandbox would need a location entitlement.

## Considered and rejected

- **Walking distance from Apple Maps directions.** It takes a request per place, so the filter would be slow, and
  within half a mile the straight line is close enough.
- **Remembering Near me between launches.** At home it would open on an empty list.
- **Near me on the Lists screen and in lenses.** Jon asked for the Places map. The filter's logic sits in the
  library, so either can adopt it later.
- **Lifting Galavant's location client into a package now.** Bright Lights becomes its second user, and the seam is
  recorded in jon-platform's `SEAM-LEDGER.md`. It's two small files, and a lift waits for the ledger's trigger.

## Consequences

- **A usage string in `project.yml`** for the iOS target: "Bright Lights shows where you are on the Places map and
  finds places near you. Your location stays on this device." Wendy reads it the first time she taps.
- **Two files copied from Galavant,** adapted to Bright Lights. They're mined, not imported (AGENTS.md).
