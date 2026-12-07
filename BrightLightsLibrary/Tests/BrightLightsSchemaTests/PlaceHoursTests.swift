import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import OpeningHoursKit
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct PlaceHoursTests {
  @Dependency(\.defaultDatabase) var database

  @Test func placeHoursRoundTripAndHandSourceDropsWebsiteProvenance() async throws {
    #expect(Meal.allCases.allSatisfy { $0.openingHoursKitMeal?.rawValue == $0.rawValue })
    #expect(OpeningHoursKit.Meal.allCases.allSatisfy { Meal(openingHoursKitMeal: $0)?.rawValue == $0.rawValue })
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    var schedule = WeeklyHours.unknown
    schedule[.monday] = .closed
    schedule[.tuesday] = .open([ServicePeriod(meal: .dinner, interval: OpenInterval(open: 1050, close: 1350))])
    let websiteHours = PlaceHours(hours: schedule, source: .website, sourceURL: "https://invented.example/hours",
      asPrinted: "Tuesday dinner 17:30–22:30", readAt: now)
    let handHours = PlaceHours(hours: schedule, source: .hand, sourceURL: "https://invented.example/hours",
      asPrinted: "should be dropped", readAt: now)
    let place = Place(id: UUID(), householdID: household.id, name: "Invented Cafe", latitude: 40.7,
      longitude: -73.9, hours: websiteHours)

    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      let saved = try #require(try Place.find(place.id).fetchOne(db))
      #expect(saved.hours == websiteHours)
      #expect(handHours.sourceURL == nil)
      #expect(handHours.asPrinted == nil)
      try PlaceOperations.clearHandHours(for: place.id, now: now, in: db)
      #expect(try Place.find(place.id).fetchOne(db)?.hours == websiteHours)
    }
  }

  @Test func setHoursAndClearHandHoursUpdateThePinnedFields() async throws {
    let household = Household(id: UUID())
    let place = Place(id: UUID(), householdID: household.id, name: "Invented Noodle Shop", latitude: 40.7,
      longitude: -73.9)
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let schedule = WeeklyHours(days: [.closed])

    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      try PlaceOperations.setHours(schedule, for: place.id, now: now, in: db)
      let saved = try #require(try Place.find(place.id).fetchOne(db))
      #expect(saved.hours?.source == .hand)
      #expect(saved.hours?.hours == schedule)
      #expect(saved.hours?.sourceURL == nil)
      #expect(saved.hoursReadAt == now)
      #expect(saved.updatedAt == now)

      let clearedAt = now.addingTimeInterval(60)
      try Place.update { $0.hoursCheckedAt = #bind(now) }.where { $0.id.eq(place.id) }.execute(db)
      try PlaceOperations.clearHandHours(for: place.id, now: clearedAt, in: db)
      let cleared = try #require(try Place.find(place.id).fetchOne(db))
      #expect(cleared.hours == nil)
      #expect(cleared.hoursCheckedAt == nil)
      #expect(cleared.updatedAt == clearedAt)
    }
  }
}
