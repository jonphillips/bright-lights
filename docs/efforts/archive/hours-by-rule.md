# Effort — Hours by rule

**Status:** Ready · **Summary:** Hand-editing hours becomes a few rules, each one some days, a meal and the
times, instead of seven days of 24-hour text fields. Times show and are picked in the device's clock format
("5:30 PM"), everywhere hours appear. A rule can be just a meal ("Dinner, Tue–Sat") when the times aren't
known. No schema change: rules are only how the editor shows `WeeklyHours`.

**Implements:** [ADR-0017](../../decisions/0017-opening-hours.md) (the editor exists for corrections), and
jon-platform `swiftui-forms.md`. Branch `effort/hours-by-rule`.

## What Jon asked (2026-12-10)

"I don't want to have to do it in European time. I'd almost rather have to say breakfast/lunch/dinner than do the
math in my head. Also, would be nice to be able to copy one day and then paste onto other days. Or have a totally
different approach which is put in hours, meal, and days of the week to which that data applies. Maybe that?"

The rule approach covers copy and paste too: a rule already applies to as many days as you tick.

## The work

### A — Rules in, `WeeklyHours` out

**Decisions pinned:**
- **A rule is** a set of weekdays, an optional meal, and optional times (opens, closes). `PlaceHoursRule` and the
  conversion live in `BrightLightsPlaces`, beside `PlaceHoursEditorModel`, as pure functions.
- **From `WeeklyHours` to rules:** each distinct period (meal and interval together) becomes one rule, holding
  every day that has it. Rules are ordered by their first day, then opening time. Days with no periods are
  **Closed** or **Unknown**, as today.
- **From rules to `WeeklyHours`:** each ticked day gets the rule's period. A day covered by no rule takes its own
  Closed or Unknown. Periods within a day are sorted by opening time, with meal-only periods last.
- **Lossless:** any `WeeklyHours` → rules → `WeeklyHours` is equal, after that sort. A property-style test runs it
  over many generated schedules, including past-midnight closes and meal-only periods. This is a boundary where
  meaning could be lost quietly (jon-platform `semantic-fidelity.md`).
- **A day can be in two rules** (lunch and dinner on Tuesday). Two rules that overlap in time on the same day are
  allowed, as the stored model allows them, but show a caption: "Overlaps Lunch on Tue."

### B — The editor

**Decisions pinned:**
- **The form:** one section per rule, then **Add hours**, then **Other days**.
  - **A rule's section:** a row of seven weekday toggles (M T W T F S S, each one tappable). A **Meal** menu (None,
    Breakfast, Lunch, Dinner, Late Night). A **Times** toggle: off means "Dinner, times unknown"; on shows
    **Opens** and **Closes** as `DatePicker(displayedComponents: .hourAndMinute)` in 15-minute steps, which follow
    the device's 12- or 24-hour setting. Then **Remove**.
  - **Choosing a meal with Times on and no times yet** fills its usual window from `Meal.window` (Dinner, 5–10
    PM), which you then adjust. It never overwrites times you've set.
  - **A close earlier than the open runs past midnight.** The closes row says "next day", and it's stored with a
    close past 1440, as `OpenInterval` already does.
  - **Add hours** adds a rule with no days ticked. **Duplicate** in a rule's context menu adds a copy with no days
    ticked, which is "copy one day and paste onto others."
  - **Other days** lists each weekday in no rule, each with Closed or Unknown. A day you tick in a rule leaves it.
- **Save** is disabled while a rule has no days, or has Times on and a time missing. The caption says which.
- **Unchanged:** Save writes `source: .hand` as today, and **Read from website again** stays.

### C — Times in the device's format, everywhere

Today the detail, place rows, the hours summary and the refresh review all show `OpenInterval.display`, which is
24-hour.

**Decisions pinned:**
- **One formatter in `BrightLightsPlaces`,** `PlaceHoursText`, formats an interval for display with the locale's
  time style, so en-US reads "5:30–10 PM" and "11 AM–2:30 PM" (drop ":00", and say AM or PM once when both ends
  share it). Past-midnight closes wrap ("10 PM–2 AM").
- **It replaces `.display`** in `PlaceHoursDetailSection`, `PlaceHoursSummary` (the place rows' hours line), and
  `RefreshDiff`'s captions. OpeningHoursKit's `display` is a shared jon-platform package, so it stays as it is.
- **The detail's Hours section stays seven rows.** A grouped summary ("Tue–Sat · Dinner 5:30–10 PM") is a later
  call, after Jon has used this.

## Tests

- The lossless round trip (A), plus named cases: lunch and dinner on weekdays with brunch at weekends; a bar open
  till 2 AM; dinner with no times; every day unknown.
- `PlaceHoursText` in en_US and en_GB, with and without ":00", across noon and midnight.
- The editor model: ticking a day moves it out of Other days; choosing a meal fills times only when empty;
  Duplicate; Save's disabled reasons.

## Device pass

The completing PR adds this gate to `device-passes.md`:

`- **Hours by rule:** TestFlight, iPad. Open a place the mini found hours for → Edit hours → its rules group the
days, and the times read like "5:30 PM". Add a rule: tick Tue–Sat, choose Dinner → 5–10 PM fills in; change the
close to 1 AM → it says next day. Duplicate a rule and tick Sunday. Mark Monday Closed and save → the Hours
section reads the same in 12-hour time, and Places → Open → Monday with Dinner drops it. Edit a second place:
choose Lunch with Times off → saved as Lunch with no times.`

## Done when

- The round-trip tests pass, and the editor's model tests pass.
- The build is green through `quiet-run`, and SwiftLint is clean.
