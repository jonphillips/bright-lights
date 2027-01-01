# Effort — Booking reminders go on My New York calendar

Status: Ready
Summary: Reminders to book a restaurant go on your My New York calendar instead of one you share with Wendy. Booking reminders follows that setting, moves the reminders it already made, and stops asking for a calendar of its own. Add to Calendar on a Possible Bookings row starts on that calendar too. With no My New York calendar, both work as they do today. Nothing synced changes.

**Implements:** [ADR-0018](../../decisions/0018-chat-refreshes-places.md) D11 and [ADR-0025](../../decisions/0025-try-for-a-table.md) Amendment 1 D3, as amended 2027-01-01.

- [ ] One dispatch, one PR.

## 1. Which calendar

- One rule, in one tested function beside `BookingReminderCalendarChoices`: My New York calendar (`brightLightsMyNewYorkCalendar`) when it's chosen and can be written to, else the booking calendar
  (`brightLightsBookingCalendar`).
- `brightLightsBookingCalendar` still says whether Booking reminders is on: empty is off. Choosing My New York calendar never turns reminders on.
- `reconcileBookingCalendar` uses the rule, and `BookingReconciliationKey` holds its answer, so changing either setting reconciles. `AppEventPlan` already updates an event whose calendar changed, so reminders still
  ahead move and aren't made twice. Ones already passed stay where they are.

## 2. Settings → Errands and calendar

- With a writable My New York calendar, turning on Booking reminders asks for nothing: it stores that calendar's ID and is on. Its Calendar row names that calendar as plain text, not a button.
- Without one, the toggle, picker and row are as they are now.

## 3. Add to Calendar

`BookingEventEditor` takes a calendar ID and sets the event's calendar from its own `EKEventStore`, when that calendar exists and can be written to. `WhatsOnScreen` passes My New York calendar. Otherwise the editor opens on the
system's default, as now. Jon can still change it before tapping Add.

## Tests

- **App unit,** in `BookingReminderCalendarChoicesTests`: My New York wins over the booking calendar; a read-only or missing one falls back; reminders off stays off with My New York chosen.
- **UI,** in `SettingsUITests`: with Invented Home as My New York calendar, turning on Booking reminders opens no picker and the row names Invented Home. Turn both off at the end, since they outlive the test.
  `testBookingCalendarPickerListsWritableCalendars` covers the case without one and must pass unchanged.

## Done when

Those pass, `scripts/verify` is green, and closeout has run.

**Device pass:** (risk) TestFlight, your iPhone, with Booking reminders on and a My New York calendar chosen. Open the app → in Calendar, the Book events still ahead are on My New York calendar, once each, and gone from the shared one.
Possible Bookings → Add to Calendar on a row → the editor starts on My New York calendar → Cancel.

## Out of scope

- Moving an event added by hand with Add to Calendar: it's Jon's (ADR-0025 Amendment 1).
- Wendy's phone, where there's no My New York calendar unless she picks one.
