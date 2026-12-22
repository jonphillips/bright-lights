import BrightLightsExtraction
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
struct ListPageModelTests {
  @Dependency(\.defaultDatabase) private var database

  @Test func addingPageReviewsOnlyItsEntriesAndUpdatesTarget() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let first = MapPlace(id: UUID(), name: "First", latitude: 40.7, longitude: -73.9, mapItemIdentifier: "first")
    let second = MapPlace(id: UUID(), name: "Second", latitude: 40.7, longitude: -73.9, mapItemIdentifier: "second")
    let third = MapPlace(id: UUID(), name: "Third", latitude: 40.7, longitude: -73.9, mapItemIdentifier: "third")
    let list = try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      return try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Lantern Guide",
        publisher: nil, pageURL: "https://example.com/a", entries: [
          PlaceListImportEntry(place: first, kind: .food, rank: 1, nameAsListed: "First")
        ], now: now, ids: UUID.init, in: db).list
    }
    let lists = try await database.read { db in try PlaceList.fetchAll(db) }
    let entries = try await database.read { db in try PlaceListEntry.fetchAll(db) }
    let places = try await database.read { db in try Place.fetchAll(db) }
    let adding = ListImportModel(extraction: ListExtractionResult(
      entries: [ExtractedListEntry(rank: 2, name: "Second"), ExtractedListEntry(rank: 3, name: "Third")], rung: .itemList),
      matching: ListMatchingResult(matches: [.matched(second), .matched(third)], throttleRetries: 0),
      pageURL: "https://example.com/b", addingTo: list.id)
    adding.prepareReimport(lists: lists, entries: entries, places: places)
    #expect(adding.isAddingPage)
    #expect(adding.leftEntries.isEmpty)
    #expect(adding.rowsForReview.count == 2)
    let result = try await adding.importButtonTapped(householdID: household.id)
    #expect(result.list.id == list.id)
    let allEntries = try await database.read { db in try PlaceListEntry.fetchAll(db) }
    let allPlaces = try await database.read { db in try Place.fetchAll(db) }
    #expect(Set(allEntries.map(\.nameAsListed)) == ["First", "Second", "Third"])
    #expect(allEntries.allSatisfy { $0.leftOn == nil && $0.listID == list.id })
    let listedPlaceIDs = Set(allEntries.map(\.placeID))
    #expect(PlaceListScore(places: allPlaces.filter { listedPlaceIDs.contains($0.id) }).total == 3)
    #expect(CaptureListAction.action(for: URL(string: "https://example.com/b?x=1"), among: lists, entries: allEntries) == .update(list))
    let updating = ListImportModel(extraction: ListExtractionResult(entries: [], rung: .itemList),
      matching: ListMatchingResult(matches: [], throttleRetries: 0), pageURL: "https://example.com/b")
    updating.prepareReimport(lists: lists, entries: allEntries, places: allPlaces)
    #expect(!updating.isAddingPage)
    let staleTarget = ListImportModel(extraction: ListExtractionResult(entries: [], rung: .itemList),
      matching: ListMatchingResult(matches: [], throttleRetries: 0), pageURL: "https://example.com/b", addingTo: UUID())
    staleTarget.prepareReimport(lists: lists, entries: allEntries, places: allPlaces)
    #expect(staleTarget.updatingList?.id == list.id)
    #expect(!staleTarget.isAddingPage)
    #expect(Set(updating.leftEntries.map(\.nameAsListed)) == ["Second", "Third"])
  }
}
