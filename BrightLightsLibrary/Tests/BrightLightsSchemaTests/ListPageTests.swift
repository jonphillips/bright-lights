import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import MapPlacesKit
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct ListPageTests {
  @Dependency(\.defaultDatabase) private var database

  @Test func migrationAddsNullablePage() async throws {
    try await database.read { db in
      let column = try #require(try db.columns(in: "placeListEntries").first { $0.name == "pageURL" })
      #expect(!column.isNotNull)
    }
  }

  @Test func migrationLeavesExistingEntriesOnTheirListsPage() async throws {
    let legacyDatabase = try SQLiteData.defaultDatabase(configuration: Configuration())
    let migrator = BrightLightsDatabaseMigrations.makeMigrator()
    let householdID = UUID()
    let listID = UUID()
    try migrator.migrate(legacyDatabase, upTo: "Add crowd lists v20")
    try await legacyDatabase.write { db in
      try db.execute(sql: """
        INSERT INTO households (id, name, createdAt)
        VALUES ('\(householdID.uuidString)', 'Household', '2026-12-01 00:00:00');
        INSERT INTO placeLists (id, householdID, title, pageURL, importedAt, createdAt, updatedAt)
        VALUES ('\(listID.uuidString)', '\(householdID.uuidString)', 'Guide', 'https://example.com/a',
          '2026-12-01 00:00:00', '2026-12-01 00:00:00', '2026-12-01 00:00:00');
        INSERT INTO placeListEntries (id, listID, placeID, nameAsListed, firstSeenOn, createdAt, updatedAt)
        VALUES ('\(UUID().uuidString)', '\(listID.uuidString)', '\(UUID().uuidString)', 'Cafe',
          '2026-12-01 00:00:00', '2026-12-01 00:00:00', '2026-12-01 00:00:00');
        """)
    }
    try migrator.migrate(legacyDatabase)
    let entries = try await legacyDatabase.read { db in try PlaceListEntry.fetchAll(db) }
    #expect(entries.count == 1)
    #expect(entries.first?.pageURL == nil)
  }

  @Test func convergeKeepsEachEntrysPage() async throws {
    let household = Household(id: UUID())
    let day1 = Date(timeIntervalSince1970: 100)
    let day2 = Date(timeIntervalSince1970: 200)
    let older = PlaceList(id: UUID(), householdID: household.id, title: "Guide", pageURL: "https://example.com/a",
      importedAt: day1, createdAt: day1, updatedAt: day1)
    let newer = PlaceList(id: UUID(), householdID: household.id, title: "Copy", pageURL: "https://example.com/a/",
      importedAt: day2, createdAt: day2, updatedAt: day2)
    let shared = UUID()
    let movedPlace = UUID()
    let kept = PlaceListEntry(id: UUID(), listID: older.id, placeID: shared, rank: 1, nameAsListed: "Shared",
      firstSeenOn: day1, createdAt: day1, updatedAt: day1)
    let coalesced = PlaceListEntry(id: UUID(), listID: newer.id, placeID: shared, rank: 1, nameAsListed: "Shared",
      firstSeenOn: day2, createdAt: day2, updatedAt: day2, pageURL: "https://example.com/b")
    let moved = PlaceListEntry(id: UUID(), listID: newer.id, placeID: movedPlace, rank: 2, nameAsListed: "Moved",
      firstSeenOn: day2, createdAt: day2, updatedAt: day2, pageURL: "https://example.com/b")
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceList.insert { [older, newer].map(PlaceList.Draft.init) }.execute(db)
      try PlaceListEntry.insert { [kept, coalesced, moved].map(PlaceListEntry.Draft.init) }.execute(db)
      try PlaceListOperations.converge(householdID: household.id, now: day2, in: db)
      let entries = try PlaceListEntry.fetchAll(db)
      #expect(entries.allSatisfy { $0.listID == older.id })
      #expect(entries.first { $0.placeID == shared }?.pageURL == "https://example.com/b")
      #expect(entries.first { $0.placeID == movedPlace }?.pageURL == "https://example.com/b")
    }
  }

  @Test func pagesIdentifyTheirOldestListEvenAfterEntriesLeave() {
    let household = UUID()
    let now = Date(timeIntervalSince1970: 1)
    let first = PlaceList(id: UUID(), householdID: household, title: "First", pageURL: "https://example.com/a/",
      importedAt: now, createdAt: now, updatedAt: now)
    let second = PlaceList(id: UUID(), householdID: household, title: "Second", pageURL: "https://example.com/c",
      importedAt: now, createdAt: now.addingTimeInterval(1), updatedAt: now)
    let entry = PlaceListEntry(id: UUID(), listID: first.id, placeID: UUID(), rank: 1, nameAsListed: "Cafe",
      firstSeenOn: now, leftOn: now, createdAt: now, updatedAt: now, pageURL: "https://example.com/b")
    let other = PlaceListEntry(id: UUID(), listID: second.id, placeID: UUID(), rank: 2, nameAsListed: "Bar",
      firstSeenOn: now, createdAt: now, updatedAt: now, pageURL: "https://example.com/b")
    #expect(PlaceListPages.list(for: "https://EXAMPLE.com/a?x=1", lists: [second, first], entries: [entry]) == first)
    #expect(PlaceListPages.list(for: "https://example.com/b/?x=1#top", lists: [second, first], entries: [other, entry]) == first)
    #expect(PlaceListPages.list(for: "https://example.com/missing", lists: [first], entries: [entry]) == nil)
    #expect(PlaceListPages.page(of: entry, in: first) == "https://example.com/b")
  }

  @Test func importingAndMovingPagesReconcilesOnlyThePageRead() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func row(_ name: String) -> PlaceListImportEntry {
      PlaceListImportEntry(place: MapPlace(id: UUID(), name: name, latitude: 40.7, longitude: -73.9,
        mapItemIdentifier: "lantern-\(name)"), kind: .food, rank: 1, nameAsListed: name)
    }
    let a = [row("One"), row("Two"), row("Three")]
    let b = [row("Four"), row("Five")]
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      func read(_ page: String, _ rows: [PlaceListImportEntry], target: UUID? = nil) throws -> PlaceListImportResult {
        try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Lantern Guide",
          publisher: "Lantern", pageURL: "https://example.com/\(page)", addingTo: target, entries: rows,
          now: now, ids: UUID.init, in: db)
      }
      let first = try read("a", a)
      let added = try read("b", b, target: first.list.id)
      #expect(added.list.id == first.list.id)
      #expect(added.list.pageURL == "https://example.com/a")
      #expect(added.addedCount == 2)
      let entries = try PlaceListEntry.fetchAll(db)
      #expect(entries.count == 5)
      #expect(entries.filter { $0.pageURL == nil }.count == 3)
      #expect(entries.filter { $0.pageURL == "https://example.com/b" }.count == 2)
      #expect(try read("a", a).leftCount == 0)
      #expect(try read("a", Array(a.prefix(2))).leftCount == 1)
      let otherPage = try PlaceListEntry.fetchAll(db).filter { $0.pageURL == "https://example.com/b" }
      #expect(Set(otherPage.map(\.nameAsListed)) == ["Four", "Five"])
      #expect(otherPage.allSatisfy { $0.leftOn == nil })
      #expect(try read("b", b).list.id == first.list.id)
      #expect(try read("b", b + [a[0]]).updatedCount == 3)
      #expect(try read("a", [a[1]]).leftCount == 0)
      let moved = try #require(try PlaceListEntry.fetchAll(db).first { $0.nameAsListed == "One" })
      #expect(moved.pageURL == "https://example.com/b")
      #expect(moved.leftOn == nil)
      #expect(try PlaceList.fetchAll(db).count == 1)
    }
  }

  @Test func invalidTargetsCreateNewListsAndCrowdEntriesHaveNoPage() async throws {
    let household = Household(id: UUID())
    let other = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let row = PlaceListImportEntry(place: MapPlace(id: UUID(), name: "Cafe", latitude: 40.7, longitude: -73.9,
      mapItemIdentifier: "lantern-cafe"), kind: .coffee, rank: 1, nameAsListed: "Cafe")
    try await database.write { db in
      try Household.insert { [household, other].map(Household.Draft.init) }.execute(db)
      func read(_ owner: UUID, _ page: String, target: UUID? = nil, kind: PlaceListImportKind = .published) throws -> PlaceListImportResult {
        try PlaceListOperations.importList(householdID: owner, listID: UUID(), title: "List", publisher: nil,
          pageURL: "https://example.com/\(page)", addingTo: target, entries: [row], kind: kind,
          now: now, ids: UUID.init, in: db)
      }
      let crowd = try read(household.id, "crowd", kind: .crowd(.whole))
      let foreign = try read(other.id, "foreign")
      #expect(try read(household.id, "new", target: crowd.list.id).list.id != crowd.list.id)
      #expect(try read(household.id, "another", target: foreign.list.id).list.id != foreign.list.id)
      let again = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Ignored",
        publisher: nil, pageURL: "https://example.com/crowd", entries: [], kind: .crowd(.partial),
        now: now, ids: UUID.init, in: db)
      #expect(again.leftCount == 0)
      let entries = try PlaceListEntry.where { $0.listID.eq(crowd.list.id) }.fetchAll(db)
      #expect(entries.count == 1)
      #expect(entries.first?.pageURL == nil)
      #expect(entries.first?.leftOn == nil)
    }
  }
}
