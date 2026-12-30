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

  @Test func homeCommitmentsBlockOnlyBusyNonRecurringEventsThatAreNotBrightLightsNewYorkOrMatched() {
    let dentist = CalendarObservedEvent(
      id: "dentist", title: "Dentist", temporal: .absolute(start: date(4, 9), end: date(4, 10), timeZone: ny.timeZone),
      availability: .busy, calendarTitle: "Home"
    )
    let recurring = CalendarObservedEvent(
      id: "class", title: "Weekly class", startDate: date(5, 18), endDate: date(5, 19), isAllDay: false,
      isRecurring: true, calendarTitle: "Home", calendar: ny, availability: .busy
    )
    let free = CalendarObservedEvent(
      id: "free", title: "Free reminder", startDate: date(6, 9), endDate: date(6, 10), isAllDay: false,
      calendarTitle: "Home", calendar: ny, availability: .free
    )
    let flight = CalendarObservedEvent(
      id: "flight", title: "Flight BOS to JFK", startDate: date(7, 9), endDate: date(7, 12), isAllDay: false,
      calendarTitle: "Home", calendar: ny, availability: .busy
    )
    let brooklyn = CalendarObservedEvent(
      id: "brooklyn", title: "Weekend", location: "Brooklyn", temporal: .allDay(
        start: CalendarCivilDate(year: 2027, month: 3, day: 8)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 3, day: 11)!
      ), availability: .busy, calendarTitle: "Home"
    )
    let bookIt = CalendarObservedEvent(
      id: "book-it", title: "Dinner", notes: BookingCalendarPlan.marker,
      temporal: .absolute(start: date(11, 19), end: date(11, 20), timeZone: ny.timeZone),
      availability: .busy, calendarTitle: "Home"
    )
    let source = Source(
      id: UUID(), householdID: UUID(), registryID: "invented", name: "Invented Room", type: "venue",
      priority: "normal", area: "Brooklyn", mode: .automated, method: "test",
      listingURL: "https://example.invalid", registeredHosts: "[]", cadence: "season"
    )
    let listing = Listing(
      id: UUID(), sourceID: source.id, stableKey: "matched", title: "Invented performance",
      startsAt: date(12, 20), rung: .model, capturedBy: .mac
    )
    let matched = CalendarObservedEvent(
      id: "matched", title: "Invented performance at Invented Room", startDate: date(12, 20),
      endDate: date(12, 22), isAllDay: false, calendarTitle: "Home", calendar: ny, availability: .busy
    )
    let place = Place(id: UUID(), householdID: UUID(), name: "Known Cafe", latitude: 40.7, longitude: -73.9)
    let matchedPlace = CalendarObservedEvent(
      id: "matched-place", title: "Lunch", location: "Known Cafe", startDate: date(13, 12), endDate: date(13, 13),
      isAllDay: false, calendarTitle: "Home", calendar: ny, availability: .busy
    )
    let result = HomeCommitments.blockedDays(
      from: .events([dentist, recurring, free, flight, brooklyn, bookIt, matched, matchedPlace]),
      listings: [listing], places: [place], sources: [source], calendar: ny
    )

    #expect(result[date(4)] == "Dentist")
    #expect(result[date(5)] == nil)
    #expect(result[date(6)] == nil)
    #expect(result[date(7)] == nil)
    #expect(result[date(8)] == nil)
    #expect(result[date(9)] == nil)
    #expect(result[date(10)] == nil)
    #expect(result[date(11)] == nil)
    #expect(result[date(12)] == nil)
    #expect(result[date(13)] == nil)
  }

  @Test func aRunNobodyPickedDoesNotExcuseAHomeCommitment() {
    let run = Listing(id: UUID(), sourceID: UUID(), stableKey: "run", title: "Springfield",
      startsAt: date(1), closesAt: date(28), rung: .model, capturedBy: .mac)
    let trip = CalendarObservedEvent(
      id: "trip", title: "Springfield trip", startDate: date(12, 9), endDate: date(12, 11), isAllDay: false,
      calendarTitle: "Home", calendar: ny, availability: .busy
    )
    let result = HomeCommitments.blockedDays(
      from: .events([trip]), listings: [run], places: [], sources: [], calendar: ny
    )
    #expect(result[date(12)] == "Springfield trip")

    func blocked(_ reaction: Reaction) -> [Date: String] {
      HomeCommitments.blockedDays(
        from: .events([trip]), listings: [run], places: [], sources: [], reactions: [reaction], calendar: ny
      )
    }
    #expect(blocked(Reaction(id: UUID(), listingID: run.id, kind: .kept)).isEmpty)
    #expect(blocked(Reaction(id: UUID(), listingID: run.id, kind: .booked, attendsAt: date(12, 9))).isEmpty)
    // Booked for another night, so this event isn't the show.
    #expect(blocked(Reaction(id: UUID(), listingID: run.id, kind: .booked, attendsAt: date(14, 19)))[date(12)] != nil)
  }

  @Test func aWeekHoldingOnlyNewYorkEventsBlocksNoDay() {
    let flightIn = CalendarObservedEvent(
      id: "flight", title: "Flight BOS to JFK", startDate: date(16, 9), endDate: date(16, 11), isAllDay: false,
      calendarTitle: "Home", calendar: ny, availability: .busy
    )
    let reservation = CalendarObservedEvent(
      id: "reservation", title: "Dinner at Halfmoon Noodle", location: "12 Orchard Street, Brooklyn",
      startDate: date(17, 19), endDate: date(17, 21), isAllDay: false,
      calendarTitle: "Home", calendar: ny, availability: .busy
    )
    let result = HomeCommitments.blockedDays(
      from: .events([flightIn, reservation]), listings: [], places: [], sources: [], calendar: ny
    )

    #expect(result.isEmpty)
  }

  @Test func homeCommitmentsMarkEveryDayOfAMultidayEventAndKeepTheEarliestTitle() {
    let later = CalendarObservedEvent(
      id: "later", title: "Later", startDate: date(15, 14), endDate: date(15, 15), isAllDay: false,
      calendarTitle: "Home", calendar: ny, availability: .busy
    )
    let earlier = CalendarObservedEvent(
      id: "earlier", title: "Earlier", startDate: date(15, 9), endDate: date(15, 10), isAllDay: false,
      calendarTitle: "Home", calendar: ny, availability: .busy
    )
    let multiDay = CalendarObservedEvent(
      id: "multi", title: "Home trip", temporal: .allDay(
        start: CalendarCivilDate(year: 2027, month: 3, day: 15)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 3, day: 18)!
      ), availability: .busy, calendarTitle: "Home"
    )
    let result = HomeCommitments.blockedDays(
      from: .events([later, multiDay, earlier]), listings: [], places: [], sources: [], calendar: ny
    )

    #expect(result[date(15)] == "Earlier")
    #expect(result[date(16)] == "Home trip")
    #expect(result[date(17)] == "Home trip")
    #expect(result[date(18)] == nil)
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
    #expect(offer.map(\.action) == [.addSpan(arrival: date(12), departure: date(14))])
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
    ).map(\.action) == [.addSpan(arrival: date(12), departure: date(13))])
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
