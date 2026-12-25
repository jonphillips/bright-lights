@testable import BrightLightsPlaces
import BrightLightsSchema
import Clocks
import Dependencies
import DependenciesTestSupport
import Foundation
import PageImagesKit
import MapPlacesKit
import SQLiteData
import Testing
import ImagingKit
import MapKit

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

  @Test func existingPlaceKeepsStandingAndNeighborhoodAndOnlyGainsMissingLabels() async throws {
    let household = Household(id: UUID()), now = Date(timeIntervalSince1970: 1_800_000_000)
    let neighborhood = PlaceFacet(id: UUID(), householdID: household.id, name: "Neighborhood", seedKey: .neighborhood,
      position: 0, createdAt: now, updatedAt: now)
    let cuisine = PlaceFacet(id: UUID(), householdID: household.id, name: "Cuisine", seedKey: .cuisine,
      position: 1, createdAt: now, updatedAt: now)
    let greenpoint = PlaceLabel(id: UUID(), householdID: household.id, facetID: neighborhood.id,
      name: "Greenpoint", createdAt: now, updatedAt: now)
    let existingCuisine = PlaceLabel(id: UUID(), householdID: household.id, facetID: cuisine.id,
      name: "Sichuan", createdAt: now, updatedAt: now)
    let place = Place(id: UUID(), householdID: household.id, name: "Saved Noodle Room", latitude: 40.72,
      longitude: -73.95, mapItemIdentifier: "saved-noodle-room", standing: .notForUs)
    let contract = try BLPlacesContract.decode(#"{"title":"Noodles","places":[{"name":"Saved Noodle Room","why":"Invented"},{"name":"Second Noodle Room","why":"Invented"}]}"#)
    let maps = [
      MapPlace(id: place.id, name: place.name, latitude: place.latitude, longitude: place.longitude,
        mapItemIdentifier: place.mapItemIdentifier),
      MapPlace(id: UUID(), name: "Second Noodle Room", latitude: 40.73, longitude: -73.94,
        mapItemIdentifier: "second-noodle-room")
    ]
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceFacet.insert { PlaceFacet.Draft(neighborhood); PlaceFacet.Draft(cuisine) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(greenpoint); PlaceLabel.Draft(existingCuisine) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      try PlaceLabelOperations.assign(labelID: greenpoint.id, to: place.id, authorID: nil, now: now, in: db)
    }
    let result = try await database.write { db in
      try PlaceStagingOperations.importStaged(contract, matches: maps.map(ListMatch.matched), skipped: [],
        addNeighborhoods: true,
        acceptedLabels: [
          0: [BLPlacesContract.Label(facet: "Cuisine", label: "Sichuan"), BLPlacesContract.Label(facet: "Cuisine", label: "Mapo"),
            BLPlacesContract.Label(facet: "Neighborhood", label: "Astoria")],
          1: [BLPlacesContract.Label(facet: "Cuisine", label: "Mapo")]
        ], images: [:], been: [], householdID: household.id, authorID: nil, now: now,
        ids: UUID.init, in: db)
    }
    let savedPlaces = try await database.read { db in try Place.where { $0.householdID.eq(household.id) }.fetchAll(db) }
    let savedLabels = try await database.read { db in try PlaceLabel.where { $0.householdID.eq(household.id) }.fetchAll(db) }
    let assignments = try await database.read { db in try PlaceLabelAssignment.fetchAll(db) }
    #expect(result.importedCount == 2)
    #expect(savedPlaces.count == 2)
    #expect(savedPlaces.first(where: { $0.id == place.id })?.standing == .notForUs)
    #expect(savedLabels.filter { $0.name == "Mapo" }.count == 1)
    #expect(!savedLabels.contains { $0.name == "Astoria" })
    #expect(assignments.contains { $0.labelID == greenpoint.id && $0.placeID == place.id })
    #expect(assignments.filter { $0.labelID == existingCuisine.id }.map(\.placeID) == [place.id])
    #expect(assignments.filter { $0.labelID == savedLabels.first(where: { $0.name == "Mapo" })?.id }.count == 2)
    let secondPlace = try #require(savedPlaces.first(where: { $0.mapItemIdentifier == "second-noodle-room" }))
    let inferredNeighborhood = try #require(NYCNeighborhoods.name(at: secondPlace.latitude, longitude: secondPlace.longitude))
    #expect(savedLabels.contains { $0.name == inferredNeighborhood && $0.facetID == neighborhood.id })
    let inferredID = try #require(savedLabels.first { $0.name == inferredNeighborhood }?.id)
    #expect(assignments.contains { $0.placeID == secondPlace.id && $0.labelID == inferredID })
  }

  @Test func failedChatPictureFetchStillImportsPlaceWithoutAnImage() async throws {
    let household = Household(id: UUID())
    let contract = try BLPlacesContract.decode(#"{"title":"Invented places","places":[{"name":"Invented Cafe","why":"Invented reason","image_url":"https://images.example/cafe.jpg","image_page":"https://cafe.example/"}]}"#)
    let fetchedImages = await withDependencies {
      $0.continuousClock = ImmediateClock()
      $0.pictureFetchClient = PictureFetchClient(fetch: { _, _ in throw URLError(.notConnectedToInternet) })
    } operation: {
      await ChatStagedImageFetcher().fetch(contract)
    }
    #expect(fetchedImages.isEmpty)
    try await database.write { db in try Household.insert { Household.Draft(household) }.execute(db) }
    let mapPlace = MapPlace(id: UUID(), name: "Invented Cafe", latitude: 40.718, longitude: -73.956,
      mapItemIdentifier: "invented-cafe")
    let result = try await database.write { db in
      try PlaceStagingOperations.importStaged(contract, matches: [.matched(mapPlace)], skipped: [],
        acceptedLabels: [:], images: fetchedImages, been: [], householdID: household.id, authorID: nil,
        now: Date(timeIntervalSince1970: 1_800_000_000), ids: UUID.init, in: db)
    }
    let places = try await database.read { db in try Place.where { $0.householdID.eq(household.id) }.fetchAll(db) }
    let images = try await database.read { db in try PlaceImage.fetchAll(db) }
    #expect(result.importedCount == 1)
    #expect(places.map(\.name) == ["Invented Cafe"])
    #expect(images.isEmpty)
  }

  @Test func ignoresFifthImageAndRollsBackAllWritesOnFailure() async throws {
    let household = Household(id: UUID())
    let existing = Place(id: UUID(), householdID: household.id, name: "Full Gallery", latitude: 40.7, longitude: -73.9,
      mapItemIdentifier: "full-gallery")
    let contract = try BLPlacesContract.decode(#"{"title":"Places","places":[{"name":"Full Gallery","why":"Invented","image_page":"https://gallery.example/page"},{"name":"New One","why":"Invented"},{"name":"New Two","why":"Invented"}]}"#)
    let image = ProcessedImage(display: Data([1]), thumbnail: Data([2]), width: 1, height: 1)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(existing) }.execute(db)
      for _ in 0..<PlaceImageOperations.limit {
        try PlaceImageOperations.add(image, to: existing.id, source: .photos, now: .now, id: UUID(), in: db)
      }
    }
    let maps = [
      MapPlace(id: existing.id, name: existing.name, latitude: existing.latitude, longitude: existing.longitude,
        mapItemIdentifier: existing.mapItemIdentifier),
      MapPlace(id: UUID(), name: "New One", latitude: 40.71, longitude: -73.91, mapItemIdentifier: "new-one"),
      MapPlace(id: UUID(), name: "New Two", latitude: 40.72, longitude: -73.92, mapItemIdentifier: "new-two")
    ]
    _ = try await database.write { db in
      try PlaceStagingOperations.importStaged(contract, matches: maps.map(ListMatch.matched), skipped: [],
        acceptedLabels: [:], images: [0: image], been: [], householdID: household.id, authorID: nil,
        now: .now, ids: UUID.init, in: db)
    }
    #expect(try await database.read { db in try PlaceImageOperations.images(for: existing.id, in: db).count } == PlaceImageOperations.limit)

    let freshHousehold = Household(id: UUID())
    try await database.write { db in try Household.insert { Household.Draft(freshHousehold) }.execute(db) }
    let before = try await database.read { db in try Place.where { $0.householdID.eq(freshHousehold.id) }.fetchAll(db) }
    let repeatedID = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
    do {
      _ = try await database.write { db in
        try PlaceStagingOperations.importStaged(contract, matches: maps.map(ListMatch.matched), skipped: [],
          acceptedLabels: [:], images: [:], been: [], householdID: freshHousehold.id, authorID: nil,
          now: .now, ids: { repeatedID }, in: db)
      }
      Issue.record("Expected duplicate IDs to fail the transaction")
    } catch {}
    let after = try await database.read { db in try Place.where { $0.householdID.eq(freshHousehold.id) }.fetchAll(db) }
    #expect(before.isEmpty)
    #expect(after.isEmpty)
  }

  @Test func chatImportKeepsTheAppleMapsKind() async throws {
    let household = Household(id: UUID())
    try await database.write { db in try Household.insert { Household.Draft(household) }.execute(db) }
    let contract = try BLPlacesContract.decode(#"{"title":"Noodles","places":[{"name":"Invented Noodle Room","why":"Invented"}]}"#)
    let found = MapPlace(id: UUID(), name: "Invented Noodle Room", latitude: 40.72, longitude: -73.95,
      pointOfInterestCategory: MKPointOfInterestCategory.restaurant.rawValue, address: "1 Example St",
      mapItemIdentifier: "noodle")
    try await withDependencies {
      $0.mapPlaceSearch.searchPointsOfInterest = { _, _ in [found] }
      $0.continuousClock = ImmediateClock()
    } operation: {
      let model = ListImportModel(chatContract: contract, fileURL: nil)
      await model.prepareChatReview(facets: [], labels: [], assignments: [], places: [], householdID: household.id)
      await model.waitForBackgroundMatching()
      model.applyBackgroundMatches()
      #expect(model.incoming.canImport)
      _ = try await model.importChatButtonTapped(householdID: household.id)
    }
    let saved = try await database.read { db in try Place.fetchAll(db) }
    #expect(saved.map(\.name) == ["Invented Noodle Room"])
    #expect(saved.first?.kind == .food)
  }

  @Test func chatImportHonorsBeenOnAPlaceWeAlreadyHave() async throws {
    let household = Household(id: UUID())
    let ours = Place(id: UUID(), householdID: household.id, name: "Invented Cafe", latitude: 40.72, longitude: -73.95,
      mapItemIdentifier: "cafe", kind: .coffee, standing: .toTry(.normal))
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(ours) }.execute(db)
    }
    let contract = try BLPlacesContract.decode(#"{"title":"Cafes","places":[{"name":"Invented Cafe","why":"Invented"}]}"#)
    let found = MapPlace(id: UUID(), name: "Invented Cafe", latitude: 40.72, longitude: -73.95, mapItemIdentifier: "cafe")
    try await withDependencies {
      $0.mapPlaceSearch.searchPointsOfInterest = { _, _ in [found] }
      $0.continuousClock = ImmediateClock()
    } operation: {
      let model = ListImportModel(chatContract: contract, fileURL: nil)
      await model.prepareChatReview(facets: [], labels: [], assignments: [], places: [ours], householdID: household.id)
      await model.waitForBackgroundMatching()
      model.applyBackgroundMatches()
      let row = try #require(model.incoming.rows.first)
      #expect(row.savedPlaceID == ours.id)
      #expect(row.standing == .toTry(.normal)) // the state in which ListImportReviewView shows the Been toggle
      model.setBeen(rowID: row.id, true)
      _ = try await model.importChatButtonTapped(householdID: household.id)
    }
    let saved = try await database.read { db in try Place.fetchAll(db) }
    #expect(saved.count == 1)
    #expect(saved.first?.standing == .tried(nil))
    #expect(saved.first?.kind == .coffee)
  }
}
