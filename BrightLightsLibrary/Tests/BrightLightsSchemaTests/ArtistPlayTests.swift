import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct ArtistPlayTests {
  @Dependency(\.defaultDatabase) var database

  @Test func sharingStatesOmitsHouseholdsWithoutMetadata() async throws {
    try await database.read { db in
      let states = try Household.sharingStates(in: db)
      #expect(states.isEmpty)
    }
  }

  @Test func canonicalUsesTheHouseholdAndArtistIndex() async throws {
    try await database.read { db in
      let name = "index_artistPlays_on_householdID_and_artistKey"
      #expect(try db.indexes(on: "artistPlays").contains {
        $0.name == name && $0.columns == ["householdID", "artistKey", "id"]
      })
      #expect(try db.indexes(on: "artistPlays").contains { $0.name == "index_artistPlays_on_householdID" })
      let sql = ArtistPlay.canonical.query.debugDescription
      let plan = try Row.fetchAll(db, sql: "EXPLAIN QUERY PLAN \(sql)")
      #expect(plan.contains { ($0["detail"] as String).contains(name) })
    }
  }

  @Test func reconcilesOnlyTheHouseholdAndKeepsUnchangedRows() async throws {
    let household = Household(id: UUID())
    let other = Household(id: UUID())
    let first = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let duplicate = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    let inserted = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
    let now = Date(timeIntervalSince1970: 100)
    let later = now.addingTimeInterval(10)
    let row = ArtistPlay(id: first, householdID: household.id, artistKey: "moon", name: "Moon", plays: 5,
      selectionsYear: nil, replayYear: nil, updatedAt: now)
    let extra = ArtistPlay(id: duplicate, householdID: household.id, artistKey: "moon", name: "Moon", plays: 6,
      selectionsYear: nil, replayYear: nil, updatedAt: now)
    let foreign = ArtistPlay(id: UUID(), householdID: other.id, artistKey: "moon", name: "Other Moon", plays: 9,
      selectionsYear: nil, replayYear: nil, updatedAt: now)
    try await database.write { db in
      try Household.insert { [household, other].map(Household.Draft.init) }.execute(db)
      try ArtistPlay.insert { [row, extra, foreign].map(ArtistPlay.Draft.init) }.execute(db)
      #expect(try ArtistPlay.canonical.fetchAll(db).count == 2)
      let unchanged = ArtistPlayOperations.Match(key: "moon", name: "Moon", plays: 5, selectionsYear: nil, replayYear: nil)
      let new = ArtistPlayOperations.Match(key: "sun", name: "Sun", plays: 30, selectionsYear: 2024, replayYear: 2025)
      let changes = try ArtistPlayOperations.apply([unchanged, new], householdID: household.id, now: later,
        makeID: { inserted }, in: db)
      #expect(changes.inserted == 1)
      #expect(changes.updated == 0)
      #expect(changes.deleted == 1)
      #expect(try ArtistPlay.find(first).fetchOne(db)?.updatedAt == now)
      #expect(try ArtistPlay.find(duplicate).fetchOne(db) == nil)
      #expect(try ArtistPlay.find(foreign.id).fetchOne(db) == foreign)

      let changed = ArtistPlayOperations.Match(key: "moon", name: "Moon", plays: 7, selectionsYear: 2023, replayYear: nil)
      let next = try ArtistPlayOperations.apply([changed], householdID: household.id, now: later,
        makeID: { UUID() }, in: db)
      #expect(next.inserted == 0)
      #expect(next.updated == 1)
      #expect(next.deleted == 1)
      #expect(try ArtistPlay.find(first).fetchOne(db)?.updatedAt == later)
      #expect(try ArtistPlay.find(first).fetchOne(db)?.plays == 7)
      #expect(try ArtistPlay.find(inserted).fetchOne(db) == nil)
      #expect(try ArtistPlay.find(foreign.id).fetchOne(db) == foreign)
    }
  }
}
