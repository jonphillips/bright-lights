import BrightLightsChecking
import BrightLightsSchema
import BrightLightsTaste
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import BrightLights

@Suite(.serialized, .dependencies {
  $0.uuid = .incrementing
  try $0.bootstrapBrightLightsDatabase()
})
struct ArtistPlaysCheckerTests {
  @Dependency(\.defaultDatabase) var database

  @Test func failedReadsPreserveRowsAndValidFileReconciles() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = Household(id: UUID(), createdAt: now)
    let source = Source(id: UUID(), householdID: household.id, registryID: "venue", name: "Venue",
      type: "venue", priority: "core", area: "NYC", mode: .automated, method: "structured_html",
      listingURL: "https://example.com", registeredHosts: "[]", cadence: "nightly")
    let listing = Listing(id: UUID(), sourceID: source.id, stableKey: "show", title: "Harbor Lights",
      startsAt: now, rung: .adapter, capturedBy: .mac)
    let aliasListing = Listing(id: UUID(), sourceID: source.id, stableKey: "alias", title: "Lantern Room",
      startsAt: now, rung: .adapter, capturedBy: .mac)
    let stored = ArtistPlay(id: UUID(), householdID: household.id, artistKey: "harbor lights", name: "Harbor Lights",
      plays: 5, selectionsYear: nil, replayYear: nil, updatedAt: now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Source.insert { Source.Draft(source) }.execute(db)
      try Listing.insert { [listing, aliasListing].map(Listing.Draft.init) }.execute(db)
      try ArtistPlay.insert { ArtistPlay.Draft(stored) }.execute(db)
    }
    for failure in [Result<Data, ArtistPlaysFileError>.failure(.missing), .success(Data("bad".utf8)),
      .success(Data(#"{"version":2}"#.utf8))] {
      let status = await withDependencies {
        $0.artistPlaysFileClient = ArtistPlaysFileClient { failure }
      } operation: {
        await ArtistPlaysChecker.run(in: database, now: now)
      }
      #expect(status != nil)
      #expect(try await database.read { try ArtistPlay.find(stored.id).fetchOne($0) } == stored)
    }
    let file = ArtistPlaysFile(generatedAt: now, artists: [
      .init(names: ["Harbor Lights", "Lantern Room"], plays: 214, selectionsYears: [2024], replayYears: [])
    ])
    let data = try JSONEncoder().encode(file)
    let status = await withDependencies {
      $0.artistPlaysFileClient = ArtistPlaysFileClient { .success(data) }
    } operation: {
      await ArtistPlaysChecker.run(in: database, now: now.addingTimeInterval(1))
    }
    #expect(status == .matched(count: 1, generatedAt: now))
    let updated = try await database.read { try ArtistPlay.find(stored.id).fetchOne($0) }
    #expect(updated?.plays == 214)
    #expect(updated?.selectionsYear == 2024)
    #expect(try await database.read { try ArtistPlay.canonical.fetchAll($0).count } == 2)
  }
}
