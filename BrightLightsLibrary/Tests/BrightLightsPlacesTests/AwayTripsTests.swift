import BrightLightsPlaces
import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import CustomDump
import Foundation
import Testing

@Suite struct AwayTripsTests {
  private var ny: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  private func date(_ day: Int, _ hour: Int = 0) -> Date {
    ny.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour))!
  }

  private func allDay(
    _ id: String, _ title: String, _ first: Int, _ end: Int,
    notes: String? = nil, recurring: Bool = false
  ) -> CalendarObservedEvent {
    CalendarObservedEvent(
      id: id, title: title, notes: notes, startDate: date(first), endDate: date(end), isAllDay: true,
      isRecurring: recurring, calendarTitle: "Shared", calendar: ny, availability: .free
    )
  }

  private func timed(_ id: String, _ title: String, _ start: Date, _ end: Date) -> CalendarObservedEvent {
    CalendarObservedEvent(
      id: id, title: title, temporal: .absolute(start: start, end: end, timeZone: ny.timeZone),
      calendarTitle: "Shared"
    )
  }

  private var stays: [Stay] {
    [
      Stay(id: UUID(), householdID: UUID(), arrivesOn: date(12), departure: .booked(date(14))),
      Stay(id: UUID(), householdID: UUID(), arrivesOn: date(22), departure: .tentative(date(24))),
    ]
  }

  @Test func keepsOnlyMultiDayTripsOutsideStays() {
    let events = [
      allDay("three", "Boston", 16, 19), allDay("duplicate", "Boston", 16, 19),
      allDay("single", "Lunch", 15, 16),
      timed("hotel", "Hotel", date(19, 15), date(20, 11)),
      timed("flight", "Red-eye", date(20, 20), date(21, 4)),
      allDay("ny", "New York conference", 15, 17),
      allDay("own", "Book it", 15, 17, notes: BookingCalendarPlan.marker),
      allDay("repeat", "Weekly", 15, 17, recurring: true),
      allDay("inside", "Inside", 12, 15), allDay("overlap", "Overlap", 14, 16),
      allDay("after", "After", 25, 28), allDay("started", "Already away", 9, 12),
      allDay("yesterday", "Started yesterday", 9, 13),
    ]
    let trips = AwayTrips.trips(from: .events(events), stays: stays, today: date(10, 12), calendar: ny)
    expectNoDifference(trips.map(\.title), ["Already away", "Started yesterday", "Overlap", "Boston", "Hotel"])
    expectNoDifference(trips.map(\.firstDay), [date(9), date(9), date(14), date(16), date(19)])
    expectNoDifference(trips.map(\.lastDay), [date(11), date(12), date(15), date(18), date(20)])
    #expect(trips.first(where: { $0.title == "Boston" })?.id == "duplicate")
  }

  @Test func requiresAStayAndAnAvailableRead() {
    let events = [allDay("trip", "Boston", 16, 19)]
    #expect(AwayTrips.trips(from: .events(events), stays: [], today: date(10), calendar: ny).isEmpty)
    #expect(AwayTrips.trips(from: .unavailable(.noAccess), stays: stays, today: date(10), calendar: ny).isEmpty)
    #expect(AwayTrips.trips(from: .events(events), stays: stays, today: date(25), calendar: ny).isEmpty)
  }

  @Test func timedEventsEndingAtMidnightDoNotCoverTheNextDay() {
    let events = [
      timed("same", "Same day", date(16), date(17)),
      timed("crossing", "Crossing", date(17, 12), date(18)),
    ]
    let trips = AwayTrips.trips(from: .events(events), stays: stays, today: date(10), calendar: ny)
    #expect(trips.isEmpty)
    let longer = timed("long", "Long", date(16, 20), date(18))
    let result = AwayTrips.trips(from: .events([longer]), stays: stays, today: date(10), calendar: ny)
    expectNoDifference(result.map(\.lastDay), [date(17)])
  }
}
