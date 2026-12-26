import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import MapKit
import SQLiteData
import Testing

@Suite(.serialized, .dependencies {
  try $0.bootstrapBrightLightsDatabase()
  $0.date.now = Date(timeIntervalSince1970: 1000)
})
@MainActor
struct PlaceKindRepairTests {
  @Dependency(\.defaultDatabase) private var database

  private actor Calls {
    var identifiers: [String] = []
    func record(_ identifier: String) -> Int {
      identifiers.append(identifier)
      return identifiers.filter { $0 == identifier }.count
    }
  }

  @Test func reviewsOnlyMappedPlacesAndRetriesFailures() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 100)
    let places = [
      Place(id: UUID(), householdID: household.id, name: "A", latitude: 0, longitude: 0,
        mapItemIdentifier: "food", createdAt: now, updatedAt: now),
      Place(id: UUID(), householdID: household.id, name: "B", latitude: 0, longitude: 0,
        mapItemIdentifier: "edited", createdAt: now, updatedAt: now.addingTimeInterval(1)),
      Place(id: UUID(), householdID: household.id, name: "C", latitude: 0, longitude: 0,
        mapItemIdentifier: "other", createdAt: now, updatedAt: now),
      Place(id: UUID(), householdID: household.id, name: "D", latitude: 0, longitude: 0,
        mapItemIdentifier: "failure", createdAt: now, updatedAt: now),
      Place(id: UUID(), householdID: household.id, name: "E", latitude: 0, longitude: 0),
    ]
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { places.map(Place.Draft.init) }.execute(db)
    }
    let calls = Calls()
    await withDependencies {
      $0.continuousClock = ImmediateClock()
      $0.placeCategoryClient = PlaceCategoryClient { id in
        let count = await calls.record(id)
        if id == "failure" && count == 1 { throw URLError(.unknown) }
        if id == "other" { return nil }
        if id == "food" && count == 1 {
          throw NSError(domain: MKErrorDomain, code: Int(MKError.loadingThrottled.rawValue))
        }
        return MKPointOfInterestCategory.restaurant.rawValue
      }
    } operation: {
      let model = PlaceKindRepairModel()
      await model.load()
      #expect(model.rows.count == 2)
      #expect(model.selectedCount == 1)
      #expect(model.otherCount == 1)
      #expect(model.failures.count == 1)
      await model.load()
      #expect(model.rows.count == 3)
      #expect(model.failures.isEmpty)
      #expect(await calls.identifiers.filter { $0 == "food" }.count == 2)
      #expect(await calls.identifiers.filter { $0 == "failure" }.count == 2)
      model.select(false, id: places[0].id)
      await model.apply()
      #expect(model.changedCount == 1)
    }
    let saved = try await database.read { db in try Place.fetchAll(db) }
    #expect(saved.first { $0.id == places[0].id }?.kind == .other)
    #expect(saved.first { $0.id == places[1].id }?.kind == .other)
    #expect(saved.first { $0.id == places[3].id }?.kind == .food)
  }

  @Test func returningToTheScreenDoesNotDuplicateRows() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 100)
    let place = Place(id: UUID(), householdID: household.id, name: "A", latitude: 0, longitude: 0,
      mapItemIdentifier: "food", createdAt: now, updatedAt: now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    await withDependencies {
      $0.continuousClock = ImmediateClock()
      $0.placeCategoryClient = PlaceCategoryClient { _ in MKPointOfInterestCategory.restaurant.rawValue }
    } operation: {
      let model = PlaceKindRepairModel()
      await model.load()
      model.select(false, id: place.id)
      await model.load()
      #expect(model.rows.count == 1)
      #expect(model.selectedCount == 0)
      await model.apply()
    }
    let saved = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    #expect(saved?.kind == .other)
  }

  @Test func throttlingWaitsThirtySecondsAndRetriesOnlyOnce() async throws {
    let household = Household(id: UUID())
    let other = Place(id: UUID(), householdID: household.id, name: "A", latitude: 0, longitude: 0,
      mapItemIdentifier: "throttled")
    let known = Place(id: UUID(), householdID: household.id, name: "B", latitude: 0, longitude: 0,
      mapItemIdentifier: "known", kind: .food)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { [other, known].map(Place.Draft.init) }.execute(db)
    }
    let clock = TestClock<Duration>()
    let calls = Calls()
    await withDependencies {
      $0.continuousClock = clock
      $0.placeCategoryClient = PlaceCategoryClient { id in
        _ = await calls.record(id)
        throw NSError(domain: MKErrorDomain, code: Int(MKError.loadingThrottled.rawValue))
      }
    } operation: {
      let model = PlaceKindRepairModel()
      let task = Task { await model.load() }
      while await calls.identifiers.isEmpty { await Task.yield() }
      await clock.advance(by: .zero)
      await clock.advance(by: .seconds(29))
      #expect(await calls.identifiers == ["throttled"])
      #expect(model.isLookingUp)
      await clock.advance(by: .seconds(1))
      await task.value
      #expect(await calls.identifiers == ["throttled", "throttled"])
      #expect(model.failures.map(\.id) == [other.id])
    }
  }

  @Test func keepsKindChangedWhileReviewWasOpen() async throws {
    let household = Household(id: UUID())
    let place = Place(id: UUID(), householdID: household.id, name: "Example", latitude: 0, longitude: 0,
      mapItemIdentifier: "example")
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    await withDependencies {
      $0.placeCategoryClient = PlaceCategoryClient { _ in MKPointOfInterestCategory.restaurant.rawValue }
    } operation: {
      let model = PlaceKindRepairModel()
      await model.load()
      try? await database.write { db in
        try Place.find(place.id).update { $0.kind = #bind(PlaceKind.coffee) }.execute(db)
      }
      await model.apply()
      #expect(model.changedCount == 0)
    }
    let saved = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    #expect(saved?.kind == .coffee)
  }
}
