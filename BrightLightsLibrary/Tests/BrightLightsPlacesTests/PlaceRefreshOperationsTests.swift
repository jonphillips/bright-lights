import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import OpeningHoursKit
import SQLiteData
import Testing

@Suite(.serialized, .dependencies {
  try $0.bootstrapBrightLightsDatabase()
  $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
})
@MainActor
struct PlaceRefreshOperationsTests {
  @Dependency(\.defaultDatabase) private var database

  @Test func partialRefreshDoesNotRenewAnOldWalkInBooking() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let old = now.addingTimeInterval(-61 * 86_400)
    let household = Household(id: UUID())
    let facts = try #require(PlaceFacts(dossier: .init(walkInOnly: true), refreshedAt: old))
    let place = Place(id: UUID(), householdID: household.id, name: "Walk In Cafe", latitude: 0, longitude: 0,
      kind: .food, facts: facts)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let contract = try BLRefreshContract.decode("""
      {"places":[{"ref":"\(PlaceRefreshQueue.ref(for: place.id))","name":"Walk In Cafe","not_found":["hours"]}]}
      """)
    let snapshot = try await database.write { db in try PlaceRefreshOperations.apply(contract, enabled: [], now: now, in: db) }
    let saved = try await database.read { db in try #require(try Place.find(place.id).fetchOne(db)) }
    #expect(PlaceRefreshQueue.lastLookedUp(.booking, in: saved) == old)
    #expect(PlaceRefreshQueue.lookFor(saved, now: now).contains(.booking))
    _ = try await database.write { db in try PlaceRefreshOperations.undo(snapshot, now: now, in: db) }
    let restored = try await database.read { db in try #require(try Place.find(place.id).fetchOne(db)) }
    #expect(restored.facts.dossier.lookedUp.isEmpty)
  }

  @Test func lookupDatesIncludeDisabledAndUnchangedFindingsAndUndoIndividually() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let earlier = now.addingTimeInterval(-86_400)
    let household = Household(id: UUID())
    let source = PlaceSource(url: "https://invented.example", at: earlier)
    let facts = try #require(PlaceFacts(businessStatus: .open,
      dossier: .init(sources: .init(businessStatus: source), lookedUp: [.status: earlier])))
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe Invented", latitude: 0, longitude: 0, facts: facts)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let contract = try BLRefreshContract.decode("""
      {"places":[{"ref":"\(PlaceRefreshQueue.ref(for: place.id))","name":"Cafe Invented",
      "status":{"value":"open","source":"https://invented.example","quote":"Open"},
      "price":{"value":2,"source":"https://invented.example","quote":"$$"},"not_found":["booking"]}]}
      """)
    let snapshot = try await database.write { db in
      try PlaceRefreshOperations.apply(contract, enabled: [], now: now, in: db)
    }
    let saved = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    #expect(saved?.facts.dossier.lookedUp == [.status: now, .price: now, .booking: now])
    #expect(saved?.facts.priceLevel == nil)
    let later = now.addingTimeInterval(60)
    try await database.write { db in
      let current = try #require(try Place.find(place.id).fetchOne(db))
      var facts = current.facts
      facts.dossier.lookedUp[.booking] = later
      try PlaceOperations.setFacts(facts, for: place.id, now: later, in: db)
    }
    _ = try await database.write { db in try PlaceRefreshOperations.undo(snapshot, now: later, in: db) }
    let restored = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    #expect(restored?.facts.dossier.lookedUp == [.status: earlier, .booking: later])
  }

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
    #expect(saved?.facts.dossier.lookedUp[.price] == now)
    #expect(saved?.facts.refreshedAt == now)
    #expect(saved?.facts.dossier.declined.contains(where: { $0.field == "businessStatus" && $0.valueKey == "closed" }) == true,
      "\(String(describing: saved?.facts.dossier.declined))")
    #expect(snapshot.before.count == 1)
    #expect(snapshot.before.first?.placeID == place.id)
    #expect(snapshot.before.first?.businessStatus == .open)
    #expect(snapshot.before.first?.priceLevel == nil)
    _ = try await database.write { db in try PlaceRefreshOperations.undo(snapshot, now: now, in: db) }
    let restored = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    #expect(restored?.facts.dossier.lookedUp[.price] == nil)
  }

  @Test func identicalLinesStayScopedToTheirPlaceAndNothingFoundStillRefreshes() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = Household(id: UUID())
    let first = Place(id: UUID(), householdID: household.id, name: "Cafe First", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now)
    let second = Place(id: UUID(), householdID: household.id, name: "Cafe Second", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(first) }.execute(db)
      try Place.insert { Place.Draft(second) }.execute(db)
    }
    let contract = try BLRefreshContract.decode("""
    {"places":[
      {"ref":"\(PlaceRefreshQueue.ref(for: first.id))","name":"Cafe First","price":{"value":2,"source":"https://first.example","quote":"$$"}},
      {"ref":"\(PlaceRefreshQueue.ref(for: second.id))","name":"Cafe Second","price":{"value":2,"source":"https://second.example","quote":"$$"}}
    ]}
    """)
    let diff = RefreshDiff.make(contract, current: [first, second], now: now)
    let lines = diff.places.flatMap(\.lines)
    #expect(lines.count == 2)
    #expect(lines[0].id != lines[1].id)
    let snapshot = try await database.write { db in
      try PlaceRefreshOperations.apply(contract, enabled: [lines[0].id], now: now, in: db)
    }
    let savedFirst = try await database.read { db in try Place.find(first.id).fetchOne(db) }
    let savedSecond = try await database.read { db in try Place.find(second.id).fetchOne(db) }
    #expect(savedFirst?.facts.priceLevel == 2)
    #expect(savedSecond?.facts.priceLevel == nil)
    #expect(savedSecond?.facts.dossier.declined.contains { $0.field == "priceLevel" && $0.valueKey == "2" } == true)
    #expect(snapshot.before.map(\.placeID) == [first.id, second.id])

    let nothingFound = try BLRefreshContract.decode("""
    {"places":[{"ref":"\(PlaceRefreshQueue.ref(for: first.id))","name":"Cafe First","nothing_found":true}]}
    """)
    _ = try await database.write { db in try PlaceRefreshOperations.apply(nothingFound, enabled: [], now: now, in: db) }
    let refreshed = try await database.read { db in try Place.find(first.id).fetchOne(db) }
    #expect(refreshed?.facts.refreshedAt == now)
  }

  @Test func undoDoesNotCountAHandEditToAnUntouchedBookingRule() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = Household(id: UUID())
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe Invented", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now, facts: try #require(PlaceFacts(bookingWindow: PlaceBookingWindow(
        rule: .anyTime, timeZoneID: "America/New_York", source: .hand, foundAt: now))))
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let contract = try contractFor(place, finding: #""price":{"value":2,"source":"https://cafe.example","quote":"$$"}"#)
    let line = try #require(RefreshDiff.make(contract, current: [place], now: now).places.first?.lines.first)
    let snapshot = try await database.write { db in
      try PlaceRefreshOperations.apply(contract, enabled: [line.id], now: now, in: db)
    }
    let later = now.addingTimeInterval(60)
    try await database.write { db in
      let updated = try #require(try Place.find(place.id).fetchOne(db))
      var facts = updated.facts
      facts.bookingWindow = PlaceBookingWindow(rule: .daysAhead(14, releaseTime: nil), timeZoneID: "America/New_York", source: .hand, foundAt: later)
      facts.refreshedAt = later
      try PlaceOperations.setFacts(facts, for: place.id, now: later, in: db)
    }
    let result = try await database.write { db in try PlaceRefreshOperations.undo(snapshot, now: later, in: db) }
    let restored = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    #expect(result.skipped == 0)
    #expect(restored?.facts.refreshedAt == later)
  }

  @Test func acceptingFlaggedHoursReplacesHandHoursWithWebsiteProvenance() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = Household(id: UUID())
    let old = try #require(WeeklyHoursParser.parse(["Tu 18:00-22:00"]))
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe Invented", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now, hours: PlaceHours(hours: old, source: .hand, readAt: now))
    let contract = try contractFor(place, finding: #""hours":{"lines":["Tu 17:00-21:00"],"source":"https://cafe.example/hours","quote":"Tuesday 17:00–21:00"}"#)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let line = try #require(RefreshDiff.make(contract, current: [place], now: now).places.first?.lines.first)
    #expect(line.kind == .flag(.handHours))
    _ = try await database.write { db in try PlaceRefreshOperations.apply(contract, enabled: [line.id], now: now, in: db) }
    let updated = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    #expect(updated?.hours?.source == .website)
    #expect(updated?.hours?.hours != old)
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

  @Test func mixedColumnsUseDossierValuesAndUndoRestoresThem() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = Household(id: UUID())
    let source = PlaceSource(url: "https://invented.example", quote: "Original details", at: now)
    let facts = try #require(PlaceFacts(businessStatus: .open, priceLevel: 2,
      bookingURL: "https://invented.example/book",
      dossier: .init(sources: .init(businessStatus: source, priceLevel: source, bookingURL: source))))
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe Invented", latitude: 0, longitude: 0,
      websiteURL: source.url, facts: facts)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      try Place.find(place.id).update {
        $0.businessStatus = #bind(PlaceBusinessStatus.closed)
        $0.priceLevel = #bind(4)
        $0.bookingURL = #bind("https://other.example/book")
      }.execute(db)
    }
    let mixed = try await database.read { db in try #require(try Place.find(place.id).fetchOne(db)) }
    #expect(mixed.facts == facts)
    let before = PlaceRefreshOperations.BeforePlace(place: mixed)
    #expect(before.facts == facts)
    #expect(before.facts.dossier.sources.bookingURL?.quote == "Original details")
    let contract = try contractFor(place, finding: #"""
      "status":{"value":"closed","source":"https://invented.example/status","quote":"Closed"},
      "price":{"value":3,"source":"https://invented.example","quote":"$$$"},
      "booking":{"rule":{"kind":"any_time"},"url":"https://invented.example/new","source":"https://invented.example","quote":"Book"}
      """#)
    let diff = RefreshDiff.make(contract, current: [mixed], now: now)
    let snapshot = try await database.write { db in
      try PlaceRefreshOperations.apply(contract, enabled: Set(diff.places.flatMap(\.lines).map(\.id)), now: now, in: db)
    }
    _ = try await database.write { db in try PlaceRefreshOperations.undo(snapshot, now: now, in: db) }
    let restored = try await database.read { db in try #require(try Place.find(place.id).fetchOne(db)) }
    #expect(restored.facts.businessStatus == facts.businessStatus)
    #expect(restored.facts.priceLevel == facts.priceLevel)
    #expect(restored.facts.bookingURL == facts.bookingURL)
    #expect(restored.facts.dossier.sources == facts.dossier.sources)
  }

  @Test func undoRestoresWalkInOnlyWithoutAWindow() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = Household(id: UUID())
    let facts = try #require(PlaceFacts(dossier: .init(walkInOnly: true)))
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe Invented", latitude: 0, longitude: 0, facts: facts)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let contract = try contractFor(place, finding: #""booking":{"rule":{"kind":"days_ahead","days":30},"source":"https://invented.example","quote":"30 days"}"#)
    let diff = RefreshDiff.make(contract, current: [place], now: now)
    let snapshot = try await database.write { db in
      try PlaceRefreshOperations.apply(contract, enabled: Set(diff.places.flatMap(\.lines).map(\.id)), now: now, in: db)
    }
    _ = try await database.write { db in try PlaceRefreshOperations.undo(snapshot, now: now, in: db) }
    let restored = try await database.read { db in try #require(try Place.find(place.id).fetchOne(db)) }
    #expect(restored.facts.dossier.walkInOnly)
    #expect(restored.bookingWindowEncoded == nil)
  }

  @Test func undoRestoresTheRuleReplacedByWalkInOnly() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = Household(id: UUID())
    let window = PlaceBookingWindow(rule: .daysAhead(30, releaseTime: nil), timeZoneID: "America/New_York",
      source: .hand, foundAt: now)
    let facts = try #require(PlaceFacts(bookingWindow: window))
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe Invented", latitude: 0, longitude: 0, facts: facts)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let contract = try contractFor(place, finding: #""booking":{"rule":{"kind":"no_reservations"},"source":"https://invented.example","quote":"Walk in"}"#)
    let diff = RefreshDiff.make(contract, current: [place], now: now)
    let snapshot = try await database.write { db in
      try PlaceRefreshOperations.apply(contract, enabled: Set(diff.places.flatMap(\.lines).map(\.id)), now: now, in: db)
    }
    let saved = try await database.read { db in try #require(try Place.find(place.id).fetchOne(db)) }
    #expect(saved.facts.dossier.walkInOnly)
    #expect(saved.bookingWindowEncoded == nil)
    _ = try await database.write { db in try PlaceRefreshOperations.undo(snapshot, now: now, in: db) }
    let restored = try await database.read { db in try #require(try Place.find(place.id).fetchOne(db)) }
    #expect(!restored.facts.dossier.walkInOnly)
    #expect(restored.facts.bookingWindow == window)
  }

  private func contractFor(_ place: Place, finding: String) throws -> BLRefreshContract {
    let ref = PlaceRefreshQueue.ref(for: place.id)
    return try BLRefreshContract.decode("{\"places\":[{\"ref\":\"\(ref)\",\"name\":\"Cafe Invented\",\(finding)}]}")
  }
}
