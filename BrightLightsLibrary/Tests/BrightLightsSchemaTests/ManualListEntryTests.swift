import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import MapPlacesKit
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct ManualListEntryTests {
  @Dependency(\.defaultDatabase) private var database
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  @Test func addRestoreEditAndReimport() async throws {
    let household = Household(id: UUID()), other = Household(id: UUID())
    let date = now
    try await database.write { db in
      try Household.insert { [household, other].map(Household.Draft.init) }.execute(db)
      let place = Place(id: UUID(), householdID: household.id, name: "Lantern", latitude: 40.7, longitude: -73.9,
        mapItemIdentifier: "lantern", createdAt: date, updatedAt: date)
      try Place.insert { Place.Draft(place) }.execute(db)
      let list = PlaceList(id: UUID(), householdID: household.id, title: "Glow", pageURL: "https://example.com/a",
        importedAt: date, createdAt: date, updatedAt: date)
      let crowd = PlaceList(id: UUID(), householdID: household.id, title: "Crowd", pageURL: "https://example.com/crowd",
        importedAt: date, createdAt: date, updatedAt: date, coverage: .whole)
      let outside = PlaceList(id: UUID(), householdID: other.id, title: "Outside", pageURL: "https://example.com/outside",
        importedAt: date, createdAt: date, updatedAt: date)
      try PlaceList.insert { [list, crowd, outside].map(PlaceList.Draft.init) }.execute(db)
      for invalid in [crowd, outside] {
        #expect(throws: PlaceListEntryError.invalidList) {
          try PlaceListOperations.addEntry(.init(nameAsListed: "Lantern"), placeID: place.id, listID: invalid.id, now: date, in: db)
        }
      }
      let id = PlaceListEntry.id(listID: list.id, placeID: place.id)
      try PlaceListOperations.addEntry(.init(nameAsListed: " Lantern ", rank: 2, ratingAsListed: " ★ ",
        detailsAsListed: " detail ", blurb: " blurb ", pageURL: "https://EXAMPLE.com/a/?x=1"),
        placeID: place.id, listID: list.id, now: date, in: db)
      let added = try #require(try PlaceListEntry.find(id).fetchOne(db))
      #expect(added.nameAsListed == "Lantern")
      #expect(added.ratingAsListed == "★")
      #expect(added.pageURL == nil)
      #expect(added.leftOn == nil)
      #expect(added.firstSeenOn == StayRules.normalized(date, calendar: Calendar(identifier: .gregorian)))
      try PlaceListEntry.find(id).update { $0.leftOn = #bind(date) }.execute(db)
      try PlaceListOperations.addEntry(.init(nameAsListed: "Lantern", pageURL: "https://EXAMPLE.com/b/?x=1"),
        placeID: place.id, listID: list.id, now: date, in: db)
      let restored = try #require(try PlaceListEntry.find(id).fetchOne(db))
      #expect(restored.leftOn == nil)
      #expect(restored.firstSeenOn == added.firstSeenOn)
      #expect(restored.pageURL == "https://example.com/b")
      try PlaceListOperations.editEntry(id, fields: .init(nameAsListed: "Lantern", ratingAsListed: "  ",
        detailsAsListed: "\n", blurb: " ", pageURL: restored.pageURL), now: date, in: db)
      let edited = try #require(try PlaceListEntry.find(id).fetchOne(db))
      #expect(edited.ratingAsListed == nil && edited.detailsAsListed == nil && edited.blurb == nil)
      #expect(throws: PlaceListEntryError.blankName) {
        try PlaceListOperations.editEntry(id, fields: .init(nameAsListed: " \n"), now: date, in: db)
      }
      #expect(try PlaceListEntry.find(id).fetchOne(db) == edited)
      let duplicate = PlaceList(id: UUID(), householdID: household.id, title: "Glow copy", pageURL: list.pageURL,
        importedAt: date, createdAt: date, updatedAt: date)
      try PlaceList.insert { PlaceList.Draft(duplicate) }.execute(db)
      let duplicateEntry = PlaceListEntry(id: UUID(), listID: duplicate.id, placeID: place.id,
        rank: nil, nameAsListed: "Lantern", ratingAsListed: "★★", firstSeenOn: date, createdAt: date, updatedAt: date)
      try PlaceListEntry.insert { PlaceListEntry.Draft(duplicateEntry) }.execute(db)
      var untouchedRating = PlaceListEntryFields(edited)
      untouchedRating.blurb = "New blurb"
      try PlaceListOperations.editEntry(id, fields: untouchedRating, now: date, in: db)
      #expect(try PlaceListEntry.find(duplicateEntry.id).fetchOne(db)?.ratingAsListed == "★★")
      var clearedRating = PlaceListEntryFields(edited)
      clearedRating.ratingAsListed = nil
      try PlaceListOperations.editEntry(id, fields: clearedRating, now: date, in: db)
      #expect(try PlaceListEntry.find(duplicateEntry.id).fetchOne(db)?.ratingAsListed == nil)
      let copies = try PlaceListEntry.where { $0.placeID.eq(place.id) }.fetchAll(db)
      let lists = try PlaceList.where { $0.householdID.eq(household.id) }.fetchAll(db)
      #expect(PlaceListSurvivors.entriesBySurvivor(lists: lists, entries: copies).values.flatMap { $0 }
        .allSatisfy { $0.ratingAsListed == nil })
      try PlaceListEntry.find(duplicateEntry.id).delete().execute(db)
      try PlaceList.find(duplicate.id).delete().execute(db)
      let map = MapPlace(id: UUID(), name: "Lantern", latitude: 40.7, longitude: -73.9, mapItemIdentifier: "lantern")
      let row = PlaceListImportEntry(place: map, kind: .food, rank: 1, nameAsListed: "Lantern")
      let read = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Glow",
        publisher: nil, pageURL: "https://example.com/b", addingTo: list.id, entries: [row], now: date, ids: UUID.init, in: db)
      #expect(read.updatedCount == 1 && read.addedCount == 0)
      #expect(try PlaceListEntry.find(id).fetchOne(db)?.leftOn == nil)
      let missing = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Glow",
        publisher: nil, pageURL: "https://example.com/b", addingTo: list.id, entries: [], now: date, ids: UUID.init, in: db)
      #expect(missing.leftCount == 1)
      #expect(try PlaceListEntry.find(id).fetchOne(db)?.leftOn != nil)
    }
  }
}
