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
    _ id: String, title: String, route: String, start: Date, end: Date
  ) -> CalendarObservedEvent {
    CalendarObservedEvent(
      id: id, title: title, location: route,
      temporal: .absolute(start: start, end: end, timeZone: ny.timeZone), calendarTitle: "Shared"
    )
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
  }
}
