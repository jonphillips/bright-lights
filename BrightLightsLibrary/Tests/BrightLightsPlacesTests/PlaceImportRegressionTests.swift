import BrightLightsExtraction
@testable import BrightLightsPlaces
import BrightLightsSchema
import Clocks
import Dependencies
import DependenciesTestSupport
import Foundation
import MapKit
import MapPlacesKit
import SQLiteData
import Testing

@MainActor
@Suite(.serialized, .dependencies {
  try $0.bootstrapBrightLightsDatabase()
  $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
  $0.uuid = .incrementing
})
struct PlaceImportRegressionTests {
  @Dependency(\.defaultDatabase) var database
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  @Test func mergeOfTwoEntriesOnOneListSticksAcrossAReimport() async throws {
    let household = Household(id: UUID())
    let pageURL = "https://example.com/guide"
    func mapPlace(_ id: String, _ name: String) -> MapPlace {
      MapPlace(id: UUID(), name: name, latitude: 40.7, longitude: -73.9, mapItemIdentifier: id)
    }
    func update(_ printed: String, rank: Int, search: MapPlace) async throws -> ListImportModel {
      let entry = ExtractedListEntry(rank: rank, name: printed)
      let (lists, entries, places) = try await database.read { db in
        (try PlaceList.fetchAll(db), try PlaceListEntry.fetchAll(db), try Place.fetchAll(db))
      }
      let matching = try await ListMatching().matchReimport([entry], savedEntries: entries, places: places) { _ in
        ListMatchingResult(matches: [.matched(search)], foundAt: [.name], throttleRetries: 0)
      }
      let model = ListImportModel(extraction: ListExtractionResult(title: "Glow Guide", entries: [entry], rung: .itemList),
        matching: matching, pageURL: pageURL)
      model.prepareReimport(lists: lists, entries: entries, places: places)
      _ = try await model.importButtonTapped(householdID: household.id)
      return model
    }
    try await database.write { db in try Household.insert { Household.Draft(household) }.execute(db) }
    _ = try await update("Lantern Room", rank: 3, search: mapPlace("old", "Lantern Room"))
    _ = try await update("Lantern Room & Bar", rank: 5, search: mapPlace("new", "Lantern Room & Bar"))
    let before = try await database.read { db in try Place.fetchAll(db) }
    #expect(before.count == 2)
    let original = try #require(before.first { $0.mapItemIdentifier == "old" })
    let copy = try #require(before.first { $0.mapItemIdentifier == "new" })
    try await database.write { [now] db in try PlaceOperations.merge(copy.id, into: original.id, now: now, in: db) }

    _ = try await update("Lantern Room & Bar", rank: 5, search: mapPlace("new", "Lantern Room & Bar"))
    let after = try await database.read { db in try Place.fetchAll(db) }
    #expect(after.count == 1, "\(after.map(\.name))")
  }

  @Test func anEntryThatMovesPagesKeepsAPlaceWithNoAppleMapsIdentity() async throws {
    let household = Household(id: UUID())
    let pin = Place(id: UUID(), householdID: household.id, name: "Courtyard Counter", latitude: 40.7, longitude: -73.9)
    let one = "https://example.com/stars", two = "https://example.com/stars/page/2"
    try await database.write { [now] db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(pin) }.execute(db)
      let list = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Stars",
        publisher: nil, pageURL: one, entries: [], now: now, ids: UUID.init, in: db).list
      try PlaceListOperations.addEntry(.init(nameAsListed: "Courtyard Counter"), placeID: pin.id, listID: list.id, now: now, in: db)
    }
    let (lists, entries, places) = try await database.read { db in
      (try PlaceList.fetchAll(db), try PlaceListEntry.fetchAll(db), try Place.fetchAll(db))
    }
    let printed = ExtractedListEntry(name: "Courtyard Counter")
    let matching = try await ListMatching().matchReimport([printed], savedEntries: entries, places: places) { _ in
      ListMatchingResult(matches: [.notFound], throttleRetries: 0)
    }
    let model = ListImportModel(extraction: ListExtractionResult(entries: [printed], rung: .itemList), matching: matching,
      pageURL: two, addingTo: lists.first?.id)
    model.prepareReimport(lists: lists, entries: entries, places: places)
    _ = try await model.importButtonTapped(householdID: household.id)
    let after = try await database.read { db in try Place.fetchAll(db) }
    #expect(after.count == 1, "\(after.map(\.name))")
  }

  @Test func manualChatMatchReusesOurPlaceWithoutAMapIdentity() async throws {
    let household = Household(id: UUID())
    let ours = Place(id: UUID(), householdID: household.id, name: "Example Cafe", latitude: 40.7,
      longitude: -73.9, standing: .toTry(.normal))
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(ours) }.execute(db)
    }
    let contract = try BLPlacesContract.decode(#"{"title":"Cafes","places":[{"name":"Example Cafe","why":"Coffee"}]}"#)
    try await withDependencies {
      $0.mapPlaceSearch.searchPointsOfInterest = { _, _ in [] }
      $0.continuousClock = ImmediateClock()
    } operation: {
      let model = ListImportModel(chatContract: contract, fileURL: nil)
      await model.prepareChatReview(facets: [], labels: [], assignments: [], places: [ours], householdID: household.id)
      await model.waitForBackgroundMatching()
      model.applyBackgroundMatches()
      let row = model.incoming.rows[0]
      model.resolve(rowID: row.id, to: MapPlace(id: UUID(), name: "Example Cafe", latitude: 40.7, longitude: -73.9))
      #expect(model.incoming.rows[0].savedPlaceID == ours.id)
      #expect(model.incoming.rows[0].matchedPlace?.id == ours.id)
      model.setBeen(rowID: row.id, true)
      _ = try await model.importChatButtonTapped(householdID: household.id)
    }
    let saved = try await database.read { try Place.fetchAll($0) }
    #expect(saved.count == 1)
    #expect(saved.first?.standing == .tried(nil))
  }

}
