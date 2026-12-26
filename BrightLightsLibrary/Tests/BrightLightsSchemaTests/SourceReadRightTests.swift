import BrightLightsExtraction
import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing

@Suite(.dependencies { try $0.bootstrapBrightLightsDatabase() })
struct SourceReadRightTests {
  @Dependency(\.defaultDatabase) private var database

  private func registry(_ version: String) throws -> Data {
    try JSONSerialization.data(withJSONObject: [
      "registry_version": version,
      "sources": [["id": "bowery", "name": "Bowery", "source_type": "venue", "area": "NYC",
        "priority": "core", "listing_url": "https://example.com", "registered_hosts": ["example.com"],
        "mode": "manual", "method": "manual", "cadence": "weekly"]]
    ])
  }

  @Test func launchSeedsNewHouseholdsAndUpdatesLocalOnlyHouseholds() async throws {
    let first = try registry("1.5")
    let second = try registry("1.6")
    try await database.write { db in
      try Source.syncAtLaunch(data: first, willSync: true, in: db, sharing: { _ in .private })
      let household = try #require(try Household.fetchOne(db))
      #expect(household.registryVersion == "1.5")
      #expect(try Source.fetchCount(db) == 1)
      try Source.syncAtLaunch(data: second, willSync: false, in: db, sharing: { _ in .private })
      #expect(try Household.find(household.id).fetchOne(db)?.registryVersion == "1.6")
    }
  }

  @Test func lateShowReconciliationKeepsTheReactionAndClearsTheEnd() async throws {
    let json = #"[{"@type":"Event","name":"Invented Late Set","startDate":"2027-01-09T22:30:00-05:00","endDate":"2027-01-10T00:30:00-05:00"}]"#
    let result = try await ExtractionEngine().extract(.json(json), sourceURL: URL(string: "https://example.com")!,
      source: .init(id: "sample"))
    let item = try #require(result.listings.first)
    let data = try registry("1.5")
    try await database.write { db in
      try Source.syncFromRegistry(data: data, in: db, sharing: { _ in .private })
      let source = try #require(try Source.fetchOne(db))
      let start = try #require(ISO8601DateFormatter().date(from: "2027-01-10T03:30:00Z"))
      let row = Listing(id: UUID(), sourceID: source.id,
        stableKey: "sample:2ae39e506f8eb5350401cb65bbfa2d993955f74c2fcb08a6eee48db627dacee5", title: item.title,
        startsAt: start, closesAt: start.addingTimeInterval(7200), rung: .jsonLD, capturedBy: .mac)
      let reaction = Reaction(id: UUID(), listingID: row.id, kind: .booked)
      try Listing.insert { Listing.Draft(row) }.execute(db)
      try Reaction.insert { Reaction.Draft(reaction) }.execute(db)
      let counts = try Listing.reconcile([item], sourceID: source.id, complete: true, now: start, makeID: { UUID() }, in: db)
      #expect(counts.new == 0 && counts.changed == 1)
      #expect(try Listing.find(row.id).fetchOne(db)?.closesAt == nil)
      #expect(try Reaction.find(reaction.id).fetchOne(db)?.listingID == row.id)
    }
  }

  @Test func olderBuildLaunchingBeforeFetchPreservesNewerSource() async throws {
    let old = try registry("1.5")
    let launch = try registry("1.6")
    try await database.write { db in
      try Source.syncFromRegistry(data: old, in: db, sharing: { _ in .private })
      let household = try #require(try Household.fetchOne(db))
      try Source.syncAtLaunch(data: launch, willSync: true, in: db, sharing: { _ in .private })
      #expect(try Household.find(household.id).fetchOne(db)?.registryVersion == "1.5")
      let added = Source(id: UUID(), householdID: household.id, registryID: "imaginary-hall", name: "Imaginary Hall",
        type: "venue", priority: "core", area: "NYC", mode: .manual, method: "manual",
        listingURL: "https://example.com/hall", registeredHosts: "[]", cadence: "weekly")
      try Source.insert { Source.Draft(added) }.execute(db)
      // Simulate the fetched household version.
      try Household.find(household.id).update { $0.registryVersion = #bind("1.7") }.execute(db)
      try Source.syncFromRegistry(data: launch, in: db, sharing: { _ in .private })
      #expect(try Source.find(added.id).fetchOne(db)?.retiredAt == nil)
    }
  }
}
