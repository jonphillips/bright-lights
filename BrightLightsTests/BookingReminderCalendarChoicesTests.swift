import CalendarKitEventKit
import Testing
@testable import BrightLights

struct BookingReminderCalendarChoicesTests {
  private let home = CalendarSource(
    id: "home", title: "Home", allowsContentModifications: true, colorHex: nil)
  private let shared = CalendarSource(
    id: "shared", title: "Shared", allowsContentModifications: true, colorHex: nil)
  private let readOnly = CalendarSource(
    id: "subscribed", title: "Subscribed", allowsContentModifications: false, colorHex: nil)

  @Test func offersOnlyCalendarsThatAllowContentModifications() {
    #expect(BookingReminderCalendarChoices.writable(from: [home, readOnly]) == [home])
  }

  @Test func myNewYorkCalendarWinsWhenWritable() {
    #expect(BookingReminderCalendarChoices.calendarID(
      bookingCalendarID: shared.id, myNewYorkCalendarID: home.id, calendars: [home, shared]) == home.id)
  }

  @Test func missingOrReadOnlyMyNewYorkCalendarFallsBackToBookingCalendar() {
    #expect(BookingReminderCalendarChoices.calendarID(
      bookingCalendarID: shared.id, myNewYorkCalendarID: "missing", calendars: [shared]) == shared.id)
    #expect(BookingReminderCalendarChoices.calendarID(
      bookingCalendarID: shared.id, myNewYorkCalendarID: readOnly.id, calendars: [shared, readOnly]) == shared.id)
  }

  @Test func myNewYorkCalendarDoesNotTurnRemindersOn() {
    #expect(BookingReminderCalendarChoices.calendarID(
      bookingCalendarID: "", myNewYorkCalendarID: home.id, calendars: [home]).isEmpty)
  }
}
