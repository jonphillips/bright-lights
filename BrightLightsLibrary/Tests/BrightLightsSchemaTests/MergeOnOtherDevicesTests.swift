import Dependencies
import DependenciesTestSupport
import Foundation
import BrightLightsSchema
import GRDB
import SQLiteData
import Testing

/// Replays what one device's write sends (its metadata's changed and deleted rows) on a second device, in the order
/// SyncEngine.handleFetchedRecordZoneChanges uses: every save first (parents before children), then the deletions (children before parents).
@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct MergeOnOtherDevicesTests {
  @Dependency(\.defaultDatabase) var database

  private static let parentFirst = ["households", "sources", "stays", "places", "listings", "stayPlanItems",
    "placeVisits", "reactions", "tasteRecords", "placeFacets", "placeLabels", "placeLenses", "placeLensShelves"]

  private func otherDevice() throws -> DatabaseQueue {
    let other = try DatabaseQueue()
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(other)
    return other
  }

  private struct Record: Sendable {
    var columns: [String]
    var values: [DatabaseValue]
    var id: String { String.fromDatabaseValue(values[columns.firstIndex(of: "id")!])!.lowercased() }
  }

  private func rows(_ table: String) async throws -> [Record] {
    try await database.read { db in
      try Row.fetchAll(db, sql: "SELECT * FROM \"\(table)\"").map {
        Record(columns: Array($0.columnNames), values: Array($0.databaseValues))
      }
    }
  }

  private func insert(_ row: Record, into table: String, _ db: Database) throws {
    let columns = row.columns
    let assignments = columns.map { "\"\($0)\" = excluded.\"\($0)\"" }.joined(separator: ", ")
    try db.execute(sql: """
      INSERT INTO "\(table)" (\(columns.map { "\"\($0)\"" }.joined(separator: ", ")))
      VALUES (\(columns.map { _ in "?" }.joined(separator: ", ")))
      ON CONFLICT("id") DO UPDATE SET \(assignments)
      """, arguments: StatementArguments(row.values))
  }

  private func copyEverything(to other: DatabaseQueue) async throws {
    for table in Self.parentFirst {
      let rows = try await rows(table)
      try await other.write { db in for row in rows { try insert(row, into: table, db) } }
    }
  }

  private struct Sent: Sendable { var type: String; var id: String; var deleted: Bool }

  private func metadataTimes() async throws -> [String: Int64] {
    try await database.read { db in
      Dictionary(uniqueKeysWithValues: try SyncMetadata.fetchAll(db).map {
        ("\($0.id.recordPrimaryKey):\($0.recordType)", $0.userModificationTime)
      })
    }
  }

  private func sent(since before: [String: Int64]) async throws -> [Sent] {
    try await database.read { db in
      let deleted = Set(try SyncMetadata.where { $0._isDeleted }.fetchAll(db)
        .map { "\($0.id.recordPrimaryKey):\($0.recordType)" })
      return try SyncMetadata.fetchAll(db).compactMap { item in
        let key = "\(item.id.recordPrimaryKey):\(item.recordType)"
        if deleted.contains(key) { return Sent(type: item.recordType, id: item.id.recordPrimaryKey, deleted: true) }
        guard before[key] != item.userModificationTime else { return nil }
        return Sent(type: item.recordType, id: item.id.recordPrimaryKey, deleted: false)
      }
    }
  }

  private func receive(_ changes: [Sent], on other: DatabaseQueue) async throws {
    for table in Self.parentFirst {
      let ids = Set(changes.filter { !$0.deleted && $0.type == table }.map(\.id))
      let rows = try await rows(table).filter { ids.contains($0.id) }
      try await other.write { db in for row in rows { try insert(row, into: table, db) } }
    }
    for table in Self.parentFirst.reversed() {
      let ids = changes.filter { $0.deleted && $0.type == table }.map(\.id)
      try await other.write { db in
        for id in ids { try db.execute(sql: "DELETE FROM \"\(table)\" WHERE \"id\" = ?", arguments: [id]) }
      }
    }
  }

  private func registry(_ ids: [String], version: String) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["registry_version": version, "sources": ids.map { id in
      ["id": id, "name": id, "source_type": "venue", "area": "NYC", "priority": "core",
        "listing_url": "https://\(id).example/events", "registered_hosts": ["\(id).example"], "mode": "manual",
        "method": "manual", "cadence": "weekly"] as [String: Any]
    }])
  }

  private func source(_ registryID: String, householdID: UUID, createdAt: Date) -> Source {
    Source(id: UUID(), householdID: householdID, registryID: registryID, name: registryID, type: "venue",
      priority: "core", area: "NYC", mode: .manual, method: "manual",
      listingURL: "https://\(registryID).example/events", registeredHosts: "[\"\(registryID).example\"]",
      cadence: "weekly", createdAt: createdAt)
  }

  @Test func convergingADuplicateSourceKeepsReactionsOnTheOtherDevices() async throws {
    let data = try registry(["imaginary-hall"], version: "1.7")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let reactionID = UUID()
    try await database.write { db in
      let household = try Household.ensureDefault(in: db, sharing: { _ in .private }, now: now)
      // The Mac's copy, which the nightly check filled and Jon reacted to.
      let macs = source("imaginary-hall", householdID: household.id, createdAt: now.addingTimeInterval(60))
      try Source.insert { Source.Draft(macs) }.execute(db)
      let listing = Listing(id: UUID(), sourceID: macs.id, stableKey: "imaginary-hall:show", title: "Invented Show",
        startsAt: now.addingTimeInterval(864_000), rung: .adapter, capturedBy: .mac)
      try Listing.insert { Listing.Draft(listing) }.execute(db)
      try Reaction.upsertForListing(
        Reaction(id: reactionID, listingID: listing.id, kind: .booked, updatedAt: now), in: db)
      // The iPad's older copy, made offline and uploaded late.
      try Source.insert {
        Source.Draft(source("imaginary-hall", householdID: household.id, createdAt: now))
      }.execute(db)
    }
    let phone = try otherDevice()
    try await copyEverything(to: phone)
    let before = try await metadataTimes()

    try await database.write { db in try Source.syncFromRegistry(data: data, in: db, sharing: { _ in .private }) }

    let changes = try await sent(since: before)
    #expect(try await database.read { try Reaction.fetchCount($0) } == 1)
    let survivorID = try await database.read { db in
      try #require(try Source.fetchOne(db)).id
    }
    try await receive(changes, on: phone)
    #expect(try await phone.read { try Source.fetchAll($0).map(\.id) } == [survivorID])
    #expect(try await phone.read { try Listing.fetchAll($0).map(\.sourceID) } == [survivorID])
    #expect(try await phone.read { try Listing.fetchCount($0) } == 1)
    #expect(try await phone.read { try Reaction.fetchAll($0).map(\.id) } == [reactionID])
  }

  @Test func mergingTwoPrivateHouseholdsKeepsVisitsOnTheOtherDevices() async throws {
    let old = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 1))
    let new = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 2))
    try await database.write { db in
      try Household.insert { Household.Draft(old); Household.Draft(new) }.execute(db)
      let place = Place(id: UUID(), householdID: new.id, name: "Invented Diner", latitude: 40.7, longitude: -73.9)
      try Place.insert { Place.Draft(place) }.execute(db)
      try PlaceVisit.insert { PlaceVisit.Draft(PlaceVisit(id: UUID(), placeID: place.id, day: .now)) }.execute(db)
    }
    let phone = try otherDevice()
    try await copyEverything(to: phone)
    let before = try await metadataTimes()
    try await database.write { db in _ = try Household.ensureDefault(in: db, sharing: { _ in .private }) }
    let changes = try await sent(since: before)
    #expect(try await database.read { try PlaceVisit.fetchCount($0) } == 1)
    try await receive(changes, on: phone)
    #expect(try await phone.read { try Household.fetchAll($0).map(\.id) } == [old.id])
    #expect(try await phone.read { try Place.fetchAll($0).map(\.householdID) } == [old.id])
    #expect(try await phone.read { try Place.fetchCount($0) } == 1)
    #expect(try await phone.read { try PlaceVisit.fetchCount($0) } == 1)
  }
}
