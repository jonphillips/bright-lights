import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct SourceConvergenceTests {
  @Dependency(\.defaultDatabase) private var database

  @Test func convergingADuplicateSourceKeepsJonsSourceFixes() async throws {
    try await database.write { db in
      try Source.syncFromRegistry(data: Self.registry(name: "Hall"), in: db, sharing: { _ in .private })
      let original = try #require(Source.fetchAll(db).first)
      let duplicate = Source(id: UUID(), householdID: original.householdID, registryID: original.registryID,
        name: original.name, type: original.type, priority: original.priority, area: original.area,
        mode: original.mode, method: original.method, listingURL: original.listingURL,
        startPageURL: "https://invented.example/calendar", flaggedAt: Date(timeIntervalSince1970: 100), flagNote: "Check this",
        registeredHosts: original.registeredHosts, cadence: original.cadence,
        capturePages: CapturePage.encode([.init(title: "Page 2", url: "https://invented.example/2")]),
        createdAt: original.createdAt.addingTimeInterval(60))
      try Source.insert { Source.Draft(duplicate) }.execute(db)
      try Source.syncFromRegistry(data: Self.registry(name: "Renamed Hall", version: "1.8"), in: db, sharing: { _ in .private })
      let saved = try #require(try Source.find(original.id).fetchOne(db))
      #expect(saved.name == "Renamed Hall")
      #expect(saved.startPageURL == duplicate.startPageURL)
      #expect(saved.capturePageList == duplicate.capturePageList)
      #expect(saved.flaggedAt == duplicate.flaggedAt)
      #expect(saved.flagNote == duplicate.flagNote)
      #expect(try Source.find(duplicate.id).fetchOne(db) == nil)
    }
  }

  @Test func survivorKeepsItsPagesAndFlag() async throws {
    try await database.write { db in
      try Source.syncFromRegistry(data: Self.registry(name: "Hall"), in: db, sharing: { _ in .private })
      let original = try #require(Source.fetchAll(db).first)
      let first = CapturePage(title: "First", url: "https://invented.example/1")
      let second = CapturePage(title: "Second", url: "https://invented.example/2")
      try Source.find(original.id).update {
        $0.startPageURL = #bind("https://invented.example/first")
        $0.capturePages = #bind(CapturePage.encode([first]))
        $0.flaggedAt = #bind(original.createdAt)
        $0.flagNote = #bind("Original")
      }.execute(db)
      let duplicate = Source(id: UUID(), householdID: original.householdID, registryID: original.registryID,
        name: original.name, type: original.type, priority: original.priority, area: original.area,
        mode: original.mode, method: original.method, listingURL: original.listingURL,
        startPageURL: "https://invented.example/second", flaggedAt: .now, flagNote: "Duplicate",
        registeredHosts: original.registeredHosts, cadence: original.cadence,
        capturePages: CapturePage.encode([first, second]), createdAt: original.createdAt.addingTimeInterval(60))
      try Source.insert { Source.Draft(duplicate) }.execute(db)
      try Source.syncFromRegistry(data: Self.registry(name: "Hall"), in: db, sharing: { _ in .private })
      let saved = try #require(try Source.find(original.id).fetchOne(db))
      #expect(saved.startPageURL == "https://invented.example/first")
      #expect(saved.capturePageList == [first, second])
      #expect(saved.flagNote == "Original")
    }
  }

  @Test func sourceSeedIsStableForHouseholdAndRegistryID() async throws {
    let householdID = UUID()
    let first = try SQLiteData.defaultDatabase(configuration: Configuration())
    let second = try SQLiteData.defaultDatabase(configuration: Configuration())
    for db in [first, second] {
      try BrightLightsDatabaseMigrations.makeMigrator().migrate(db)
      try await db.write { connection in
        try Household.insert { Household.Draft(Household(id: householdID)) }.execute(connection)
        try Source.syncFromRegistry(data: Self.registry(name: "Hall"), in: connection, sharing: { _ in .private })
      }
    }
    let firstID = try await first.read { try Source.fetchAll($0).first?.id }
    let secondID = try await second.read { try Source.fetchAll($0).first?.id }
    #expect(firstID != nil)
    #expect(firstID == secondID)
  }

  private static func registry(name: String, version: String = "1.7") throws -> Data {
    try JSONSerialization.data(withJSONObject: ["registry_version": version, "sources": [
      ["id": "invented-hall", "name": name, "source_type": "venue", "area": "NYC", "priority": "core",
        "listing_url": "https://invented-hall.example/events", "registered_hosts": ["invented-hall.example"],
        "mode": "manual", "method": "manual", "cadence": "weekly"] as [String: Any],
    ]])
  }
}
