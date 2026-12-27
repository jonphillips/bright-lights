import BookingWindowKit
import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing

@Suite(.serialized, .dependencies {
  try $0.bootstrapBrightLightsDatabase()
  $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
})
@MainActor
struct BookingRuleEditorModelTests {
  @Dependency(\.defaultDatabase) private var database

  private actor CallCounter {
    private var count = 0
    func increment() { count += 1 }
    func value() -> Int { count }
  }

  @Test func loadsAndSavesEveryRuleKindWithHandSourceAndBookingLink() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let rules: [(BookingWindowRule, BookingRuleKind)] = [
      (.daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 15)), .daysAhead),
      (.sameDayMonthsAhead(2, releaseTime: nil), .sameDayMonthsAhead),
      (.monthly(dayOfMonth: 15, monthsAhead: 3, releaseTime: LocalTime(hour: 10, minute: 20)), .monthly),
      (.fixedDate(LocalDateTime(date: LocalDate(year: 2027, month: 3, day: 14),
        time: LocalTime(hour: 11, minute: 0)!)), .fixedDate),
      (.anyTime, .anyTime),
    ]

    for (rule, expectedKind) in rules {
      let place = try await insertPlace(rule: rule, now: now)
      let model = BookingRuleEditorModel(place: place)
      #expect(model.kind == expectedKind)
      if expectedKind == .daysAhead { #expect(model.daysAhead == 30 && model.hasOpeningTime) }
      if expectedKind == .sameDayMonthsAhead { #expect(model.monthsAhead == 2 && !model.hasOpeningTime) }
      if expectedKind == .monthly { #expect(model.dayOfMonth == 15 && model.monthsAhead == 3 && model.hasOpeningTime) }
      model.bookingURL = "https://book.example/reservations"
      #expect(await model.save())

      let result = try await database.read { db in try Place.find(place.id).fetchOne(db) }
      let saved = try #require(result)
      #expect(saved.facts.bookingWindow?.rule == rule)
      #expect(saved.facts.bookingWindow?.source == .hand)
      #expect(saved.facts.bookingWindow?.quote == nil)
      #expect(saved.facts.bookingWindow?.sourceURL == nil)
      #expect(saved.facts.bookingURL == "https://book.example/reservations")
      #expect(saved.facts.dossier.sources.bookingURL?.url == "https://book.example/reservations")
    }
  }

  @Test func walkInOnlyClearsTheWindowAndKeepsTheBookingLink() async throws {
    let place = try await insertPlace(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)))
    let model = BookingRuleEditorModel(place: place)
    model.kind = .walkInOnly
    #expect(await model.save())
    let result = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    let saved = try #require(result)
    #expect(saved.facts.bookingWindow == nil)
    #expect(saved.bookingWindowEncoded == nil)
    #expect(saved.facts.dossier.walkInOnly)
    #expect(saved.facts.bookingURL == "https://booking.example/place")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    try await database.write { db in
      try PlaceOperations.removeFact(.walkInOnly, for: place.id, now: now, in: db)
    }
    let removed = try await database.read { db in try #require(try Place.find(place.id).fetchOne(db)) }
    #expect(removed.facts.bookingWindow == nil)
    #expect(!removed.facts.dossier.walkInOnly)
    #expect(removed.facts.dossier.declined.contains { $0.field == "walkInOnly" && $0.valueKey == "true" })
  }

  @Test func loadsWalkInOnlyFromTheDossier() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let facts = try #require(PlaceFacts(dossier: PlaceDossier(walkInOnly: true)))
    let place = Place(id: UUID(), householdID: UUID(), name: "Cafe Invented", latitude: 40.7, longitude: -73.9,
      createdAt: now, updatedAt: now, facts: facts)
    let model = BookingRuleEditorModel(place: place)
    #expect(model.kind == .walkInOnly)
  }

  @Test func unchangedRuleKeepsItsTimeZoneWithoutResolvingAgain() async throws {
    let place = try await insertPlace(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)), zone: "Europe/Paris")
    let model = BookingRuleEditorModel(place: place)
    let calls = CallCounter()
    await withDependencies {
      $0.placeTimeZoneClient = PlaceTimeZoneClient(timeZoneID: { _, _ in
        await calls.increment()
        return "Asia/Tokyo"
      })
    } operation: {
      #expect(await model.save())
    }
    let result = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    let saved = try #require(result)
    #expect(saved.facts.bookingWindow?.timeZoneID == "Europe/Paris")
    #expect(await calls.value() == 0)
  }

  @Test func changedRuleUsesResolvedZoneAndFallsBackToNewYork() async throws {
    let place = try await insertPlace(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)), zone: "Europe/Paris")
    let model = BookingRuleEditorModel(place: place)
    model.daysAhead = 45
    await withDependencies {
      $0.placeTimeZoneClient = PlaceTimeZoneClient(timeZoneID: { _, _ in "Asia/Tokyo" })
    } operation: {
      #expect(await model.save())
    }
    let resolvedResult = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    let resolved = try #require(resolvedResult)
    #expect(resolved.facts.bookingWindow?.timeZoneID == "Asia/Tokyo")

    let fallbackPlace = try await insertPlace(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)), zone: "Europe/Paris")
    let fallbackModel = BookingRuleEditorModel(place: fallbackPlace)
    fallbackModel.daysAhead = 45
    await withDependencies {
      $0.placeTimeZoneClient = PlaceTimeZoneClient(timeZoneID: { _, _ in nil })
    } operation: {
      #expect(await fallbackModel.save())
    }
    let fallbackResult = try await database.read { db in try Place.find(fallbackPlace.id).fetchOne(db) }
    let fallback = try #require(fallbackResult)
    #expect(fallback.facts.bookingWindow?.timeZoneID == "America/New_York")
  }

  @Test func fixedDateRoundTripsUsingDeviceCalendarWestOfNewYork() async throws {
    var deviceCalendar = Calendar(identifier: .gregorian)
    deviceCalendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let place = try await insertPlace(
      rule: .fixedDate(LocalDateTime(date: LocalDate(year: 2027, month: 3, day: 14),
        time: LocalTime(hour: 9, minute: 0)!)), zone: "America/New_York", now: now
    )
    let model = BookingRuleEditorModel(place: place, calendar: deviceCalendar)
    #expect(deviceCalendar.component(.day, from: model.opensOn) == 14)
    var picked = DateComponents()
    picked.year = 2027; picked.month = 3; picked.day = 14; picked.hour = 22
    model.opensOn = try #require(deviceCalendar.date(from: picked))
    model.kind = .fixedDate
    await withDependencies {
      $0.date.now = now
      $0.placeTimeZoneClient = PlaceTimeZoneClient(timeZoneID: { _, _ in "America/New_York" })
    } operation: {
      #expect(await model.save())
    }
    let result = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    let saved = try #require(result)
    guard case let .fixedDate(value)? = saved.facts.bookingWindow?.rule else {
      Issue.record("Expected a fixed-date booking rule")
      return
    }
    #expect(value.date == LocalDate(year: 2027, month: 3, day: 14))
  }

  private func insertPlace(rule: BookingWindowRule, zone: String = "America/New_York",
    now: Date = Date(timeIntervalSince1970: 1_800_000_000)) async throws -> Place {
    let household = Household(id: UUID())
    let bookingURL = "https://booking.example/place"
    let dossier = PlaceDossier(sources: .init(bookingURL: PlaceSource(url: bookingURL, at: now)))
    let facts = try #require(PlaceFacts(
      bookingWindow: PlaceBookingWindow(rule: rule, timeZoneID: zone, source: .chat,
        sourceURL: "https://invented.example/booking", quote: "Reservations open 30 days ahead.", foundAt: now),
      bookingURL: bookingURL, dossier: dossier
    ))
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe Invented", latitude: 40.7, longitude: -73.9,
      createdAt: now, updatedAt: now, facts: facts)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    return place
  }
}
