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
struct ListsModelTests {
  @Dependency(\.defaultDatabase) private var database

  @Test func addingPlaceToPageUpdatesItsRowAndScore() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let list = PlaceList(id: UUID(), householdID: household.id, title: "Invented guide",
      pageURL: "https://example.com/one", importedAt: now, createdAt: now, updatedAt: now)
    let place = Place(id: UUID(), householdID: household.id, name: "Invented Lantern", latitude: 40.7,
      longitude: -73.9, standing: .tried(nil))
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceList.insert { PlaceList.Draft(list) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let model = ListsModel()
    try await model.addEntry(.init(nameAsListed: place.name, ratingAsListed: "★", blurb: "Invented blurb",
      pageURL: "https://example.com/two"), placeID: place.id, listID: list.id)
    let entries = try await database.read { db in try PlaceListEntry.fetchAll(db) }
    let projection = PlaceListProjection(entries: entries, places: [place])
    let row = try #require(projection.rows.first)
    #expect(row.entry.pageURL == "https://example.com/two")
    #expect(row.entry.ratingAsListed == "★")
    #expect(row.entry.blurb == "Invented blurb")
    #expect(projection.score == PlaceListScore(been: 1, ourPlaces: 0, notForUs: 0, total: 1))
  }

  @Test func handRatingSurvivesReimportAlongsideExtractedStars() async throws {
    let household = Household(id: UUID())
    let places = (0..<4).map { index in
      MapPlace(id: UUID(), name: "Invented Cafe \(index)", latitude: 40.7, longitude: -73.9,
        mapItemIdentifier: "invented-cafe-\(index)")
    }
    let page = "https://example.com/invented-guide"
    let entry = try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let result = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Invented guide",
        publisher: nil, pageURL: page, entries: places.map {
          PlaceListImportEntry(place: $0, kind: .coffee, rank: nil, nameAsListed: $0.name)
        }, now: .now, ids: UUID.init, in: db)
      return try #require(try PlaceListEntry.where { $0.listID.eq(result.list.id) }.fetchAll(db)
        .first { $0.nameAsListed == places[0].name })
    }
    let model = ListsModel()
    model.show(.editEntry(entry))
    try await model.editEntry(entryID: entry.id, fields: .init(nameAsListed: entry.nameAsListed, ratingAsListed: "★"))
    let ratings: [String?] = [nil, "★", "★★", "★★★"]
    try await database.write { db in
      _ = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Invented guide",
        publisher: nil, pageURL: page, entries: zip(places, ratings).map { place, rating in
          PlaceListImportEntry(place: place, kind: .coffee, rank: nil, nameAsListed: place.name, ratingAsListed: rating)
        }, now: .now, ids: UUID.init, in: db)
      let entries = try PlaceListEntry.where { $0.listID.eq(entry.listID) }.fetchAll(db)
      #expect(entries.first { $0.id == entry.id }?.ratingAsListed == "★")
      #expect(Set(entries.compactMap(\.ratingAsListed)) == ["★", "★★", "★★★"])
    }
  }

  @Test func editingRatingSavesClearsAndDismisses() async throws {
    let household = Household(id: UUID())
    let mapPlace = MapPlace(id: UUID(), name: "Cafe", latitude: 40.7, longitude: -73.9)
    let entry = try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let result = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Cafe list",
        publisher: nil, pageURL: "https://example.com/cafes", entries: [
          PlaceListImportEntry(place: mapPlace, kind: .coffee, rank: 1, nameAsListed: "Cafe")
        ], now: .now, ids: UUID.init, in: db)
      return try #require(try PlaceListEntry.where { $0.listID.eq(result.list.id) }.fetchOne(db))
    }
    let model = ListsModel()
    model.show(.editEntry(entry))
    try await model.editEntry(entryID: entry.id, fields: .init(nameAsListed: entry.nameAsListed, ratingAsListed: "  ★★  "))
    #expect(model.destination == nil)
    let saved = try await database.read { db in try #require(try PlaceListEntry.find(entry.id).fetchOne(db)) }
    #expect(saved.ratingAsListed == "★★")
    #expect(saved.updatedAt == Date(timeIntervalSince1970: 1_800_000_000))
    model.show(.editEntry(saved))
    try await model.editEntry(entryID: entry.id, fields: .init(nameAsListed: entry.nameAsListed, ratingAsListed: "  \n "))
    #expect(model.destination == nil)
    #expect(try await database.read { db in try PlaceListEntry.find(entry.id).fetchOne(db)?.ratingAsListed } == nil)
  }

  @Test func editingRatingShowsErrorWhenWriteFails() async throws {
    let household = Household(id: UUID())
    let mapPlace = MapPlace(id: UUID(), name: "Cafe", latitude: 40.7, longitude: -73.9)
    let entry = try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let result = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Cafe list",
        publisher: nil, pageURL: "https://example.com/cafes", entries: [
          PlaceListImportEntry(place: mapPlace, kind: .coffee, rank: 1, nameAsListed: "Cafe", ratingAsListed: "★")
        ], now: .now, ids: UUID.init, in: db)
      let entry = try #require(try PlaceListEntry.where { $0.listID.eq(result.list.id) }.fetchOne(db))
      try db.execute(sql: "CREATE TRIGGER reject_rating BEFORE UPDATE ON placeListEntries BEGIN SELECT RAISE(ABORT, 'rating rejected'); END")
      return entry
    }
    let model = ListsModel()
    model.show(.editEntry(entry))
    do {
      try await model.editEntry(entryID: entry.id, fields: .init(nameAsListed: entry.nameAsListed, ratingAsListed: "★★"))
      Issue.record("Expected the write to fail")
    } catch {}
    #expect(try await database.read { db in try PlaceListEntry.find(entry.id).fetchOne(db)?.ratingAsListed } == "★")
  }

  @Test func dismissOnlyClearsTheDestinationThatWasDismissed() {
    let model = ListsModel()
    let place = Place(id: UUID(), householdID: UUID(), name: "Cafe", latitude: 40.7, longitude: -73.9)
    let card = ListsModel.Destination.dossier(place.id)
    model.show(card)

    model.dismiss(.been(place))
    #expect(model.destination == card)

    model.dismiss(card)
    #expect(model.destination == nil)
  }

  @Test func dossierSwapsAndCloses() {
    let model = ListsModel()
    let first = UUID(), second = UUID()
    model.show(.dossier(first))
    model.show(.dossier(second))
    #expect(model.destination == .dossier(second))
    model.dismiss(.dossier(first))
    #expect(model.destination == .dossier(second))
    model.dismiss(.dossier(second))
    #expect(model.destination == nil)
  }

  @Test func markBeenThenRecordVerdictAndVisitAppliesTheVerdict() async throws {
    let household = Household(id: UUID())
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe", latitude: 40.7, longitude: -73.9,
      standing: .toTry(.someday))
    try await insert(household: household, place: place)
    let model = ListsModel()
    let day = Date(timeIntervalSince1970: 1_800_000_000)

    try await model.markBeen(placeID: place.id, authorID: nil)
    try await model.recordBeen(placeID: place.id, verdict: .ourPlace, visitDay: day, authorID: nil)

    let saved = try await database.read { db in
      (try Place.find(place.id).fetchOne(db), try PlaceVisit.where { $0.placeID.eq(place.id) }.fetchAll(db))
    }
    #expect(saved.0?.standing == .tried(.ourPlace))
    #expect(saved.1.count == 1)
  }

  @Test func loggingAVisitOnToTryMarksItTried() async throws {
    let household = Household(id: UUID())
    let place = Place(id: UUID(), householdID: household.id, name: "New Cafe", latitude: 40.7, longitude: -73.9,
      standing: .toTry(.someday))
    try await insert(household: household, place: place)

    try await ListsModel().recordBeen(placeID: place.id, verdict: nil,
      visitDay: Date(timeIntervalSince1970: 1_800_000_000), authorID: nil)

    #expect(try await database.read { db in try Place.find(place.id).fetchOne(db)?.standing } == .tried(nil))
    #expect(try await database.read { db in try PlaceVisit.where { $0.placeID.eq(place.id) }.fetchAll(db).count } == 1)
  }

  @Test func loggingVisitDoesNotReplaceAnExistingVerdict() async throws {
    let household = Household(id: UUID())
    let place = Place(id: UUID(), householdID: household.id, name: "Tried Cafe", latitude: 40.7, longitude: -73.9,
      standing: .tried(.wouldReturn))
    try await insert(household: household, place: place)

    try await ListsModel().recordBeen(placeID: place.id, verdict: .onceWasEnough,
      visitDay: Date(timeIntervalSince1970: 1_800_000_000), authorID: nil)

    #expect(try await database.read { db in try Place.find(place.id).fetchOne(db)?.standing } == .tried(.wouldReturn))
    #expect(try await database.read { db in try PlaceVisit.where { $0.placeID.eq(place.id) }.fetchAll(db).count } == 1)
  }

  @Test func reimportWithoutMapIdentifierKeepsTheSavedPlaceAndEntry() async throws {
    let household = Household(id: UUID())
    let mapPlace = MapPlace(id: UUID(), name: "No ID Cafe", latitude: 40.7, longitude: -73.9)
    try await database.write { db in try Household.insert { Household.Draft(household) }.execute(db) }
    let initial = try await database.write { db in
      try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Cafe list",
        publisher: nil, pageURL: "https://example.com/cafes", entries: [
          PlaceListImportEntry(place: mapPlace, kind: .coffee, rank: 1, nameAsListed: "No ID Cafe")
        ], now: .now, ids: UUID.init, in: db)
    }
    let originalEntry = try await database.read { db in try PlaceListEntry.where { $0.listID.eq(initial.list.id) }.fetchOne(db)! }
    let savedPlace = try await database.read { db in try Place.find(originalEntry.placeID).fetchOne(db)! }
    #expect(savedPlace.mapItemIdentifier == nil)

    let model = ListImportModel(extraction: ListExtractionResult(
      entries: [ExtractedListEntry(rank: 1, name: "No ID Cafe")], rung: .itemList),
      matching: ListMatchingResult(matches: [.notFound], throttleRetries: 0), pageURL: "https://example.com/cafes")
    let savedLists = try await database.read { db in try PlaceList.fetchAll(db) }
    let savedEntries = try await database.read { db in try PlaceListEntry.fetchAll(db) }
    let savedPlaces = try await database.read { db in try Place.fetchAll(db) }
    model.prepareReimport(lists: savedLists, entries: savedEntries, places: savedPlaces)
    #expect(model.incoming.rows.first?.savedPlaceID == savedPlace.id)
    _ = try await model.importButtonTapped(householdID: household.id)

    let finalRows = try await database.read { db in try PlaceListEntry.where { $0.listID.eq(initial.list.id) }.fetchAll(db) }
    let finalPlaces = try await database.read { db in try Place.fetchAll(db) }
    #expect(finalRows.count == 1)
    #expect(finalRows.first?.id == originalEntry.id)
    #expect(finalRows.first?.leftOn == nil)
    #expect(finalPlaces.count == 1)
  }

  @Test func resolvingAnIncomingRowUpdatesTheExistingEntryAndSkipRestoresLeftEntry() async throws {
    let household = Household(id: UUID())
    let mapPlace = MapPlace(id: UUID(), name: "Cafe", latitude: 40.7, longitude: -73.9)
    try await database.write { db in try Household.insert { Household.Draft(household) }.execute(db) }
    let list = try await database.write { db in
      try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Cafe list",
        publisher: nil, pageURL: "https://example.com/cafes", entries: [
          PlaceListImportEntry(place: mapPlace, kind: .coffee, rank: 1, nameAsListed: "Old name")
        ], now: .now, ids: UUID.init, in: db)
    }
    let originalEntry = try await database.read { db in try PlaceListEntry.where { $0.listID.eq(list.list.id) }.fetchOne(db)! }
    let savedPlace = try await database.read { db in try Place.find(originalEntry.placeID).fetchOne(db)! }

    let model = ListImportModel(extraction: ListExtractionResult(
      entries: [ExtractedListEntry(rank: 2, name: "New name")], rung: .itemList),
      matching: ListMatchingResult(matches: [.notFound], throttleRetries: 0), pageURL: list.list.pageURL)
    let lists = try await database.read { db in try PlaceList.fetchAll(db) }
    let entries = try await database.read { db in try PlaceListEntry.fetchAll(db) }
    let places = try await database.read { db in try Place.fetchAll(db) }
    model.prepareReimport(lists: lists, entries: entries, places: places)
    let row = try #require(model.incoming.rows.first)
    #expect(model.leftEntries.map(\.id) == [originalEntry.id])
    model.resolve(rowID: row.id, to: MapPlace(id: savedPlace.id, name: savedPlace.name,
      latitude: savedPlace.latitude, longitude: savedPlace.longitude))
    #expect(model.leftEntries.isEmpty)
    #expect(model.incoming.rows.first?.existingListEntry == nil)
    #expect(model.incoming.rows.first?.savedPlaceID == savedPlace.id)
    model.skip(rowID: row.id)
    #expect(model.leftEntries.map(\.id) == [originalEntry.id])

    model.undoSkip(rowID: row.id)
    model.resolve(rowID: row.id, to: MapPlace(id: savedPlace.id, name: savedPlace.name,
      latitude: savedPlace.latitude, longitude: savedPlace.longitude))
    try await database.write { db in
      try PlaceListEntry.find(originalEntry.id).update {
        $0.leftOn = #bind(Date(timeIntervalSince1970: 1_700_000_000))
      }.execute(db)
    }
    _ = try await model.importButtonTapped(householdID: household.id)
    let final = try await database.read { db in try PlaceListEntry.find(originalEntry.id).fetchOne(db) }
    #expect(final?.leftOn == nil)
    #expect(try await database.read { db in try PlaceListEntry.where { $0.listID.eq(list.list.id) }.fetchAll(db).count } == 1)
  }

  @Test func updateTitleCountsEntriesThatLeftTheList() {
    let householdID = UUID()
    let listID = UUID()
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let place = Place(id: UUID(), householdID: householdID, name: "Former cafe", latitude: 40.7, longitude: -73.9)
    let list = PlaceList(id: listID, householdID: householdID, title: "Cafe list",
      pageURL: "https://example.com/cafes", importedAt: date, createdAt: date, updatedAt: date)
    let entry = PlaceListEntry(id: UUID(), listID: listID, placeID: place.id, rank: 1,
      nameAsListed: place.name, firstSeenOn: date, createdAt: date, updatedAt: date)
    let model = ListImportModel(extraction: ListExtractionResult(entries: [], rung: .itemList),
      matching: ListMatchingResult(matches: [], throttleRetries: 0), pageURL: list.pageURL)
    model.prepareReimport(lists: [list], entries: [entry], places: [place])
    #expect(model.importButtonTitle == "Update 1")
  }

  private func insert(household: Household, place: Place) async throws {
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
  }
}
