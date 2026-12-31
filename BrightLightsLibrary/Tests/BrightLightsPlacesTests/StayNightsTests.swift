import BrightLightsPlaces
import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Foundation
import Testing

@Suite struct StayNightsTests {
  private let householdID = UUID()

  private func calendar(_ zone: String = "America/New_York") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
  }

  /// A New York time in March 2027; the invented stay arrives on Monday the 1st.
  private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    calendar().date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute))!
  }

  private func stay(_ last: Int, open: Bool = false) -> Stay {
    Stay(id: UUID(), householdID: householdID, arrivesOn: date(1), departure: open ? .open : .booked(date(last)))
  }

  private func event(_ id: String, _ title: String, at start: Date) -> CalendarObservedEvent {
    CalendarObservedEvent(id: id, title: title, temporal: .absolute(
      start: start, end: start.addingTimeInterval(3_600), timeZone: calendar().timeZone
    ), calendarTitle: "Invented Shared")
  }

  private func listing(
    _ title: String, at startsAt: Date, closesAt: Date? = nil, status: ListingStatus = .listed
  ) -> Listing {
    Listing(id: UUID(), sourceID: UUID(), stableKey: title, title: title, startsAt: startsAt, closesAt: closesAt,
      status: status, rung: .model, capturedBy: .mac)
  }

  private func days(
    _ stay: Stay, events: [CalendarObservedEvent] = [], listings: [(Listing, ReactionKind)] = [],
    places: [Place] = [], items: [StayPlanItem] = [], outcomes: [TableOutcome] = [], device: Calendar? = nil
  ) -> [StayGlance.Day] {
    let device = device ?? calendar()
    let reactions = listings.map { Reaction(id: UUID(), listingID: $0.0.id, kind: $0.1) }
    let plan = StayPlanProjection(stay: stay, stays: [stay], places: places, planItems: items, visits: [],
      listings: listings.map(\.0), sources: [], reactions: reactions, now: date(1), calendar: device)
    let projection = StayCalendarProjection(read: .events(events), stay: stay, plan: plan, places: places,
      listings: listings.map(\.0), sources: [], reactions: reactions, dismissed: [], calendar: device)
    return StayGlance.days(plan: plan, calendar: projection, newYork: device, places: places, outcomes: outcomes)
  }

  private func isLit(
    events: [CalendarObservedEvent] = [], listings: [(Listing, ReactionKind)] = []
  ) -> Bool {
    days(stay(3), events: events, listings: listings)[0].isLit
  }

  @Test func aCalendarEventFromFiveLightsTheNight() {
    #expect(isLit(events: [event("seven", "Invented Supper", at: date(1, 19))]))
    #expect(isLit(events: [event("five", "Invented Early Supper", at: date(1, 17))]))
    #expect(!isLit(events: [event("before", "Invented Matinee", at: date(1, 16, 59))]))
  }

  @Test func aBookedOrWentListingLightsTheNightAndAKeptOneDoesNot() {
    #expect(isLit(listings: [(listing("Invented Timed Show", at: date(1, 20)), .booked)]))
    #expect(isLit(listings: [(listing("Invented Untimed Show", at: date(1)), .booked)]))
    #expect(isLit(listings: [(listing("Invented Seen Show", at: date(1, 20)), .went)]))
    #expect(!isLit(listings: [(listing("Invented Matinee", at: date(1, 14)), .booked)]))
    #expect(!isLit(listings: [(listing("Invented Kept Show", at: date(1, 20)), .kept)]))
    #expect(!isLit(listings: [(listing("Invented Cancelled Show", at: date(1, 20), status: .cancelled), .booked)]))
  }

  @Test func aCancelledShowsOwnCalendarEventDoesNotLightTheNight() {
    let show = listing("Invented Cancelled Recital", at: date(1, 20), status: .cancelled)
    #expect(!isLit(events: [event("ticket", "Invented Cancelled Recital", at: date(1, 20))],
      listings: [(show, .booked)]))
  }

  /// A kept run is in neither a day's bookings nor its options, and its name still matches the event.
  @Test func aCancelledRunsCalendarEventDoesNotLightTheNight() {
    let run = listing("Invented Cancelled Run", at: date(1), closesAt: date(3), status: .cancelled)
    #expect(!isLit(events: [event("run", "Invented Cancelled Run", at: date(1, 19))], listings: [(run, .kept)]))
  }

  @Test func aTableWeGotLightsTheNightForDinnerAndNotLunch() {
    let stay = stay(3)
    let place = Place(id: UUID(), householdID: householdID, name: "Invented Table House", latitude: 40.7,
      longitude: -73.9)
    for (meal, lit) in [(Meal.dinner, true), (.lateNight, true), (.lunch, false)] {
      let item = StayPlanItem(id: UUID(), stayID: stay.id, placeID: place.id, day: date(1), meal: meal)
      let outcome = TableOutcome(id: UUID(), stayID: stay.id, placeID: place.id, outcome: .booked,
        createdAt: date(1), updatedAt: date(1))
      #expect(days(stay, places: [place], items: [item], outcomes: [outcome])[0].isLit == lit, "\(meal)")
      #expect(!days(stay, places: [place], items: [item])[0].isLit, "a pin alone isn't booked")
    }
  }

  /// A lunch reservation is booked, though it doesn't light the night, and stays booked once its place is pinned.
  @Test func aPinnedPlacesReservationIsBookedAtAnyHour() throws {
    let stay = stay(3)
    let place = Place(id: UUID(), householdID: householdID, name: "Invented Lunch Counter", latitude: 40.7,
      longitude: -73.9)
    let item = StayPlanItem(id: UUID(), stayID: stay.id, placeID: place.id, day: date(1), meal: .lunch)
    let plan = StayPlanProjection(stay: stay, stays: [stay], places: [place], planItems: [item], visits: [],
      listings: [], sources: [], reactions: [], now: date(1), calendar: calendar())
    let projection = StayCalendarProjection(
      read: .events([event("lunch", "Lunch at Invented Lunch Counter", at: date(1, 12, 30))]), stay: stay, plan: plan,
      places: [place], listings: [], sources: [], reactions: [], dismissed: [], calendar: calendar())
    let row = try #require(projection.days[0].events.first)
    #expect(row.matchedPlaceID == place.id)
    #expect(!StayGlance.lights(row))
    #expect(StayGlance.isBooked(placeEvent: row, gotTable: false))
    #expect(StayGlance.isBooked(placeEvent: nil, gotTable: true))
    #expect(!StayGlance.isBooked(placeEvent: nil, gotTable: false))
  }

  @Test func anAllDayEventDoesNotLightTheNight() {
    let holiday = CalendarObservedEvent(id: "holiday", title: "Invented Holiday", temporal: .allDay(
      start: CalendarCivilDate(year: 2027, month: 3, day: 1)!,
      endExclusive: CalendarCivilDate(year: 2027, month: 3, day: 2)!
    ), calendarTitle: "Invented Shared")
    #expect(!isLit(events: [holiday]))
  }

  /// 6 PM in New York is 3 PM in Los Angeles: the evening is New York's.
  @Test func theEveningIsNewYorksWhateverTheDevicesZone() {
    let lit = days(stay(3), events: [event("six", "Invented Supper", at: date(1, 18))],
      device: calendar("America/Los_Angeles")).map(\.isLit)
    #expect(lit == [true, false, false])
  }

  @Test func countsLitNightsAndNotTheLastDaysEvening() {
    let five = stay(6)
    let evenings = [1, 2, 3, 4, 6].map { event("\($0)", "Invented Supper \($0)", at: date($0, 19)) }
    let listed = days(five, events: evenings)
    #expect(listed.map(\.isLit) == [true, true, true, true, false, true])
    #expect(NightCount(days: listed, stay: five) == NightCount(booked: 4, total: 5))
    #expect(NightCount(days: listed, stay: five).text == "4 of 5 nights booked")
  }

  @Test func anOpenDepartureHasNoTotalAndNoNightsSayNothing() {
    let open = stay(1, open: true)
    let two = days(open, events: [1, 2].map { event("\($0)", "Invented Supper \($0)", at: date($0, 19)) })
    #expect(NightCount(days: two, stay: open) == NightCount(booked: 2, total: nil))
    #expect(NightCount(days: two, stay: open).text == "2 nights booked")
    #expect(NightCount(days: days(stay(6)), stay: stay(6)).text == nil)
  }

  @Test func aOneNightStayCountsItsOneNight() {
    let one = stay(2)
    let listed = days(one, events: [event("one", "Invented Supper", at: date(1, 19))])
    #expect(NightCount(days: listed, stay: one).text == "1 of 1 night booked")
  }

  @Test func theCardLineSaysWhereWeAreThenTheNights() {
    let stay = stay(6)
    let nights = NightCount(booked: 4, total: 5)
    func line(_ now: Date) -> String { StayTripLine.text(stay: stay, nights: nights, now: now) }
    let before = calendar().date(byAdding: .day, value: -3, to: date(1, 12))!
    #expect(line(before) == "In 3 days · 4 of 5 nights booked")
    #expect(line(calendar().date(byAdding: .day, value: -1, to: date(1, 23))!) == "Tomorrow · 4 of 5 nights booked")
    #expect(line(date(2, 9)) == "Day 2 of 6 · 4 of 5 nights booked")
    #expect(line(date(7, 9)) == "4 of 5 nights booked")
  }

  @Test func theAllVisitsLineSaysTentativeHowFarOffTheNightsAndTheRest() {
    let stay = Stay(id: UUID(), householdID: householdID, arrivesOn: date(10), departure: .tentative(date(15)))
    let summary = StayGlance.Summary(booked: 7, options: 1, places: 2)
    let nights = NightCount(booked: 4, total: 5)
    func line(_ stay: Stay, next: Bool) -> String {
      StayTripLine.visit(stay: stay, nights: nights, summary: summary, isCurrentOrNext: next, now: date(7))
    }
    #expect(line(stay, next: true) == "Tentative · In 3 days · 4 of 5 nights booked · 1 option · 2 places")
    #expect(line(stay, next: false) == "Tentative · 4 of 5 nights booked · 1 option · 2 places")
    let booked = self.stay(6)
    #expect(StayTripLine.visit(stay: booked, nights: NightCount(booked: 0, total: 5),
      summary: StayGlance.Summary(booked: 0, options: 0, places: 0), isCurrentOrNext: false, now: date(1)) == "")
    let open = self.stay(1, open: true)
    #expect(StayTripLine.visit(stay: open, nights: NightCount(booked: 2, total: nil),
      summary: StayGlance.Summary(booked: 2, options: 0, places: 0), isCurrentOrNext: true, now: date(2))
      == "Open departure · Day 2 · 2 nights booked")
  }
}
