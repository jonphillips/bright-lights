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
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let original = try #require(Source.fetchAll(db).first)
      let duplicate = Source(id: UUID(), householdID: original.householdID, registryID: original.registryID,
        name: original.name, type: original.type, priority: original.priority, area: original.area,
        mode: original.mode, method: original.method, listingURL: original.listingURL,
        startPageURL: "https://invented.example/calendar", flaggedAt: Date(timeIntervalSince1970: 100), flagNote: "Check this",
        registeredHosts: original.registeredHosts, cadence: original.cadence,
        capturePages: CapturePage.encode([.init(title: "Page 2", url: "https://invented.example/2")]),
        createdAt: original.createdAt.addingTimeInterval(60))
      try Source.insert { Source.Draft(duplicate) }.execute(db)
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let saved = try #require(try Source.find(original.id).fetchOne(db))
      #expect(saved.startPageURL == duplicate.startPageURL)
      #expect(saved.capturePageList == duplicate.capturePageList)
      #expect(saved.flaggedAt == duplicate.flaggedAt)
      #expect(saved.flagNote == duplicate.flagNote)
      #expect(try Source.find(duplicate.id).fetchOne(db) == nil)
    }
  }

  @Test func survivorKeepsItsPagesAndFlag() async throws {
    try await database.write { db in
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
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
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let saved = try #require(try Source.find(original.id).fetchOne(db))
      #expect(saved.startPageURL == "https://invented.example/first")
      #expect(saved.capturePageList == [first, second])
      #expect(saved.flagNote == "Original")
    }
  }

  @Test func sourceSeedIsStableForHouseholdAndRegistryID() {
    let household = UUID()
    #expect(Source.seededID(householdID: household, registryID: "hall") == Source.seededID(householdID: household, registryID: "hall"))
    #expect(Source.seededID(householdID: household, registryID: "hall") != Source.seededID(householdID: household, registryID: "cafe"))
    #expect(Source.seededID(householdID: household, registryID: "hall") != Source.seededID(householdID: UUID(), registryID: "hall"))
  }
}
