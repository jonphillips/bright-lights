# Effort — The calendar pickers list the calendars

**Status:** Ready · **Summary:** On Jon's iPhone and iPad, the "Booking calendar" sheet opens empty. Both pickers in
Settings' Calendar section ("Booking calendar" and "Read from") now hand their calendars to the sheet when they
present it, and the Calendar rows name the chosen calendar from launch. A UI test against an invented calendar
list must reproduce the bug first. No schema change.

**Implements:** a bug fix, no ADR. `BookingCalendarSettingsRow` came from M10 S4 (#120), and
`ReadCalendarSettingsRow` from M11 S2 (#154). Branch `effort/calendar-pickers`. One PR. Queued after
[faster-ui-tests](archive/faster-ui-tests.md).
**Model:** `BookingCalendarSettingsRow`, `ReadCalendarSettingsRow` and `BookingReminderCalendarChoices`
(`BrightLights/SettingsView.swift`), and the UI-test dependency setup in `BrightLights/BrightLightsApp.swift`.
`CalendarReader` is jon-platform's `CalendarKit`. Don't change it.

## Why

Jon, 2026-12-20: "On phone and iPad, the booking calendar list is empty." He confirmed it's the "Booking calendar"
sheet. No alert appears, and an empty writable list would have shown "No writable calendars are available.", so the
list was full when `enable()` ran and empty when the sheet drew it.

**The likely cause** (architect's reading, not yet reproduced): each row sets `calendars` and `isChoosingCalendar`
in the same update and presents with `.sheet(isPresented:)`, so the sheet's content can be built from the row's
earlier `calendars`, which is `[]` at first. The `.sheet` and `.alert` also sit on a `Group` inside a `List`
section, which applies them to each row in the group, so one binding gets two presenters. Separately,
`selectedCalendarName` reads `calendars`, which is empty until a picker opens, so a chosen calendar reads "Choose a
calendar" after every launch.

## Decisions pinned in this plan

### A — Reproduce it first

1. **An invented calendar reader for UI tests.** In `BrightLightsApp`'s DEBUG UI-test branch, the launch argument
   `-BrightLightsCalendarUITest` sets `$0.calendarReader` to a `CalendarReader` whose `requestFullAccess` and
   `hasFullAccess` return true, and whose `calendars` returns three invented calendars: "Invented Shared" and
   "Invented Home" (writable) and "Invented Holidays" (`allowsContentModifications: false`). Every other closure
   returns nothing, as `CalendarReader.testValue` does. A booking reconciliation against an invented ID must fail
   quietly, as it does today for a missing calendar. If it doesn't, say so in the PR.
2. **The UI test**, `testBookingCalendarPickerListsWritableCalendars`: launch seeded with the new argument →
   Settings → the errands-and-calendar pane → turn on Booking reminders → the "Booking calendar" sheet lists
   "Invented Home" and "Invented Shared", and not "Invented Holidays" → tap "Invented Shared" → the sheet closes and
   the Calendar row reads "Invented Shared". Relaunch with the same arguments → the row still reads "Invented
   Shared". Add the same shape for Read from, `testReadCalendarPickerListsCalendars`, where all three are listed.
   Each test goes in the class `faster-ui-tests` gives Settings tests.
3. **Commit the tests first and run them on the branch before the fix.** The PR body says whether each failed and
   how. If the booking test passes before the fix, the cause is something else: label the PR
   `question-for-architect` with what the test saw, and stop.

### B — The fix

4. **The sheet takes its calendars as its item.** Each row presents with `.sheet(item:)` over a small
   `Identifiable` value that holds the sorted list (booking: writable only, through
   `BookingReminderCalendarChoices.writable`). Both `enable()` and the Calendar row's button build that value
   instead of setting `calendars` and a flag. Remove `isChoosingCalendar`. Setting the item to nil dismisses.
5. **One presenter per row.** Move `.sheet` and `.alert` off the `Group` onto a single view inside it (the
   `Toggle`), so each binding has exactly one presenter.
6. **The row names its calendar from launch.** Each row loads its calendar list in `.task` when its `calendarID`
   isn't empty and the reader has full access, so `selectedCalendarName` works before any picker opens. A chosen
   calendar that's no longer listed reads "Choose a calendar", as today.
7. **Nothing else changes:** not the reminder-writing path, not `AppContainer.reconcileBookingCalendar`, and not
   `CalendarKit`.

## Tests

Decision 2's two UI tests, red before the fix (decision 3) and green after. Verification line 2 passes.

## Done when

The tests pass, verification lines 1 and 2 pass ([verification.md](../verification.md)), and closeout (ADR-0005
D16) appends the device gate below.

## Device gate (Jon)

**calendar-pickers:** (risk) TestFlight, iPhone and iPad. Settings → Errands and calendar → turn Booking reminders
off and on → the Booking calendar sheet lists your writable calendars → pick one → the row names it → quit and
reopen the app → the row still names it. Read from → its sheet lists your calendars.
