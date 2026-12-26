import BookingWindowKit
import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing

@MainActor
@Suite(.serialized, .dependencies {
  try $0.bootstrapBrightLightsDatabase()
  $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
})
struct BookingEditorRegressionTests {
  @Dependency(\.defaultDatabase) var database
  @Test func savingABookingRuleKeepsFactsThatArrivedWhileTheEditorWasOpen() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let placeID = UUID()
    let place = try await database.write { db in
      let household = try Household.ensureDefault(in: db, sharing: { _ in .private })
      let place = Place(id: placeID, householdID: household.id, name: "Invented Diner", latitude: 40.7, longitude: -73.9)
      try Place.insert { Place.Draft(place) }.execute(db)
      return place
    }
    let editor = BookingRuleEditorModel(place: place)
    editor.kind = .walkInOnly

    // The other device accepted a chat refresh, and it synced in.
    let source = PlaceSource(url: "https://diner.example", quote: "Closed for good.", at: now)
    let arrived = try #require(PlaceFacts(businessStatus: .closed, priceLevel: 2, bookingWindow: nil, bookingURL: nil,
      dossier: PlaceDossier(sources: .init(businessStatus: source, priceLevel: source)), refreshedAt: now))
    try await database.write { db in try PlaceOperations.setFacts(arrived, for: placeID, now: now, in: db) }

    #expect(await editor.save())
    let saved = try #require(try await database.read { try Place.find(placeID).fetchOne($0) })
    #expect(saved.facts.dossier.walkInOnly)
    #expect(saved.facts.businessStatus == .closed)
    #expect(saved.facts.priceLevel == 2)
    #expect(saved.facts.refreshedAt == now)
  }

  @Test func savingPreservesAnUntouchedLinkAndReplacesAnEditedOne() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let source = PlaceSource(url: "https://example.com/book", quote: "Book here", at: now)
    let household = Household(id: UUID())
    let place = Place(id: UUID(), householdID: household.id, name: "Example", latitude: 40.7, longitude: -73.9,
      facts: try #require(PlaceFacts(bookingURL: source.url, dossier: .init(sources: .init(bookingURL: source)))))
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let editor = BookingRuleEditorModel(place: place)
    editor.kind = .walkInOnly
    #expect(await editor.save())
    let unchanged = try #require(try await database.read { try Place.find(place.id).fetchOne($0) })
    #expect(unchanged.facts.dossier.sources.bookingURL == source)
    let editing = BookingRuleEditorModel(place: unchanged)
    editing.bookingURL = "https://example.com/new"
    #expect(await editing.save())
    let changed = try #require(try await database.read { try Place.find(place.id).fetchOne($0) })
    #expect(changed.facts.bookingURL == editing.bookingURL)
    #expect(changed.facts.dossier.sources.bookingURL == PlaceSource(url: editing.bookingURL, at: now))
  }

  @Test func savingAfterPlaceDeletionKeepsTheEditorOpen() async throws {
    let household = Household(id: UUID())
    let place = Place(id: UUID(), householdID: household.id, name: "Example", latitude: 0, longitude: 0)
    let editor = BookingRuleEditorModel(place: place)
    #expect(!(await editor.save()))
    #expect(editor.errorMessage != nil)
  }

}
