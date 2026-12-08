import BookingWindowKit
import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct BookingOpeningTests {
  @Test func dayPinUsesDayAndMealTimeInStoredZone() throws {
    let value = fixture(rule: .daysAhead(30, releaseTime: nil), meal: .dinner, day: Self.date("2027-03-14T00:00:00-05:00"))
    let openings = BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now)
    #expect(openings.count == 1)
    let opening = try #require(openings.first)
    #expect(opening.scope == .day(value.day))
    #expect(opening.opensAt == Self.date("2027-02-12T19:00:00-05:00"))
    #expect(!opening.hasPassed)
  }

  @Test func stayPinUsesFirstDayAndIsMarkedOnward() throws {
    let value = fixture(rule: .sameDayMonthsAhead(1, releaseTime: LocalTime(hour: 9, minute: 0)), meal: nil, day: nil)
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    #expect(opening.scope == .onward(value.day))
    #expect(opening.opensAt == Self.date("2027-02-14T09:00:00-05:00"))
  }

  @Test func monthlyRuleFindsItsNamedDayInThePreviousMonth() throws {
    let value = fixture(rule: .monthly(dayOfMonth: 15, monthsAhead: 1, releaseTime: LocalTime(hour: 8, minute: 0)),
      meal: nil, day: Self.date("2027-03-14T00:00:00-05:00"))
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    #expect(opening.opensAt == Self.date("2027-02-15T08:00:00-05:00"))
  }

  @Test func lunchAndDinnerUseTheirMealTimesWhenRuleHasNoTime() throws {
    let lunch = fixture(rule: .daysAhead(1, releaseTime: nil), meal: .lunch)
    let dinner = fixture(rule: .daysAhead(1, releaseTime: nil), meal: .dinner)
    let lunchOpening = try #require(BookingOpening.all(places: [lunch.place], stays: [lunch.stay], planItems: [lunch.item], now: lunch.now).first)
    let dinnerOpening = try #require(BookingOpening.all(places: [dinner.place], stays: [dinner.stay], planItems: [dinner.item], now: dinner.now).first)
    #expect(lunchOpening.opensAt == Self.date("2027-03-13T12:00:00-05:00"))
    #expect(dinnerOpening.opensAt == Self.date("2027-03-13T19:00:00-05:00"))
  }

  @Test func fixedDateWorksAndAnyTimeDoesNotProduceAnOpening() {
    let fixed = fixture(rule: .fixedDate(LocalDateTime(
      date: LocalDate(year: 2027, month: 2, day: 12), time: LocalTime(hour: 10, minute: 30)!
    )), meal: nil)
    let anyTime = fixture(rule: .anyTime, meal: nil)
    #expect(BookingOpening.all(places: [fixed.place], stays: [fixed.stay], planItems: [fixed.item], now: fixed.now).first?.opensAt == Self.date("2027-02-12T10:30:00-05:00"))
    #expect(BookingOpening.all(places: [anyTime.place], stays: [anyTime.stay], planItems: [anyTime.item], now: anyTime.now).isEmpty)
  }

  @Test func endedStayAndWalkInOnlyDoNotProduceOpenings() {
    let ended = fixture(rule: .daysAhead(1, releaseTime: nil), meal: nil, now: Self.date("2027-03-20T10:00:00-04:00"))
    let walkIn = fixture(rule: .daysAhead(1, releaseTime: nil), meal: nil, walkInOnly: true)
    #expect(BookingOpening.all(places: [ended.place], stays: [ended.stay], planItems: [ended.item], now: ended.now).isEmpty)
    #expect(BookingOpening.all(places: [walkIn.place], stays: [walkIn.stay], planItems: [walkIn.item], now: walkIn.now).isEmpty)
  }

  @Test func passedOpeningIsShownAsOpenNowAndOmittedFromCalendar() throws {
    let value = fixture(rule: .daysAhead(30, releaseTime: nil), meal: nil, now: Self.date("2027-02-13T10:00:00-05:00"))
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    #expect(opening.hasPassed)
    #expect(BookingCalendarPlan.desired(openings: [opening], now: value.now).isEmpty)
  }

  @Test func calendarPlanIncludesTitleDurationAlertsURLAndProvenance() throws {
    let value = fixture(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)), meal: nil, day: nil)
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    let event = try #require(BookingCalendarPlan.desired(openings: [opening], now: value.now).first)
    #expect(event.title == "Book Cafe Sample (for the 14th onward)")
    #expect(event.endsAt.timeIntervalSince(event.startsAt) == 15 * 60)
    #expect(BookingCalendarPlan.earlyAlert == 30 * 60)
    #expect(event.url == URL(string: "https://reserve.example/cafe"))
    #expect(event.notes.contains("30 days ahead at 9:00"))
    #expect(event.notes.contains("Reservations open thirty days ahead."))
    #expect(event.notes.contains("https://source.example/bookings"))

    let dayPinned = fixture(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)), meal: nil,
      day: Self.date("2027-03-14T00:00:00-05:00"))
    let dayOpening = try #require(BookingOpening.all(places: [dayPinned.place], stays: [dayPinned.stay], planItems: [dayPinned.item], now: dayPinned.now).first)
    let dayEvent = try #require(BookingCalendarPlan.desired(openings: [dayOpening], now: dayPinned.now).first)
    #expect(dayEvent.title == "Book Cafe Sample (for Sun Mar 14)")
  }

  @Test func anUnstatedOpeningTimeDefaultsToMidnightWhenThereIsNoMeal() throws {
    let value = fixture(rule: .daysAhead(30, releaseTime: nil), meal: nil,
      day: Self.date("2027-03-14T00:00:00-05:00"))
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    #expect(opening.opensAt == Self.date("2027-02-12T00:00:00-05:00"))
  }

  @Test func calendarReconciliationAddsUpdatesRemovesAndDoesNothingWhenInSync() throws {
    let value = fixture(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)), meal: nil, day: nil)
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    let event = try #require(BookingCalendarPlan.desired(openings: [opening], now: value.now).first)
    let added = BookingCalendarReconciliationPlan.make(
      desired: [event], storedIdentifiers: [:], storedEvents: [:], calendarID: "home", now: value.now
    )
    #expect(added.mutations == [.create(openingID: event.openingID, event: event)])

    let stored = BookingCalendarStoredEvent(identifier: "event-1", calendarID: "home", title: "Old title",
      startsAt: event.startsAt, endsAt: event.endsAt, url: event.url, notes: event.notes)
    let updated = BookingCalendarReconciliationPlan.make(
      desired: [event], storedIdentifiers: [event.openingID: "event-1"], storedEvents: ["event-1": stored],
      calendarID: "home", now: value.now
    )
    #expect(updated.mutations == [.update(openingID: event.openingID, identifier: "event-1", event: event)])

    let removed = BookingCalendarReconciliationPlan.make(
      desired: [], storedIdentifiers: [event.openingID: "event-1"], storedEvents: ["event-1": stored],
      calendarID: "home", now: value.now
    )
    #expect(removed.mutations == [.remove(openingID: event.openingID, identifier: "event-1")])
    #expect(removed.identifiers[event.openingID] == nil)

    let unchangedEvent = BookingCalendarStoredEvent(identifier: "event-1", calendarID: "home", title: event.title,
      startsAt: event.startsAt, endsAt: event.endsAt, url: event.url, notes: event.notes)
    let unchanged = BookingCalendarReconciliationPlan.make(
      desired: [event], storedIdentifiers: [event.openingID: "event-1"], storedEvents: ["event-1": unchangedEvent],
      calendarID: "home", now: value.now
    )
    #expect(unchanged.mutations.isEmpty)
  }

  @Test func reconciliationKeepsPassedEventAndDoesNotRecreateHandDeletedOpening() throws {
    let value = fixture(rule: .daysAhead(30, releaseTime: nil), meal: nil, now: Self.date("2027-02-13T10:00:00-05:00"))
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    let pastEvent = BookingCalendarStoredEvent(identifier: "past-event", calendarID: "home", title: "Past",
      startsAt: Self.date("2027-02-12T00:00:00-05:00"), endsAt: Self.date("2027-02-12T00:15:00-05:00"), url: nil, notes: nil)
    let kept = BookingCalendarReconciliationPlan.make(
      desired: [], storedIdentifiers: [opening.id: "past-event"], storedEvents: ["past-event": pastEvent],
      calendarID: "home", now: value.now
    )
    #expect(kept.mutations.isEmpty)
    #expect(kept.identifiers[opening.id] == "past-event")

    let deleted = BookingCalendarReconciliationPlan.make(
      desired: BookingCalendarPlan.desired(openings: [opening], now: value.now),
      storedIdentifiers: [opening.id: "deleted-by-user"], storedEvents: [:], calendarID: "home", now: value.now
    )
    #expect(deleted.mutations.isEmpty)
    #expect(deleted.identifiers[opening.id] == "")
  }

  private func fixture(
    rule: BookingWindowRule, meal: Meal?, day: Date? = nil,
    now: Date? = nil, walkInOnly: Bool = false
  ) -> (place: Place, stay: Stay, item: StayPlanItem, day: Date, now: Date) {
    let placeID = UUID()
    let stayID = UUID()
    let pinnedDay = day
    let day = pinnedDay ?? Self.date("2027-03-14T00:00:00-05:00")
    let now = now ?? Self.date("2027-01-01T12:00:00-05:00")
    let source = PlaceSource(url: "https://source.example/bookings", quote: "Reservations open thirty days ahead.", at: now)
    let dossier = PlaceDossier(walkInOnly: walkInOnly, sources: .init(bookingURL: source))
    let window = PlaceBookingWindow(rule: rule, timeZoneID: "America/New_York", source: .chat,
      sourceURL: source.url, quote: source.quote, foundAt: now)
    let facts = PlaceFacts(bookingWindow: window, bookingURL: "https://reserve.example/cafe", dossier: dossier)!
    let place = Place(id: placeID, householdID: UUID(), name: "Cafe Sample", latitude: 40.7, longitude: -73.9, facts: facts)
    let stay = Stay(id: stayID, householdID: place.householdID,
      arrivesOn: day, departure: .booked(Self.date("2027-03-16T00:00:00-04:00")))
    let item = StayPlanItem(id: UUID(), stayID: stayID, placeID: placeID, day: pinnedDay, meal: meal)
    return (place, stay, item, day, now)
  }

  private static func date(_ value: String) -> Date {
    ISO8601DateFormatter().date(from: value)!
  }
}
