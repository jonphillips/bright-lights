import CalendarKitEventKit
import Testing
@testable import BrightLights

struct BookingReminderCalendarChoicesTests {
  @Test func offersOnlyCalendarsThatAllowContentModifications() {
    let writable = CalendarSource(
      id: "home", title: "Home", allowsContentModifications: true, colorHex: nil)
    let readOnly = CalendarSource(
      id: "subscribed", title: "Subscribed", allowsContentModifications: false, colorHex: nil)

    #expect(BookingReminderCalendarChoices.writable(from: [writable, readOnly]) == [writable])
  }
}
