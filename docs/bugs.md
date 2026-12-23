# Bugs

Open bugs found outside the slice that found them (jon-platform `docs/agent-collaboration.md` § Conventions).

## Open

- **list-map-first-frame:** A list's map (On several lists, or any list) can open with no pins: its first framing is narrower than the places, so places spread east to west sit just off both edges until a filter changes. See it on the iPad simulator with `-BrightLightsNavigationUITest -BrightLightsDossierUITest -BrightLightsSeveralListsUITest` → Lists → On several lists: the camera spans 0.0167° of longitude for places 0.02° apart, and 0.026° after Not yet → All (found in #226, 2026-12-22)
