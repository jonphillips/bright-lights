import BrightLightsPlaces
import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Foundation
import Testing

extension StayGlanceTests {
  @Test func cardsReadFromArrivalOnlyWhileInAStay() {
    let f = TripTestFixture()
    let stay = Stay(id: UUID(), householdID: f.householdID, arrivesOn: f.date(2027, 1, 8), departure: .booked(f.date(2027, 1, 12)))
    let during = StayCardCalendarSpan(stays: [stay], now: f.date(2027, 1, 10, 12), calendar: f.ny)
    let between = StayCardCalendarSpan(stays: [stay], now: f.date(2027, 1, 13), calendar: f.ny)
    #expect(during.start == f.date(2027, 1, 8))
    #expect(during.today == f.date(2027, 1, 10))
    #expect(during.dayCount == 185)
    #expect(between.start == f.date(2027, 1, 13))
    #expect(between.dayCount == 183)
  }

  @Test func upcomingReadExcludesAnEndedAwayTripAndKeepsFloatingTimes() {
    let f = TripTestFixture()
    let stay = Stay(id: UUID(), householdID: f.householdID, arrivesOn: f.date(2027, 3, 10), departure: .booked(f.date(2027, 3, 17)))
    let span = StayCardCalendarSpan(stays: [stay], now: f.date(2027, 3, 14, 12), calendar: f.ny)
    let past = CalendarObservedEvent(id: "away", title: "Boston",
      temporal: .allDay(start: CalendarCivilDate(year: 2027, month: 3, day: 12)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 3, day: 14)!), calendarTitle: "Shared")
    let day = CalendarCivilDate(year: 2027, month: 3, day: 14)!
    let flight = CalendarObservedEvent(id: "flight", title: "Flight BOS to JFK",
      temporal: .floating(start: CalendarCivilDateTime(date: day, hour: 1, minute: 15)!,
        end: CalendarCivilDateTime(date: day, hour: 2, minute: 30)!), calendarTitle: "Shared")
    let read = span.upcoming(.events([past, flight]), calendar: f.ny)
    guard case let .events(events) = read else { Issue.record("Expected events"); return }
    #expect(events.map(\.id) == ["flight"])
    #expect(AwayTrips.trips(from: read, stays: [stay], today: span.today, calendar: f.ny).isEmpty)
  }
}
