import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct TableOutcomeTests {
  @Dependency(\.defaultDatabase) var database

  @Test func upgradingV23PreservesPlacesAndStartsWithSwitchOff() async throws {
    let legacy = try SQLiteData.defaultDatabase(configuration: Configuration())
    let migrator = BrightLightsDatabaseMigrations.makeMigrator()
    let householdID = UUID(), placeID = UUID()
    try migrator.migrate(legacy, upTo: "Add the apartment v23")
    try await legacy.write { db in
      try db.execute(sql: """
        INSERT INTO households (id, name, createdAt) VALUES ('\(householdID)', 'Household', '2026-12-01 00:00:00');
        INSERT INTO places (id, householdID, name, latitude, longitude, kind, standing, createdAt, updatedAt)
        VALUES ('\(placeID)', '\(householdID)', 'Fixture', 1, 2, 'food', 'toTry.normal',
          '2026-12-01 00:00:00', '2026-12-01 00:00:00');
        """)
    }
    try migrator.migrate(legacy)
    try await legacy.read { db in
      let place = try #require(try Place.fetchAll(db).first)
      #expect(place.id == placeID)
      #expect(place.name == "Fixture")
      #expect(place.triesForTableSince == nil)
      #expect(try TableOutcome.fetchCount(db) == 0)
    }
  }

  @Test func migrationAndSettlements() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = Household(id: UUID())
    let stay = Stay(id: UUID(), householdID: household.id, arrivesOn: now, departure: .open)
    let other = Stay(id: UUID(), householdID: household.id, arrivesOn: now, departure: .open)
    let place = Place(id: UUID(), householdID: household.id, name: "Fixture", latitude: 0, longitude: 0)
    try await database.write { db in
      #expect(Set(try db.columns(in: "tableOutcomes").map(\.name)) == ["id", "stayID", "placeID", "outcome", "authorID", "createdAt", "updatedAt"])
      #expect(try db.indexes(on: "tableOutcomes").contains { $0.columns == ["stayID"] })
      #expect(try db.columns(in: "places").contains { $0.name == "triesForTableSince" })
      try Household.insert { Household.Draft(household) }.execute(db)
      try Stay.insert { [Stay.Draft(stay), Stay.Draft(other)] }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      try TableOperations.setTrying(true, placeID: place.id, now: now, in: db)
      try TableOperations.setTrying(true, placeID: place.id, now: now.addingTimeInterval(10), in: db)
      #expect(try Place.find(place.id).fetchOne(db)?.triesForTableSince == now)
      try TableOperations.gotIt(placeID: place.id, stayID: stay.id, day: now, meal: .dinner, now: now, in: db)
      try TableOperations.gotIt(placeID: place.id, stayID: stay.id, day: now, meal: .lunch, now: now.addingTimeInterval(1), in: db)
      #expect(try TableOutcome.fetchCount(db) == 1)
      #expect(try StayPlanItem.find(StayPlanItem.id(stayID: stay.id, placeID: place.id)).fetchOne(db)?.meal == .lunch)
      try TableOperations.skip(placeID: place.id, stayID: stay.id, now: now.addingTimeInterval(2), in: db)
      #expect(try TableOutcome.fetchOne(db)?.outcome == .skipped)
      #expect(try StayPlanItem.fetchCount(db) == 0)
      try TableOperations.clearOutcome(placeID: place.id, stayID: stay.id, in: db)
      #expect(try StayPlanItem.fetchCount(db) == 0)
      try TableOperations.gotIt(placeID: place.id, stayID: stay.id, day: now, meal: nil, now: now, in: db)
      try TableOperations.clearOutcome(placeID: place.id, stayID: stay.id, in: db)
      #expect(try StayPlanItem.fetchCount(db) == 1)
      try TableOperations.gotIt(placeID: place.id, stayID: stay.id, day: now, meal: nil, now: now, in: db)
      try StayPlanOperations.repin(placeID: place.id, from: stay.id, to: other.id, now: now, in: db)
      #expect(try TableOutcome.fetchCount(db) == 0)
      try TableOperations.setTrying(false, placeID: place.id, now: now, in: db)
      #expect(try Place.find(place.id).fetchOne(db)?.triesForTableSince == nil)
    }
  }

  @Test func mergeAndDeleteOutcomes() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = Household(id: UUID())
    let stays = (0..<2).map { _ in Stay(id: UUID(), householdID: household.id, arrivesOn: now, departure: .open) }
    let kept = Place(id: UUID(), householdID: household.id, name: "Kept", latitude: 0, longitude: 0, triesForTableSince: now)
    let copy = Place(id: UUID(), householdID: household.id, name: "Copy", latitude: 0, longitude: 0, triesForTableSince: now.addingTimeInterval(-10))
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Stay.insert { stays.map(Stay.Draft.init) }.execute(db)
      try Place.insert { [Place.Draft(kept), Place.Draft(copy)] }.execute(db)
      try TableOperations.skip(placeID: kept.id, stayID: stays[0].id, now: now, in: db)
      try TableOperations.gotIt(placeID: copy.id, stayID: stays[0].id, day: now, meal: nil, now: now, in: db)
      try TableOperations.skip(placeID: copy.id, stayID: stays[1].id, now: now, in: db)
      try PlaceOperations.merge(copy.id, into: kept.id, now: now, in: db)
      #expect(try Place.find(kept.id).fetchOne(db)?.triesForTableSince == now.addingTimeInterval(-10))
      #expect(try TableOutcome.fetchAll(db).count == 2)
      #expect(try TableOutcome.find(TableOutcome.id(stayID: stays[0].id, placeID: kept.id)).fetchOne(db)?.outcome == .skipped)
      #expect(try StayPlanItem.find(StayPlanItem.id(stayID: stays[0].id, placeID: kept.id)).fetchOne(db) == nil)
      try PlaceOperations.deletePlace(kept.id, in: db)
      #expect(try TableOutcome.fetchCount(db) == 0)
    }
  }
}
