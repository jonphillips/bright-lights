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

  @Test func mergeKeepsTheBookedNightAndDropsASkippedPin() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000), later = now.addingTimeInterval(86_400)
    let household = Household(id: UUID())
    let stays = (0..<3).map { _ in Stay(id: UUID(), householdID: household.id, arrivesOn: now, departure: .open) }
    let kept = Place(id: UUID(), householdID: household.id, name: "Kept", latitude: 0, longitude: 0)
    let copy = Place(id: UUID(), householdID: household.id, name: "Copy", latitude: 0, longitude: 0)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Stay.insert { stays.map(Stay.Draft.init) }.execute(db)
      try Place.insert { [Place.Draft(kept), Place.Draft(copy)] }.execute(db)
      // Only the copy is booked: its night wins over the kept place's plain pin.
      try StayPlanOperations.pin(placeID: kept.id, to: stays[0].id, day: now, meal: .lunch, now: now, in: db)
      try TableOperations.gotIt(placeID: copy.id, stayID: stays[0].id, day: later, meal: .dinner, now: now, in: db)
      let bookedDay = try StayPlanItem.find(StayPlanItem.id(stayID: stays[0].id, placeID: copy.id)).fetchOne(db)?.day
      // Only the copy is skipped: the kept place's pin goes.
      try StayPlanOperations.pin(placeID: kept.id, to: stays[1].id, day: now, now: now, in: db)
      try TableOperations.skip(placeID: copy.id, stayID: stays[1].id, now: now, in: db)
      // Both are booked: the kept place's night wins.
      try TableOperations.gotIt(placeID: kept.id, stayID: stays[2].id, day: now, meal: .lunch, now: now, in: db)
      try TableOperations.gotIt(placeID: copy.id, stayID: stays[2].id, day: later, meal: .dinner, now: now, in: db)
      let keptDay = try StayPlanItem.find(StayPlanItem.id(stayID: stays[2].id, placeID: kept.id)).fetchOne(db)?.day
      try PlaceOperations.merge(copy.id, into: kept.id, now: now, in: db)

      let booked = try StayPlanItem.find(StayPlanItem.id(stayID: stays[0].id, placeID: kept.id)).fetchOne(db)
      #expect(bookedDay != nil)
      #expect(booked?.day == bookedDay)
      #expect(booked?.meal == .dinner)
      #expect(try TableOutcome.find(TableOutcome.id(stayID: stays[0].id, placeID: kept.id)).fetchOne(db)?.outcome == .booked)
      #expect(try StayPlanItem.find(StayPlanItem.id(stayID: stays[1].id, placeID: kept.id)).fetchOne(db) == nil)
      #expect(try TableOutcome.find(TableOutcome.id(stayID: stays[1].id, placeID: kept.id)).fetchOne(db)?.outcome == .skipped)
      let both = try StayPlanItem.find(StayPlanItem.id(stayID: stays[2].id, placeID: kept.id)).fetchOne(db)
      #expect(both?.day == keptDay)
      #expect(both?.meal == .lunch)
    }
  }

  @Test func aSkippedPlaceNeverHasAPin() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = Household(id: UUID())
    let ended = Stay(id: UUID(), householdID: household.id, arrivesOn: now.addingTimeInterval(-30 * 86_400), departure: .open)
    let next = Stay(id: UUID(), householdID: household.id, arrivesOn: now.addingTimeInterval(10 * 86_400), departure: .open)
    let place = Place(id: UUID(), householdID: household.id, name: "Fixture", latitude: 0, longitude: 0)
    let outcomeID = TableOutcome.id(stayID: next.id, placeID: place.id)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Stay.insert { [Stay.Draft(ended), Stay.Draft(next)] }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      // Moving what we didn't get to leaves out a stay already skipped.
      try StayPlanOperations.pin(placeID: place.id, to: ended.id, now: now, in: db)
      try TableOperations.skip(placeID: place.id, stayID: next.id, now: now, in: db)
      #expect(try StayPlanOperations.moveNotGotToNextStay(from: ended.id, visits: [], authorID: nil, now: now, in: db) == 0)
      #expect(try TableOutcome.find(outcomeID).fetchOne(db)?.outcome == .skipped)
      // Pinning it by hand takes the skip back.
      try StayPlanOperations.pin(placeID: place.id, to: next.id, now: now, in: db)
      #expect(try TableOutcome.find(outcomeID).fetchOne(db) == nil)
      // Got it after a skip settles the same row as booked.
      try TableOperations.skip(placeID: place.id, stayID: next.id, now: now, in: db)
      try TableOperations.gotIt(placeID: place.id, stayID: next.id, day: next.arrivesOn, meal: .dinner,
        now: now.addingTimeInterval(1), in: db)
      let outcome = try TableOutcome.find(outcomeID).fetchOne(db)
      #expect(outcome?.outcome == .booked)
      #expect(outcome?.createdAt == now)
      #expect(try StayPlanItem.find(StayPlanItem.id(stayID: next.id, placeID: place.id)).fetchOne(db)?.meal == .dinner)
    }
  }
}
