# Effort — The trip's pins say their day and their name

**Status:** Ready · **Summary:** On the trip's map, each pin shows its place's name beside it and its weekday (M, Tu,
W, Th, F, Sa, Su) inside its day's color, and each day chip starts with a dot in that day's color. No numbers, no
schema change.

**Implements:** [ADR-0008 Amendment 4](../../decisions/0008-the-stay-plan.md#amendment-4--pins-say-their-day-and-their-name-proposed-2026-12-21).
Branch `effort/trip-map-labels`. One PR. Queued ahead of [getting-home](../getting-home.md).
**Model:** `StayTripMap.Pin` and `StayTripMap.pins` (`BrightLightsPlaces/StayTripMap.swift`), `DayPalette`
(`BrightLights/DayPalette.swift`), and `StayPlanView.tripMap` and `dayChip` (`BrightLights/StayPlanView.swift`).

## Why

Jon, 2026-12-21: "color coded dots need names next to them … the colors are not enough. And the day capsules across
the top need to have their color dot so I can know which day is which." The amendment has the reasons, and why the
pins still carry no number.

## Decisions pinned in this plan

### A — The day code

1. **`StayTripMap.dayCode(for date: Date) -> String`**, pure: the weekday of `date` in New York as M, Tu, W, Th, F,
   Sa or Su.
2. **`StayTripMap.Pin` gains `dayCode: String?`**, set by `pins(plan:calendar:places:)` from the day's date for every
   pin with a `dayIndex`, and nil for the stay's no-day pins.

### B — The pins

3. **Names show.** The pins' `Annotation` uses `.annotationTitles(.automatic)` instead of `.hidden`, so MapKit draws
   each title beside its pin and drops titles that would collide. The apartment's annotation stays `.hidden`.
4. **The weekday sits inside the dot.** A pin with a `dayCode` draws it centered in the circle,
   `.system(size: 10, weight: .bold, design: .rounded)` in a 20-point circle, and 12 points in a 26-point circle when
   selected, with the white 2-point border as today. `.minimumScaleFactor(0.8)` and `.lineLimit(1)` keep "Su" and
   "Th" inside. A no-day pin stays an 18-point neutral dot with no text, growing to 24 when selected as today.
5. **Readable on every color.** `DayPalette.foreground(forDay:) -> Color` returns `.black` for the days colored
   `.yellow`, `.cyan`, `.green` and `.orange`, and `.white` for the rest. The code uses it.
6. **Accessibility:** a pin's label stays `pin.title`; its value is the full weekday ("Thursday"), so VoiceOver
   reads both and existing queries by title still match.

### C — The chips

7. **`dayChip`** gains `color: Color?`. A day chip passes `DayPalette.color(forDay: index + 1)`, and All passes nil.
   With a color, the chip's text is preceded by an 8-point filled circle in it, spacing 6. The dot is decorative
   (`.accessibilityHidden(true)`), so the chip's label is unchanged and `testTripMapDayChipScrollsTheList` still finds
   it. The dot follows the chip's `hasPins` opacity.

## Tests

- `StayTripMapTests`: `dayCode` gives M, Tu, W, Th, F, Sa and Su for seven consecutive New York dates, including a
  date that's already the next day in UTC (11 PM New York); `pins` sets `dayCode` on day pins and leaves it nil on a
  no-day pin.
- UI test in `StaysUITests`, on the next-stay seed in landscape: the trip map's pin for a seeded place exists with its
  title as label and its weekday as value, and the day chips keep their labels (the existing chip test passes
  unchanged).

## Done when

The tests pass, `scripts/verify` passes ([verification.md](../../verification.md)), and closeout (ADR-0005 D16) appends
the device gate below.

## Device gate (Jon)

**trip-map-labels:** (feel) TestFlight, iPad then iPhone, with places pinned to three or more days of the next stay.
While we're here → each pin shows its name beside it and its weekday inside → zoom out → overlapping names drop out
and the weekdays stay → each day chip starts with its color dot and All has none → tap a chip → its pins match its
dot. On the iPhone → the map button → the same. Tell the architect whether the weekdays read at a glance on every
color, and whether you still want a number per pin.
