import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing

@Suite(.serialized, .dependencies {
  try $0.bootstrapBrightLightsDatabase()
  $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
})
@MainActor
struct PlaceRefreshOperationsTests {
  @Dependency(\.defaultDatabase) private var database

  @Test func appliesSelectedLinesAndRecordsDisabledLinesAndRefreshDate() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = Household(id: UUID())
    let source = PlaceSource(url: "https://cafe-invented.example", at: now)
    let facts = try #require(PlaceFacts(businessStatus: .open,
      dossier: .init(sources: .init(businessStatus: source))))
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe Invented", latitude: 0, longitude: 0,
      websiteURL: "https://cafe-invented.example", createdAt: now, updatedAt: now, facts: facts)
    let contract = try contractFor(place, finding: #""status":{"value":"closed","source":"https://cafe-invented.example/status","quote":"Closed."},"price":{"value":2,"source":"https://cafe-invented.example/about","quote":"$$"}"#)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let diff = RefreshDiff.make(contract, current: [place], now: now)
    let enabled = Set(diff.places.flatMap(\.lines).filter { $0.field == .price }.map(\.id))
    let snapshot = try await database.write { db in try PlaceRefreshOperations.apply(contract, enabled: enabled, now: now, in: db) }
    let saved = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    #expect(saved?.facts.businessStatus == .open)
    #expect(saved?.facts.priceLevel == 2)
    #expect(saved?.facts.refreshedAt == now)
    #expect(saved?.facts.dossier.declined.contains(where: { $0.field == "businessStatus" && $0.valueKey == "closed" }) == true,
      "\(String(describing: saved?.facts.dossier.declined))")
    #expect(snapshot.before.count == 1)
  }

  @Test func undoRestoresUntouchedFieldsAndKeepsFieldsEditedAfterAcceptance() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = Household(id: UUID())
    let source = PlaceSource(url: "https://cafe-invented.example", at: now)
    let facts = try #require(PlaceFacts(businessStatus: .open, priceLevel: 1,
      dossier: .init(sources: .init(businessStatus: source, priceLevel: source))))
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe Invented", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now, facts: facts)
    let contract = try contractFor(place, finding: #""status":{"value":"closed","source":"https://cafe-invented.example/status","quote":"Closed."},"price":{"value":2,"source":"https://cafe-invented.example/about","quote":"$$"}"#)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let diff = RefreshDiff.make(contract, current: [place], now: now)
    let snapshot = try await database.write { db in
      try PlaceRefreshOperations.apply(contract, enabled: Set(diff.places.flatMap(\.lines).map(\.id)), now: now, in: db)
    }
    let later = now.addingTimeInterval(60)
    try await database.write { db in
      let updated = try #require(try Place.find(place.id).fetchOne(db))
      var changed = updated.facts
      changed.priceLevel = 3
      changed.dossier.sources.priceLevel = PlaceSource(url: "https://hand-edit.example", at: later)
      try PlaceOperations.setFacts(changed, for: place.id, now: later, in: db)
    }
    let result = try await database.write { db in try PlaceRefreshOperations.undo(snapshot, now: later, in: db) }
    let restored = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    #expect(restored?.facts.businessStatus == .open)
    #expect(restored?.facts.priceLevel == 3)
    #expect(restored?.facts.dossier.declined.isEmpty == true)
    #expect(result.skipped == 1)
    #expect(result.restored > 0)
  }

  private func contractFor(_ place: Place, finding: String) throws -> BLRefreshContract {
    let ref = PlaceRefreshQueue.ref(for: place.id)
    return try BLRefreshContract.decode("{\"places\":[{\"ref\":\"\(ref)\",\"name\":\"Cafe Invented\",\(finding)}]}")
  }
}
