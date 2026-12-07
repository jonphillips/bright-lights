import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import MapPlacesKit
import SQLiteData
import Testing

@Suite(.serialized, .dependencies {
  try $0.bootstrapBrightLightsDatabase()
  $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
  $0.uuid = .incrementing
})
@MainActor
struct PlaceStagingOperationsTests {
  @Dependency(\.defaultDatabase) private var database

  @Test func importsNewPlaceAndAcceptedChatLabelWhileSkippingTheRest() async throws {
    let household = Household(id: UUID())
    let facet = PlaceFacet(id: UUID(), householdID: household.id, name: "Cuisine", seedKey: .cuisine,
      position: 0, createdAt: .now, updatedAt: .now)
    let contract = try BLPlacesContract.decode(#"{"title":"Queens noodles","places":[{"name":"Invented Noodle Room","website":"https://noodles.example","why":"Invented fixture","labels":[{"facet":"Cuisine","label":"Hand-pulled"}]},{"name":"Skip Room","why":"Invented fixture"}]}"#)
    let matched = MapPlace(id: UUID(), name: "Invented Noodle Room", latitude: 40.7, longitude: -73.9,
      pointOfInterestCategory: "restaurant", url: nil, address: "Queens", mapItemIdentifier: "invented-noodle-room")
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceFacet.insert { PlaceFacet.Draft(facet) }.execute(db)
    }

    let result = try await database.write { db in
      try PlaceStagingOperations.importStaged(contract, matches: [.matched(matched), .notFound], skipped: [1],
        acceptedLabels: [0: [contract.places[0].labels[0]]], images: [:], been: [], householdID: household.id,
        authorID: nil, now: Date(timeIntervalSince1970: 1_800_000_000), ids: UUID.init, in: db)
    }
    let places = try await database.read { db in try Place.where { $0.householdID.eq(household.id) }.fetchAll(db) }
    let labels = try await database.read { db in try PlaceLabel.where { $0.householdID.eq(household.id) }.fetchAll(db) }
    let assignments = try await database.read { db in try PlaceLabelAssignment.fetchAll(db) }

    #expect(result.importedCount == 1)
    #expect(result.skippedCount == 1)
    #expect(places.count == 1)
    #expect(places[0].standing == .toTry(.someday))
    #expect(places[0].websiteURL == "https://noodles.example")
    #expect(labels.map(\.name) == ["Hand-pulled"])
    #expect(assignments.count == 1)
    #expect(assignments[0].placeID == places[0].id)
  }
}
