@testable import BrightLightsPlaces
@testable import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Foundation
import Testing

@Suite struct StayCalendarSuggestionsTests {
  private var ny: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  private func date(_ day: Int, _ hour: Int = 0) -> Date {
    ny.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour))!
  }

  private func stay(_ arrival: Int, _ departure: StayDeparture) -> Stay {
    Stay(id: UUID(), householdID: UUID(), arrivesOn: date(arrival), departure: departure)
  }

  private func flight(
    _ id: String, title: String, route: String, notes: String? = nil, start: Date, end: Date
  ) -> CalendarObservedEvent {
    CalendarObservedEvent(
      id: id, title: title, location: route, notes: notes,
      temporal: .absolute(start: start, end: end, timeZone: ny.timeZone), calendarTitle: "Shared"
    )
  }

  struct FlightFixture: Sendable, CustomTestStringConvertible {
    let name: String
    let title: String
    let location: String?
    let notes: String?
    let expected: StayCalendarSuggestions.FlightRoute?
    var testDescription: String { name }
  }

  @Test(arguments: [
    FlightFixture(
      name: "airline email",
      title: "JetBlue flight 123 · BOS to JFK",
      location: nil,
      notes: "One-way\nConfirmation ABC123\nMarch 3, 2027\nCheck-in opens 24 hours before",
      expected: .init(origin: "BOS", destination: "JFK")
    ),
    FlightFixture(
      name: "Apple Mail found event",
      title: "Flight B6 123",
      location: "BOS",
      notes: "BOS to JFK",
      expected: .init(origin: "BOS", destination: "JFK")
    ),
    FlightFixture(
      name: "typed entry without marker",
      title: "B6 123 LAX-JFK",
      location: nil,
      notes: nil,
      expected: .init(origin: "LAX", destination: "JFK")
    ),
    FlightFixture(
      name: "flight number with confirmation and year",
      title: "B6 123",
      location: "BOS",
      notes: "BOS to JFK\nConfirmation ABC123, March 3, 2027",
      expected: .init(origin: "BOS", destination: "JFK")
    ),
    FlightFixture(
      name: "cab mention alongside actual route",
      title: "Flight BOS to JFK",
      location: nil,
      notes: "Get a cab to LGA before BOS to JFK",
      expected: .init(origin: "BOS", destination: "JFK")
    ),
    FlightFixture(
      name: "no readable airport codes",
      title: "Flight to New York",
      location: nil,
      notes: nil,
      expected: nil
    ),
    FlightFixture(
      name: "flight of wines",
      title: "Flight of wines",
      location: "Bar Lilia",
      notes: nil,
      expected: nil
    ),
    FlightFixture(
      name: "code share has two airline numbers",
      title: "B6 123 / AA 456",
      location: "JFK → LAX",
      notes: nil,
      expected: nil
    ),
  ])
  func recognizesCalendarFlightFixtures(_ fixture: FlightFixture) {
    let event = CalendarObservedEvent(
      id: fixture.name, title: fixture.title, location: fixture.location, notes: fixture.notes,
      temporal: .absolute(start: date(2, 10), end: date(2, 13), timeZone: ny.timeZone), calendarTitle: "Shared"
    )
    #expect(StayCalendarSuggestions.flightRoute(for: event) == fixture.expected)
  }

  @Test func recognizesFlightMarkersAndAirlineNumbersOnlyWithOneRoute() {
    let marked = flight("one", title: "✈ JFK to LAX", route: "", start: date(2, 22), end: date(3, 2))
    let numbered = flight("two", title: "B6 123", route: "JFK-LAX", start: date(2, 10), end: date(2, 13))
    let wines = flight("wine", title: "Flight of wines", route: "Bar Lilia", start: date(2, 18), end: date(2, 20))
    let codeShare = flight("share", title: "B6 123 / AA 456", route: "JFK → LAX", start: date(2, 10), end: date(2, 13))

    #expect(StayCalendarSuggestions.flightRoute(for: marked) == .init(origin: "JFK", destination: "LAX"))
    #expect(StayCalendarSuggestions.flightRoute(for: numbered) == .init(origin: "JFK", destination: "LAX"))
    #expect(StayCalendarSuggestions.flightRoute(for: wines) == nil)
    #expect(StayCalendarSuggestions.flightRoute(for: codeShare) == nil)
  }

  @Test func redEyeArrivalUsesNewYorkEndDayAndDoesNotDuplicateCoveredArrival() {
    let event = flight("arrival", title: "Flight LAX to JFK", route: "", start: date(2, 22), end: date(3, 2))
    let suggestions = StayCalendarSuggestions.suggestions(from: .events([event]), stays: [], dismissed: [], calendar: ny)
    #expect(suggestions.map(\.action) == [.start(arrival: date(3))])
    #expect(StayCalendarSuggestions.suggestions(
      from: .events([event]), stays: [stay(3, .open)], dismissed: [], calendar: ny
    ).isEmpty)
  }

  @Test func departureOffersForOpenAndTentativeStaysButNotBookedStays() {
    let event = flight("return", title: "Flight JFK to LAX", route: "", start: date(8, 9), end: date(8, 12))
    let open = stay(2, .open)
    let tentative = stay(7, .tentative(date(9)))
    let booked = stay(7, .booked(date(9)))

    #expect(StayCalendarSuggestions.suggestions(
      from: .events([event]), stays: [open], dismissed: [], calendar: ny
    ).map(\.action) == [.setDeparture(stayID: open.id, date: date(8))])
    #expect(StayCalendarSuggestions.suggestions(
      from: .events([event]), stays: [tentative], dismissed: [], calendar: ny
    ).map(\.action) == [.setDeparture(stayID: tentative.id, date: date(8))])
    #expect(StayCalendarSuggestions.suggestions(
      from: .events([event]), stays: [booked], dismissed: [], calendar: ny
    ).isEmpty)

    let afterTentativeDeparture = flight(
      "late-return", title: "Flight JFK to LAX", route: "", start: date(10, 9), end: date(10, 12)
    )
    #expect(StayCalendarSuggestions.suggestions(
      from: .events([afterTentativeDeparture]), stays: [tentative], dismissed: [], calendar: ny
    ).isEmpty)
  }

  @Test func namedMultidayAllDayEventOffersTentativeStayUnlessItOverlapsOrWasDismissed() {
    let event = CalendarObservedEvent(
      id: "conference", title: "Brooklyn conference",
      temporal: .allDay(
        start: CalendarCivilDate(year: 2027, month: 3, day: 12)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 3, day: 15)!
      ), calendarTitle: "Shared"
    )
    let offer = StayCalendarSuggestions.suggestions(from: .events([event]), stays: [], dismissed: [], calendar: ny)
    #expect(offer.map(\.action) == [.addSpan(arrival: date(12), departure: date(15))])
    #expect(StayCalendarSuggestions.suggestions(
      from: .events([event]), stays: [stay(14, .booked(date(16)))], dismissed: [], calendar: ny
    ).isEmpty)
    #expect(StayCalendarSuggestions.suggestions(
      from: .events([event]), stays: [], dismissed: [StayCalendarProjection.dismissalKey(for: event)], calendar: ny
    ).isEmpty)

    let oneDay = CalendarObservedEvent(
      id: "one-day", title: "NYC event",
      temporal: .allDay(
        start: CalendarCivilDate(year: 2027, month: 3, day: 12)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 3, day: 13)!
      ), calendarTitle: "Shared"
    )
    #expect(StayCalendarSuggestions.suggestions(from: .events([oneDay]), stays: [], dismissed: [], calendar: ny).isEmpty)

    let twoDayEvent = CalendarObservedEvent(
      id: "two-day", title: "NYC event",
      temporal: .allDay(
        start: CalendarCivilDate(year: 2027, month: 3, day: 12)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 3, day: 14)!
      ), calendarTitle: "Shared"
    )
    #expect(StayCalendarSuggestions.suggestions(
      from: .events([twoDayEvent]), stays: [], dismissed: [], calendar: ny
    ).map(\.action) == [.addSpan(arrival: date(12), departure: date(14))])
  }

  @Test func dismissalStorageDecodesEncodesAndPrunesAfterRetentionWindow() {
    let now = date(20)
    let recent = date(1)
    let expired = ny.date(byAdding: .day, value: -121, to: now)!
    let values = ["recent": recent, "expired": expired]

    let encoded = StayCalendarProjection.encodedDismissals(values)!
    #expect(StayCalendarProjection.readDismissals(from: encoded) == values)
    #expect(StayCalendarProjection.readDismissals(from: "not JSON").isEmpty)
    #expect(StayCalendarProjection.prunedDismissals(values, now: now, calendar: ny) == ["recent": recent])
  }
}
