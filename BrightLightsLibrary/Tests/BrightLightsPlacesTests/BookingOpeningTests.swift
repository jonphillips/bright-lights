import BookingWindowKit
import CalendarKit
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
    #expect(event.end.timeIntervalSince(event.start) == 15 * 60)
    #expect(BookingCalendarPlan.earlyAlert == 30 * 60)
    #expect(event.url == URL(string: "https://reserve.example/cafe"))
    let notes = try #require(event.notes)
    #expect(notes.contains("30 days ahead at 9:00"))
    #expect(notes.contains("Reservations open thirty days ahead."))
    #expect(notes.contains("https://source.example/bookings"))
    #expect(notes.hasSuffix("\n\n\(BookingCalendarPlan.marker)"))
    #expect(event.alarmOffsets == [-1_800, 0])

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

  @Test func aPreexistingBookItEventIsUpdatedInPlaceAfterMigration() throws {
    let value = fixture(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)), meal: nil, day: nil)
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    let event = try #require(BookingCalendarPlan.desired(openings: [opening], now: value.now).first)
    let oldNotes = event.notes?.replacingOccurrences(of: "\n\n\(BookingCalendarPlan.marker)", with: "")
    let existing = AppEventStored(identifier: "legacy-event", calendarID: "home", title: event.title,
      start: event.start, end: event.end, url: event.url, notes: oldNotes)
    let plan = AppEventPlan.make(
      desired: [event], storedIdentifiers: [event.key: "legacy-event"],
      observed: ["legacy-event": existing], calendarID: "home", now: value.now)

    #expect(plan.mutations == [.update(key: event.key, identifier: "legacy-event", event: event)])
    #expect(plan.identifiers[event.key] == "legacy-event")
  }

  @Test func passedEventIsNotRecreatedOrRemoved() throws {
    let value = fixture(rule: .daysAhead(30, releaseTime: nil), meal: nil, now: Self.date("2027-02-13T10:00:00-05:00"))
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    let existing = AppEventStored(identifier: "past-event", calendarID: "home", title: "Past",
      start: Self.date("2027-02-12T00:00:00-05:00"), end: Self.date("2027-02-12T00:15:00-05:00"),
      url: nil, notes: nil)
    let plan = AppEventPlan.make(desired: [], storedIdentifiers: [opening.id: "past-event"],
      observed: ["past-event": existing], calendarID: "home", now: value.now)
    #expect(plan.mutations.isEmpty)
    #expect(plan.identifiers[opening.id] == nil)
  }

  @Test func aPlaceZoneWestOfNewYorkKeepsThePinnedDay() throws {
    let value = fixture(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)), meal: nil,
      day: Self.date("2027-03-14T00:00:00-05:00"), timeZoneID: "America/Los_Angeles")
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    #expect(opening.opensAt == Self.date("2027-02-12T09:00:00-08:00"))
  }

  @Test func comingUpKeepsAPassedOpeningUntilTheStayStarts() throws {
    let value = fixture(rule: .daysAhead(30, releaseTime: nil), meal: nil, now: Self.date("2027-02-13T10:00:00-05:00"))
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    #expect(opening.isShownInComingUp(now: value.now))
    #expect(!opening.isShownInComingUp(now: Self.date("2027-03-14T08:00:00-04:00")))
    #expect(BookingRowText.openNow(opening) == "For Mar 14 onward")
  }

  @Test func theRowSaysWhenItOpensAndNamesThePlaceZoneWhenItDiffers() throws {
    let value = fixture(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)), meal: nil,
      day: Self.date("2027-03-14T00:00:00-05:00"))
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    let locale = Locale(identifier: "en_US_POSIX")
    let newYork = try #require(TimeZone(identifier: "America/New_York"))
    let london = try #require(TimeZone(identifier: "Europe/London"))
    #expect(plain(BookingRowText.opening(opening, deviceTimeZone: newYork, locale: locale))
      == "Friday 9:00 AM · for Sun, Mar 14")
    #expect(plain(BookingRowText.opening(opening, deviceTimeZone: london, locale: locale))
      == "Friday 2:00 PM (9:00 AM New York) · for Sun, Mar 14")
    #expect(BookingRowText.openNow(opening) == "For Sun, Mar 14")
    let inLondon = opening.openingDescription(deviceTimeZone: london, locale: locale)
    #expect(inLondon.contains("2:00"))
    #expect(inLondon.hasSuffix("New York)"))
  }

  @Test func aPinWithNoDayOpensForItsStayOnward() throws {
    let value = fixture(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)), meal: nil)
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    let newYork = try #require(TimeZone(identifier: "America/New_York"))
    #expect(plain(BookingRowText.opening(opening, deviceTimeZone: newYork, locale: Locale(identifier: "en_US_POSIX")))
      == "Friday 9:00 AM · for Mar 14 onward")
  }

  @Test func aMidnightReleaseNamesThePlacesWeekdayWhenTheDeviceIsStillOnTheDayBefore() throws {
    let value = fixture(rule: .daysAhead(30, releaseTime: LocalTime(hour: 0, minute: 0)), meal: nil,
      day: Self.date("2027-03-14T00:00:00-05:00"))
    let opening = try #require(BookingOpening.all(places: [value.place], stays: [value.stay], planItems: [value.item], now: value.now).first)
    let chicago = try #require(TimeZone(identifier: "America/Chicago"))
    // The row's tile says Friday the 12th, New York's day.
    #expect(plain(BookingRowText.opening(opening, deviceTimeZone: chicago, locale: Locale(identifier: "en_US_POSIX")))
      == "Thursday 11:00 PM (Friday 12:00 AM New York) · for Sun, Mar 14")
  }

  private func fixture(
    rule: BookingWindowRule, meal: Meal?, day: Date? = nil,
    now: Date? = nil, walkInOnly: Bool = false, timeZoneID: String = "America/New_York"
  ) -> (place: Place, stay: Stay, item: StayPlanItem, day: Date, now: Date) {
    let placeID = UUID()
    let stayID = UUID()
    let pinnedDay = day
    let day = pinnedDay ?? Self.date("2027-03-14T00:00:00-05:00")
    let now = now ?? Self.date("2027-01-01T12:00:00-05:00")
    let source = PlaceSource(url: "https://source.example/bookings", quote: "Reservations open thirty days ahead.", at: now)
    let dossier = PlaceDossier(walkInOnly: walkInOnly, sources: .init(bookingURL: source))
    let window = PlaceBookingWindow(rule: rule, timeZoneID: timeZoneID, source: .chat,
      sourceURL: source.url, quote: source.quote, foundAt: now)
    let facts = PlaceFacts(bookingWindow: window, bookingURL: "https://reserve.example/cafe", dossier: dossier)!
    let place = Place(id: placeID, householdID: UUID(), name: "Cafe Sample", latitude: 40.7, longitude: -73.9, facts: facts)
    let stay = Stay(id: stayID, householdID: place.householdID,
      arrivesOn: day, departure: .booked(Self.date("2027-03-16T00:00:00-04:00")))
    let item = StayPlanItem(id: UUID(), stayID: stayID, placeID: placeID, day: pinnedDay, meal: meal)
    return (place, stay, item, day, now)
  }

  /// Times are set with a narrow no-break space before AM and PM.
  private func plain(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{202F}", with: " ")
  }

  private static func date(_ value: String) -> Date {
    ISO8601DateFormatter().date(from: value)!
  }
}
