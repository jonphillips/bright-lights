import CloudKit
import Dependencies
import DependenciesTestSupport
import Foundation
import ImagingKit
import BrightLightsExtraction
import BrightLightsSchema
import MapKit
import MapPlacesKit
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct SchemaTests {
  @Dependency(\.defaultDatabase) var database

  @Test func apartmentColumnsAndRoundTrip() async throws {
    let household = Household(id: UUID())
    let home = Household.Apartment(address: "12 Imaginary Lane", latitude: 40.72, longitude: -73.96)
    try await database.write { db in
      let columns = try db.columns(in: "households").map(\.name)
      #expect(Set(["homeAddress", "homeLatitude", "homeLongitude"]).isSubset(of: Set(columns)))
      try Household.insert { Household.Draft(household) }.execute(db)
      var partial = household
      partial.homeAddress = home.address
      partial.homeLatitude = home.latitude
      #expect(partial.apartment == nil)
      partial.homeLongitude = home.longitude
      #expect(partial.apartment == home)
      partial.homeAddress = "  "
      #expect(partial.apartment == nil)
      partial.homeAddress = nil
      #expect(partial.apartment == nil)
      partial.homeAddress = home.address
      partial.homeLatitude = nil
      #expect(partial.apartment == nil)
      try Household.setApartment(home, householdID: household.id, in: db)
      #expect(try Household.find(household.id).fetchOne(db)?.apartment == home)
      try Household.setApartment(nil, householdID: household.id, in: db)
      let clearedRow = try Household.find(household.id).fetchOne(db)
      let cleared = try #require(clearedRow)
      #expect(cleared.homeAddress == nil && cleared.homeLatitude == nil && cleared.homeLongitude == nil)
    }
  }

  @Test func placeLensOperationsKeepShelfIDsWhenReorderingAndDeleteByCascade() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 10)
    let query = try PlaceQuery(kinds: [.food]).encode()
    let lensID = UUID()
    let firstID = UUID()
    let secondID = UUID()
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      _ = try PlaceLensOperations.create(id: lensID, householdID: household.id, name: "Food", baseQuery: query, now: now, in: db)
      _ = try PlaceLensOperations.addShelf(id: firstID, lensID: lensID, query: query, now: now, in: db)
      _ = try PlaceLensOperations.addShelf(id: secondID, lensID: lensID, query: query, now: now, in: db)
      try PlaceLensOperations.moveShelf(secondID, to: 0, now: now.addingTimeInterval(1), in: db)
      let reordered = PlaceLensOperations.ordered(try PlaceLensShelf.where { $0.lensID.eq(lensID) }.fetchAll(db))
      #expect(reordered.map(\.id) == [secondID, firstID])
      try PlaceLensOperations.rename(lensID, name: "Restaurants", now: now.addingTimeInterval(2), in: db)
      try PlaceLensOperations.setBaseQuery(lensID, query: try PlaceQuery(meals: [.dinner]).encode(), now: now.addingTimeInterval(3), in: db)
      try PlaceLensOperations.setShowsRemainder(lensID, false, now: now.addingTimeInterval(4), in: db)
      try PlaceLensOperations.renameShelf(firstID, title: "Dinner", now: now.addingTimeInterval(5), in: db)
      try PlaceLensOperations.renameShelf(firstID, title: "  ", now: now.addingTimeInterval(6), in: db)
      #expect(try PlaceLensShelf.find(firstID).fetchOne(db)?.title == nil)
      try PlaceLensOperations.setShelfQuery(firstID, query: try PlaceQuery(text: "pasta").encode(), title: "Dinner", now: now.addingTimeInterval(7), in: db)
      try PlaceLensOperations.removeShelf(secondID, now: now.addingTimeInterval(8), in: db)
      #expect(try PlaceLensShelf.fetchAll(db).map(\.id) == [firstID])
      #expect(try PlaceLens.find(lensID).fetchOne(db)?.name == "Restaurants")
      #expect(try PlaceLens.find(lensID).fetchOne(db)?.showsRemainder == false)
      try PlaceLensOperations.delete(lensID, in: db)
      #expect(try PlaceLensShelf.where { $0.lensID.eq(lensID) }.fetchAll(db).isEmpty)
    }
  }

  @Test func placeLensRepointUpdatesMatchingBaseAndShelfQueriesOnly() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 30)
    let oldID = UUID()
    let survivorID = UUID()
    let untouchedID = UUID()
    let lens = PlaceLens(id: UUID(), householdID: household.id, name: "Food", baseQuery: try PlaceQuery(labelIDs: [oldID]).encode(), position: 0, createdAt: now, updatedAt: now)
    let untouched = PlaceLens(id: UUID(), householdID: household.id, name: "Untouched", baseQuery: try PlaceQuery(labelIDs: [untouchedID]).encode(), position: 1, createdAt: now, updatedAt: now)
    let shelf = PlaceLensShelf(id: UUID(), lensID: lens.id, query: try PlaceQuery(labelIDs: [oldID]).encode(), position: 0, createdAt: now, updatedAt: now)
    let malformed = PlaceLensShelf(id: UUID(), lensID: lens.id, query: "{", position: 1, createdAt: now, updatedAt: now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceLens.insert { [lens, untouched].map(PlaceLens.Draft.init) }.execute(db)
      try PlaceLensShelf.insert { [shelf, malformed].map(PlaceLensShelf.Draft.init) }.execute(db)
      try PlaceLensOperations.repoint(householdID: household.id, labelID: oldID, to: survivorID, now: now.addingTimeInterval(1), in: db)
      let updated = try #require(try PlaceLens.find(lens.id).fetchOne(db))
      let untouchedLens = try #require(try PlaceLens.find(untouched.id).fetchOne(db))
      #expect(try PlaceQuery.decode(updated.baseQuery).labelIDs == [survivorID])
      #expect(try PlaceQuery.decode(untouchedLens.baseQuery).labelIDs == [untouchedID])
      #expect(try PlaceQuery.decode(PlaceLensShelf.find(shelf.id).fetchOne(db)!.query).labelIDs == [survivorID])
      #expect(try PlaceLensShelf.find(malformed.id).fetchOne(db)?.query == "{")
    }
  }

  @Test func labelMergeConvergenceAndDeletionPreserveLensQueryMeaning() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 40)
    let facet = PlaceFacet(id: UUID(), householdID: household.id, name: "Cuisine", position: 0, createdAt: now, updatedAt: now)
    let mergeSource = PlaceLabel(id: UUID(), householdID: household.id, facetID: facet.id, name: "Source", createdAt: now, updatedAt: now)
    let mergeTarget = PlaceLabel(id: UUID(), householdID: household.id, facetID: facet.id, name: "Target", createdAt: now, updatedAt: now)
    let convergenceSurvivor = PlaceLabel(id: UUID(), householdID: household.id, facetID: facet.id,
      name: "Duplicate", createdAt: now, updatedAt: now)
    let convergenceLoser = PlaceLabel(id: UUID(), householdID: household.id, facetID: facet.id,
      name: " duplicate ", createdAt: now.addingTimeInterval(1), updatedAt: now)
    let deleted = PlaceLabel(id: UUID(), householdID: household.id, facetID: facet.id, name: "Deleted", createdAt: now, updatedAt: now)
    let mergeLens = PlaceLens(id: UUID(), householdID: household.id, name: "Merge", baseQuery: try PlaceQuery(labelIDs: [mergeSource.id]).encode(), position: 0, createdAt: now, updatedAt: now)
    let convergenceLens = PlaceLens(id: UUID(), householdID: household.id, name: "Converge", baseQuery: try PlaceQuery(labelIDs: [convergenceLoser.id]).encode(), position: 1, createdAt: now, updatedAt: now)
    let deletedLens = PlaceLens(id: UUID(), householdID: household.id, name: "Delete", baseQuery: try PlaceQuery(labelIDs: [deleted.id]).encode(), position: 2, createdAt: now, updatedAt: now)
    let shelves = [
      PlaceLensShelf(id: UUID(), lensID: mergeLens.id, query: try PlaceQuery(labelIDs: [mergeSource.id]).encode(), position: 0, createdAt: now, updatedAt: now),
      PlaceLensShelf(id: UUID(), lensID: convergenceLens.id, query: try PlaceQuery(labelIDs: [convergenceLoser.id]).encode(), position: 0, createdAt: now, updatedAt: now),
      PlaceLensShelf(id: UUID(), lensID: deletedLens.id, query: try PlaceQuery(labelIDs: [deleted.id]).encode(), position: 0, createdAt: now, updatedAt: now),
    ]

    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceFacet.insert { PlaceFacet.Draft(facet) }.execute(db)
      try PlaceLabel.insert { [mergeSource, mergeTarget, convergenceSurvivor, convergenceLoser, deleted].map(PlaceLabel.Draft.init) }.execute(db)
      try PlaceLens.insert { [mergeLens, convergenceLens, deletedLens].map(PlaceLens.Draft.init) }.execute(db)
      try PlaceLensShelf.insert { shelves.map(PlaceLensShelf.Draft.init) }.execute(db)

      try PlaceLabelOperations.merge(mergeSource.id, into: mergeTarget.id, now: now.addingTimeInterval(2), in: db)
      try PlaceLabelOperations.converge(householdID: household.id, now: now.addingTimeInterval(3), in: db)
      try PlaceLabelOperations.delete(label: deleted.id, in: db)

      let mergedLens = try #require(try PlaceLens.find(mergeLens.id).fetchOne(db))
      let convergedLens = try #require(try PlaceLens.find(convergenceLens.id).fetchOne(db))
      let untouchedLens = try #require(try PlaceLens.find(deletedLens.id).fetchOne(db))
      #expect(try PlaceQuery.decode(mergedLens.baseQuery).labelIDs == [mergeTarget.id])
      #expect(try PlaceQuery.decode(convergedLens.baseQuery).labelIDs == [convergenceSurvivor.id])
      #expect(try PlaceQuery.decode(untouchedLens.baseQuery).labelIDs == [deleted.id])
      let shelfQueries = try PlaceLensShelf.fetchAll(db).reduce(into: [UUID: Set<UUID>]()) { result, shelf in
        result[shelf.lensID] = try PlaceQuery.decode(shelf.query).labelIDs
      }
      #expect(shelfQueries[mergeLens.id] == [mergeTarget.id])
      #expect(shelfQueries[convergenceLens.id] == [convergenceSurvivor.id])
      #expect(shelfQueries[deletedLens.id] == [deleted.id])
    }
  }

  @Test func placeListsConvergeByCanonicalPageAndMergeEntries() async throws {
    let household = Household(id: UUID())
    let otherHousehold = Household(id: UUID())
    let day1 = Date(timeIntervalSince1970: 100)
    let day2 = Date(timeIntervalSince1970: 200)
    let day3 = Date(timeIntervalSince1970: 300)
    let older = PlaceList(id: UUID(), householdID: household.id, title: "Original", pageURL: "https://example.test/guide",
      importedAt: day1, createdAt: day1, updatedAt: day1, coverage: .whole)
    let newer = {
      var list = PlaceList(id: UUID(), householdID: household.id, title: "Copy", shortName: "Guide",
      pageURL: "https://EXAMPLE.test/guide/?utm_source=test#top", importedAt: day2, createdAt: day2, updatedAt: day2,
      coverage: .partial)
      list.publisherIcon = Data([1, 2, 3])
      return list
    }()
    let other = PlaceList(id: UUID(), householdID: otherHousehold.id, title: "Other household",
      pageURL: "https://example.test/guide", importedAt: day2, createdAt: day2, updatedAt: day2)
    let places = [
      Place(id: UUID(), householdID: household.id, name: "Shared", latitude: 40, longitude: -73),
      Place(id: UUID(), householdID: household.id, name: "Only copy", latitude: 40, longitude: -73)
    ]
    let current = PlaceListEntry(id: UUID(), listID: older.id, placeID: places[0].id, rank: nil,
      nameAsListed: "Shared", firstSeenOn: day2, createdAt: day1, updatedAt: day1, mentions: 8)
    let sharedCopy = PlaceListEntry(id: UUID(), listID: newer.id, placeID: places[0].id, rank: 8,
      nameAsListed: "Shared copy", ratingAsListed: "4 stars", detailsAsListed: "Details", firstSeenOn: day1,
      leftOn: day3, createdAt: day2, updatedAt: day2, mentions: 3)
    let uniqueCopy = PlaceListEntry(id: UUID(), listID: newer.id, placeID: places[1].id, rank: 3,
      nameAsListed: "Only copy", firstSeenOn: day2, createdAt: day2, updatedAt: day2)
    let lens = PlaceLens(id: UUID(), householdID: household.id, name: "Guide",
      baseQuery: try PlaceQuery(listIDs: [newer.id]).encode(), position: 0, createdAt: day1, updatedAt: day1)
    let shelf = PlaceLensShelf(id: UUID(), lensID: lens.id,
      query: try PlaceQuery(listIDs: [newer.id]).encode(), position: 0, createdAt: day1, updatedAt: day1)

    try await database.write { db in
      try Household.insert { Household.Draft(household); Household.Draft(otherHousehold) }.execute(db)
      try Place.insert { places.map(Place.Draft.init) }.execute(db)
      try PlaceList.insert { [older, newer, other].map(PlaceList.Draft.init) }.execute(db)
      try PlaceListEntry.insert { [current, sharedCopy, uniqueCopy].map(PlaceListEntry.Draft.init) }.execute(db)
      try PlaceLens.insert { PlaceLens.Draft(lens) }.execute(db)
      try PlaceLensShelf.insert { PlaceLensShelf.Draft(shelf) }.execute(db)

      try PlaceListOperations.converge(householdID: household.id, now: day3, in: db)
      try PlaceListOperations.converge(householdID: household.id, now: day3, in: db)

      let lists = try PlaceList.fetchAll(db)
      #expect(lists.contains { $0.id == older.id })
      #expect(lists.contains { $0.id == other.id })
      #expect(!lists.contains { $0.id == newer.id })
      let survivor = try #require(try PlaceList.find(older.id).fetchOne(db))
      #expect(survivor.title == "Original")
      #expect(survivor.shortName == "Guide")
      #expect(survivor.publisherIcon == Data([1, 2, 3]))
      // The survivor already holds the larger reading; converging keeps it rather than taking the copy's.
      #expect(survivor.coverage == .whole)
      #expect(survivor.importedAt == day2)
      let entries = try PlaceListEntry.fetchAll(db).filter { $0.listID == older.id }
      #expect(entries.count == 2)
      let merged = try #require(entries.first { $0.placeID == places[0].id })
      #expect(merged.rank == 8)
      #expect(merged.ratingAsListed == "4 stars")
      #expect(merged.detailsAsListed == "Details")
      #expect(merged.firstSeenOn == day1)
      #expect(merged.leftOn == nil)
      #expect(merged.mentions == 8)
      #expect(entries.contains { $0.placeID == places[1].id })
      #expect(try PlaceListEntry.find(sharedCopy.id).fetchOne(db) == nil)
      #expect(try PlaceQuery.decode(PlaceLens.find(lens.id).fetchOne(db)!.baseQuery).listIDs == [older.id])
      #expect(try PlaceQuery.decode(PlaceLensShelf.find(shelf.id).fetchOne(db)!.query).listIDs == [older.id])
      let movedID = PlaceListEntry.id(listID: older.id, placeID: places[1].id)
      #expect(try PlaceListEntry.find(uniqueCopy.id).fetchOne(db) == nil)
      #expect(try PlaceListEntry.find(movedID).fetchOne(db)?.listID == older.id)

      _ = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Ignored",
        publisher: nil, pageURL: "https://example.test/guide?edition=2", entries: [
          PlaceListImportEntry(place: MapPlace(id: places[1].id, name: "Only copy", latitude: 40, longitude: -73),
            savedPlaceID: places[1].id, kind: .food, rank: 9, nameAsListed: "Only copy")
        ], now: day3.addingTimeInterval(1), ids: UUID.init, in: db)
      let importedEntries = try PlaceListEntry.where { $0.listID.eq(older.id) && $0.placeID.eq(places[1].id) }.fetchAll(db)
      #expect(importedEntries.count == 1)
      #expect(importedEntries.first?.id == movedID)
      #expect(importedEntries.first?.rank == 9)
    }
  }

  @Test func placeListSurvivorsUseTotalOrderAndHouseholdScope() {
    let householdID = UUID(), otherHouseholdID = UUID(), date = Date(timeIntervalSince1970: 10)
    let firstID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let secondID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    func list(_ id: UUID, householdID: UUID, coverage: CrowdCoverage? = nil) -> PlaceList {
      PlaceList(id: id, householdID: householdID, title: id.uuidString, pageURL: "https://example.test/page/",
        importedAt: date, createdAt: date, updatedAt: date, coverage: coverage)
    }
    let a = list(firstID, householdID: householdID, coverage: .partial)
    var b = list(secondID, householdID: householdID, coverage: .whole)
    b.publisherIcon = Data([4])
    let other = list(UUID(), householdID: otherHouseholdID)
    let input = [b, other, a]
    let survivors = PlaceListSurvivors.survivorIDs(in: input)
    #expect(survivors[a.id] == a.id)
    #expect(survivors[b.id] == a.id)
    #expect(survivors[other.id] == other.id)
    let unique = PlaceListSurvivors.uniqueLists(input)
    #expect(unique.map(\.id).contains(a.id))
    #expect(!unique.map(\.id).contains(b.id))
    #expect(unique.first(where: { $0.id == a.id })?.coverage == .whole)
    #expect(unique.first(where: { $0.id == a.id })?.publisherIcon == Data([4]))
    // The larger count wins whichever copy holds it: the loser's for one place, the survivor's for the other.
    let loserLarger = UUID(), survivorLarger = UUID()
    let entries = [(a.id, loserLarger, 3), (b.id, loserLarger, 8), (a.id, survivorLarger, 9), (b.id, survivorLarger, 2)]
      .map { listID, placeID, mentions in
        PlaceListEntry(id: UUID(), listID: listID, placeID: placeID, rank: nil, nameAsListed: "Place",
          firstSeenOn: date, createdAt: date, updatedAt: date, mentions: mentions)
      }
    let merged = PlaceListSurvivors.entriesBySurvivor(lists: input, entries: entries)[a.id] ?? []
    #expect(merged.first { $0.placeID == loserLarger }?.mentions == 8)
    #expect(merged.first { $0.placeID == survivorLarger }?.mentions == 9)
  }

  @Test func importingDuplicatePageConvergesBeforeUpdatingTheSurvivor() async throws {
    let household = Household(id: UUID())
    let earlier = Date(timeIntervalSince1970: 10)
    let later = Date(timeIntervalSince1970: 20)
    let older = PlaceList(id: UUID(), householdID: household.id, title: "Saved title",
      pageURL: "https://example.test/page", importedAt: earlier, createdAt: earlier, updatedAt: earlier)
    let duplicate = PlaceList(id: UUID(), householdID: household.id, title: "Duplicate",
      pageURL: "https://example.test/page/?ref=copy", importedAt: earlier, createdAt: later, updatedAt: later)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceList.insert { PlaceList.Draft(older); PlaceList.Draft(duplicate) }.execute(db)

      let result = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Ignored",
        publisher: "Ignored", pageURL: "https://EXAMPLE.test/page?tracking=1", entries: [], now: later,
        ids: UUID.init, in: db)

      #expect(result.list.id == older.id)
      #expect(result.list.title == "Saved title")
      #expect(result.list.importedAt == later)
      #expect(try PlaceList.where { $0.householdID.eq(household.id) }.fetchAll(db).map(\.id) == [older.id])
    }
  }

  @Test func bulkListLabelingPreviewsAndWritesTheSameNeighborhoods() async throws {
    let household = Household(id: UUID()), now = Date(timeIntervalSince1970: 10)
    let neighborhood = PlaceFacet(id: UUID(), householdID: household.id, name: "Neighborhood", seedKey: .neighborhood,
      position: 0, createdAt: now, updatedAt: now)
    let loose = PlaceFacet(id: UUID(), householdID: household.id, name: "Cuisine", seedKey: .cuisine,
      position: 1, createdAt: now, updatedAt: now)
    let greenpoint = PlaceLabel(id: UUID(), householdID: household.id, facetID: neighborhood.id,
      name: "Greenpoint", createdAt: now, updatedAt: now)
    let cheap = PlaceLabel(id: UUID(), householdID: household.id, name: "cheap eats", createdAt: now, updatedAt: now)
    let places = [
      Place(id: UUID(), householdID: household.id, name: "Has one", latitude: 40.7, longitude: -73.9),
      Place(id: UUID(), householdID: household.id, name: "Greenpoint A", latitude: 40.71, longitude: -73.9),
      Place(id: UUID(), householdID: household.id, name: "Greenpoint B", latitude: 40.72, longitude: -73.9),
      Place(id: UUID(), householdID: household.id, name: "Williamsburg", latitude: 40.73, longitude: -73.9),
      Place(id: UUID(), householdID: household.id, name: "Outside", latitude: 0, longitude: 0)
    ]
    let originalAuthorID = UUID()
    let initialAssignments = [
      PlaceLabelAssignment(id: PlaceLabelAssignment.id(placeID: places[0].id, labelID: greenpoint.id),
        placeID: places[0].id, labelID: greenpoint.id, createdAt: now),
      PlaceLabelAssignment(id: PlaceLabelAssignment.id(placeID: places[0].id, labelID: cheap.id),
        placeID: places[0].id, labelID: cheap.id, authorID: originalAuthorID, createdAt: now)
    ]
    let labeling = PlaceListLabeling(addNeighborhoods: true, labelIDs: [cheap.id, greenpoint.id])
    let lookup: @Sendable (Double, Double) -> String? = { latitude, _ in
      switch latitude { case 40.71, 40.72: "Long Island City"; case 40.73: "Williamsburg"; default: nil }
    }

    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceFacet.insert { PlaceFacet.Draft(neighborhood); PlaceFacet.Draft(loose) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(greenpoint); PlaceLabel.Draft(cheap) }.execute(db)
      try Place.insert { places.map(Place.Draft.init) }.execute(db)
      try PlaceLabelAssignment.insert { initialAssignments.map(PlaceLabelAssignment.Draft.init) }.execute(db)
      let vocabulary = PlaceVocabulary.make(householdID: household.id, facets: [neighborhood, loose],
        labels: [greenpoint, cheap], assignments: initialAssignments)
      let preview = PlaceListLabeling.preview(places: places, assignments: initialAssignments, vocabulary: vocabulary,
        addNeighborhoods: true, labelIDs: labeling.labelIDs, neighborhoodName: lookup)
      #expect(preview.summary.neighborhoods == [
        .init(name: "Long Island City", count: 2, isNew: true),
        .init(name: "Williamsburg", count: 1, isNew: true)
      ])
      #expect(preview.summary.alreadyHadNeighborhood == 1)
      #expect(preview.summary.noMapName == 1)
      #expect(Dictionary(uniqueKeysWithValues: preview.summary.chosenLabels.map { ($0.name, $0.count) })
        == ["cheap eats": 4, "Greenpoint": 1])

      let summary = try PlaceLabelOperations.applyBulk(labeling, to: places, householdID: household.id,
        neighborhoodName: lookup, authorID: nil, now: now, ids: UUID.init, in: db)
      #expect(summary == preview.summary)
      let assignments = try PlaceLabelAssignment.fetchAll(db)
      let resultingVocabulary = try PlaceVocabulary.read(householdID: household.id, in: db)
      let byName = Dictionary(uniqueKeysWithValues: resultingVocabulary.facets.first(where: { $0.seedKey == .neighborhood })!.labels.map { ($0.name, $0.id) })
      #expect(assignments.first { $0.placeID == places[0].id && $0.labelID == cheap.id }?.authorID == originalAuthorID)
      #expect(assignments.contains { $0.placeID == places[0].id && $0.labelID == greenpoint.id })
      #expect(assignments.contains { $0.placeID == places[1].id && $0.labelID == byName["Long Island City"] })
      #expect(assignments.contains { $0.placeID == places[2].id && $0.labelID == byName["Long Island City"] })
      #expect(assignments.contains { $0.placeID == places[3].id && $0.labelID == byName["Williamsburg"] })
      #expect(assignments.filter { $0.placeID == places[4].id }.contains { $0.labelID == cheap.id })
      #expect(assignments.filter { $0.placeID == places[4].id }.contains { $0.labelID == greenpoint.id })
      #expect(assignments.filter { $0.placeID == places[0].id }.contains { $0.labelID == cheap.id })
      #expect(assignments.filter { $0.placeID == places[0].id && $0.labelID != cheap.id }.count == 1)
    }
  }

  @Test func registryVersionComparesDottedComponents() {
    #expect(RegistryVersion(rawValue: "1.10")! > RegistryVersion(rawValue: "1.9")!)
    #expect(RegistryVersion(rawValue: "1.3")! == RegistryVersion(rawValue: "1.3.0")!)
    #expect(RegistryVersion(rawValue: "2.0")! > RegistryVersion(rawValue: "1.99")!)
    #expect(RegistryVersion(rawValue: "one.two") == nil)
  }

  @Test func registry110SeedsReviewedSources() async throws {
    try await database.write { db in
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let sources = try Source.fetchAll(db)
      let byID = Dictionary(uniqueKeysWithValues: sources.map { ($0.registryID, $0) })
      #expect(try Household.fetchAll(db).first?.registryVersion == "1.10")
      for id in ["babys-all-right", "forest-hills", "brooklyn-paramount", "irving-plaza", "bell-house",
        "playwrights-horizons", "timeout-ny", "vulture", "new-yorker"] {
        let source = try #require(byID[id])
        #expect(source.mode == .manual)
        #expect(source.method == "manual")
        #expect(source.cadence == "weekly")
      }
      let forestHills = try #require(byID["forest-hills"])
      #expect(forestHills.listingURL == "https://foresthillsstadium.com/calendar")
      let babysAllRight = try #require(byID["babys-all-right"])
      #expect(babysAllRight.listingURL == "https://wl.seetickets.us/BabysAllRightBrooklyn")
      #expect(babysAllRight.registeredHosts.contains("wl.seetickets.us"))
      let gotham = try #require(byID["gotham-comedy"])
      #expect(gotham.mode == .automated)
      #expect(gotham.method == "model_chunked")
    }
  }

  @Test func macStoreLivesInEachConfigurationsAppGroup() {
    let home = URL(fileURLWithPath: "/Users/someone")
    #expect(BrightLightsStorage.macDatabaseURL(home: home, isDebug: false).path
      == "/Users/someone/Library/Group Containers/group.com.jonphillips.BrightLights/BrightLights-Production.sqlite")
    #expect(BrightLightsStorage.macDatabaseURL(home: home, isDebug: true).path
      == "/Users/someone/Library/Group Containers/group.com.jonphillips.BrightLights.dev/SQLiteData.db")
  }

  @Test func chatSnapshotUsesSeparateProductionAndDevelopmentFiles() {
    let home = URL(fileURLWithPath: "/Users/someone")
    #expect(BrightLightsStorage.chatSnapshotURL(home: home, isDebug: false).path
      == "/Users/someone/Library/Application Support/BrightLights/chat-snapshot.sqlite")
    #expect(BrightLightsStorage.chatSnapshotURL(home: home, isDebug: true).path
      == "/Users/someone/Library/Application Support/BrightLights/chat-snapshot-development.sqlite")
  }

  @Test func chatSnapshotIsAReadOnlyCopyWithoutPictures() async throws {
    let householdID = UUID(), placeID = UUID()
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    try await database.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented Household", createdAt: date)) }
        .execute(db)
      try Place.insert { Place.Draft(Place(id: placeID, householdID: householdID, name: "Invented Bistro",
        latitude: 40.7, longitude: -73.9, createdAt: date, updatedAt: date)) }.execute(db)
      let image = ProcessedImage(display: Data([1, 2]), thumbnail: Data([3]), width: 1, height: 1)
      let row = PlaceImage(id: UUID(), placeID: placeID, image: image, sourceKind: .website, createdAt: date)
      try PlaceImage.insert { PlaceImage.Draft(row) }.execute(db)
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let destination = directory.appendingPathComponent("BrightLights/chat-snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: database, to: destination)

    var configuration = Configuration()
    configuration.readonly = true
    let snapshot = try DatabaseQueue(path: destination.path, configuration: configuration)
    try await snapshot.read { db in
      let applied = try BrightLightsDatabaseMigrations.makeMigrator().appliedIdentifiers(db)
      let known = Set(BrightLightsDatabaseMigrations.makeMigrator().migrations)
      let places = try Place.fetchAll(db)
      let images = try PlaceImage.fetchAll(db)
      let journalMode = try String.fetchOne(db, sql: "PRAGMA journal_mode")?.lowercased()
      #expect(applied == known)
      #expect(places.map(\.name).contains("Invented Bistro"))
      #expect(images.isEmpty)
      #expect(journalMode == "delete")
    }
    #expect(!FileManager.default.fileExists(atPath: destination.path + "-wal"))
    #expect(!FileManager.default.fileExists(atPath: destination.path + "-shm"))
  }

  @Test func chatSnapshotReplacementLeavesAReadableDatabase() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = try DatabaseQueue()
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(source)
    let destination = directory.appendingPathComponent("chat-snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: source, to: destination)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(source)
    try BrightLightsChatSnapshot.write(from: source, to: destination)
    let newReader = try DatabaseQueue(path: destination.path)
    let applied = try newReader.read { try BrightLightsDatabaseMigrations.makeMigrator().appliedIdentifiers($0) }
    #expect(applied == Set(BrightLightsDatabaseMigrations.makeMigrator().migrations))
  }

  @Test func failedChatSnapshotWriteKeepsTheOldSnapshotAndLeavesNoTemporaryFile() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
      try? FileManager.default.removeItem(at: directory)
    }
    let source = try DatabaseQueue()
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(source)
    let destination = directory.appendingPathComponent("chat-snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: source, to: destination)
    let before = try Data(contentsOf: destination)

    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
    #expect(throws: (any Error).self) { try BrightLightsChatSnapshot.write(from: source, to: destination) }

    #expect(try Data(contentsOf: destination) == before)
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["chat-snapshot.sqlite"])
  }

  @Test func tasteNoteEditabilityAndSubjectPrefill() {
    let authorID = UUID()
    let note = TasteNote(id: UUID(), householdID: UUID(), authorID: authorID, body: "A note")
    let listing = Listing(
      id: UUID(), sourceID: UUID(), stableKey: "show", title: "The Show",
      startsAt: Date(timeIntervalSince1970: 10), rung: .model, capturedBy: .mac
    )

    #expect(note.isEditable(by: authorID))
    #expect(!note.isEditable(by: UUID()))
    #expect(!note.isEditable(by: nil))
    #expect(TasteNote(id: UUID(), householdID: UUID(), body: "No author").isEditable(by: UUID()))
    #expect(TasteNote.defaultSubject(for: listing, performerNames: ["First Performer", "Second Performer"]) == "First Performer")
    #expect(TasteNote.defaultSubject(for: listing, performerNames: []) == "The Show")
  }

  @Test func personIdentityIsStableAndBindingOnlyFillsAnEmptyName() async throws {
    let recordName = "cloudkit-record-name"
    let household = Household(id: UUID())
    let id = Person.id(householdID: household.id, recordName: recordName)
    #expect(id == Person.id(householdID: household.id, recordName: recordName))
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Person.insert { Person.Draft(Person(
        id: id, householdID: household.id, iCloudUserRecordName: recordName
      )) }.execute(db)
      #expect(try Person.bind(recordName: recordName, participantGivenName: "Wendy", in: household, db: db) == id)
      #expect(try Person.bind(recordName: recordName, participantGivenName: "Changed", in: household, db: db) == id)
      #expect(try Person.find(id).fetchOne(db)?.displayName == "Wendy")
    }
  }

  @Test func sharingStatesDistinguishesOwnersAndOmitsMissingMetadata() async throws {
    let privateHousehold = Household(id: UUID())
    let sharedHousehold = Household(id: UUID())
    let missingHousehold = Household(id: UUID())
    try await database.write { db in
      try db.execute(sql: """
        INSERT INTO "sqlitedata_icloud_metadata"
          ("recordPrimaryKey", "recordType", "zoneName", "ownerName", "userModificationTime")
        VALUES (?, 'households', 'test-zone', ?, 0), (?, 'households', 'test-zone', ?, 0)
        """, arguments: [
          privateHousehold.id.uuidString.lowercased(), CKCurrentUserDefaultName,
          sharedHousehold.id.uuidString.lowercased(), "another-owner"
        ])
      let states = try Household.sharingStates(in: db)
      #expect(states[privateHousehold.id] == .private)
      #expect(states[sharedHousehold.id] == .sharedWithMe)
      #expect(states[missingHousehold.id] == nil)
      let survivor = Household.survivor(in: [privateHousehold, sharedHousehold, missingHousehold]) {
        states[$0.id, default: .private]
      }
      #expect(survivor.id == sharedHousehold.id)
    }
  }

  @Test func sharedHouseholdSurvivorIsIndependentOfInputOrder() {
    let households = [
      Household(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, createdAt: Date(timeIntervalSince1970: 1)),
      Household(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, createdAt: Date(timeIntervalSince1970: 2)),
      Household(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, createdAt: Date(timeIntervalSince1970: 3))
    ]
    let states: [UUID: HouseholdSharing] = [
      households[0].id: .private, households[1].id: .sharedByMe, households[2].id: .sharedWithMe
    ]
    let forward = Household.survivor(in: households) { states[$0.id, default: .private] }
    let reverse = Household.survivor(in: Array(households.reversed())) { states[$0.id, default: .private] }
    #expect(forward.id == households[2].id)
    #expect(reverse.id == forward.id)

    let tied = [
      Household(id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!, createdAt: Date(timeIntervalSince1970: 4)),
      Household(id: UUID(uuidString: "00000000-0000-0000-0000-000000000005")!, createdAt: Date(timeIntervalSince1970: 4))
    ]
    for state in HouseholdSharing.allCases {
      let expected = tied.map(\.id).min { $0.uuidString < $1.uuidString }!
      let tiedWinner = Household.survivor(in: tied) { _ in state }
      #expect(tiedWinner.id == expected)
    }
    #expect(HouseholdSharing.allCases == [.private, .sharedByMe, .sharedWithMe])

    let pair = [
      Household(id: UUID(uuidString: "00000000-0000-0000-0000-000000000010")!, createdAt: Date(timeIntervalSince1970: 1)),
      Household(id: UUID(uuidString: "00000000-0000-0000-0000-000000000020")!, createdAt: Date(timeIntervalSince1970: 2))
    ]
    let rank: (HouseholdSharing) -> Int = {
      switch $0 {
      case .private: 0
      case .sharedByMe: 1
      case .sharedWithMe: 2
      }
    }
    for leftState in HouseholdSharing.allCases {
      for rightState in HouseholdSharing.allCases {
        let states = [pair[0].id: leftState, pair[1].id: rightState]
        let winner = Household.survivor(in: pair) { states[$0.id, default: .private] }
        let expected = rank(leftState) == rank(rightState)
          ? pair[0].id
          : (rank(leftState) > rank(rightState) ? pair[0].id : pair[1].id)
        #expect(winner.id == expected)
      }
    }
  }

  @Test func reactionAttributionIsShownOnlyForNamedOtherPeople() {
    #expect(Reaction.attributedTitle(kind: .interested, authorName: "Wendy", isCurrentPerson: false) == "Interested · Wendy")
    #expect(Reaction.attributedTitle(kind: .interested, authorName: "Jon", isCurrentPerson: true) == "Interested")
    #expect(Reaction.attributedTitle(kind: .interested, authorName: "", isCurrentPerson: false) == "Interested")
  }

  @Test func expectedCloudKitFieldsCoverTheMigratedSchema() async throws {
    let root = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    let text = try String(contentsOf: root.appendingPathComponent("cloudkit-expected-fields.txt"), encoding: .utf8)
    // Blank lines and stray spaces stay in, so the count below catches them. TestFlight's schema gate reads a
    // blank line as a field with no name, which Production never has.
    let rows = text.split(separator: "\n", omittingEmptySubsequences: false).dropLast(text.hasSuffix("\n") ? 1 : 0)
    let fields = rows.compactMap { row -> (String, String)? in
      let pieces = row.split(separator: " ", omittingEmptySubsequences: false)
      guard pieces.count == 2 else { return nil }
      return (String(pieces[0]), String(pieces[1]))
    }
    #expect(fields.count == rows.count)
    let tables = Set(fields.map(\.0))
    #expect(tables == ["households", "sources", "listings", "stays", "reactions", "tasteRecords", "people", "tasteNotes", "places", "placeVisits", "stayPlanItems", "tableOutcomes", "placeLists", "placeListEntries", "placeImages", "placeFacets", "placeLabels", "placeLabelAssignments", "placeLenses", "placeLensShelves", "artistPlays"])
    try await database.read { db in
      for table in tables {
        let listed = Set(fields.filter { $0.0 == table }.map(\.1))
        let schema = try db.columns(in: table)
        let columns = Set(schema.map(\.name))
        for column in schema where column.type.uppercased() == "BLOB" {
          #expect(listed.contains("\(column.name)_hash"))
        }
        let metadataPrefix = "sqlitedata_icloud_userModificationTime_"
        #expect(columns.isSubset(of: listed))
        #expect(listed.subtracting(columns).allSatisfy {
          $0 == "sqlitedata_icloud_userModificationTime"
            || ($0.hasSuffix("_hash") && columns.contains(String($0.dropLast(5))))
            || ($0.hasPrefix(metadataPrefix) && columns.contains(String($0.dropFirst(metadataPrefix.count))))
        })
      }
    }
  }

  @Test func placeImageMigrationAndOperationsKeepAStableCoverOrder() async throws {
    let household = Household(id: UUID())
    let place = MapPlace(id: UUID(), name: "Sample Cafe", latitude: 40.7, longitude: -73.9)
    let processed = ProcessedImage(display: Data([1, 2]), thumbnail: Data([3]), width: 1, height: 1)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let saved = try PlaceOperations.add(place, kind: .food, householdID: household.id, in: db)
      let first = try #require(try PlaceImageOperations.addIfNone(processed, to: saved.id, source: .photos,
        now: Date(timeIntervalSince1970: 1), id: UUID(), in: db))
      #expect(try PlaceImageOperations.addIfNone(processed, to: saved.id, source: .website,
        now: Date(timeIntervalSince1970: 1.5), id: UUID(), in: db) == nil)
      #expect(try PlaceImageOperations.addIfNone(processed, to: UUID(), source: .website,
        now: Date(timeIntervalSince1970: 1.5), id: UUID(), in: db) == nil)
      let second = try PlaceImageOperations.add(processed, to: saved.id, source: .website,
        sourceURL: "https://example.test/photo.jpg", now: Date(timeIntervalSince1970: 2), id: UUID(), in: db)
      #expect(try PlaceImageOperations.images(for: saved.id, in: db).map(\.id) == [first.id, second.id])
      try PlaceImageOperations.makeCover(second.id, in: db)
      #expect(try PlaceImageOperations.images(for: saved.id, in: db).map(\.id) == [second.id, first.id])
      try PlaceImageOperations.move(placeID: saved.id, fromOffsets: IndexSet(integer: 0), toOffset: 2, in: db)
      #expect(try PlaceImageOperations.images(for: saved.id, in: db).map(\.id) == [first.id, second.id])
      try PlaceImageOperations.remove(first.id, in: db)
      #expect(try PlaceImageOperations.images(for: saved.id, in: db).map(\.position) == [0])
      let coverRows = try PlaceImageCoverProjection.query.fetchAll(db)
      #expect(PlaceImageCoverProjection.make(coverRows)[saved.id]?.id == second.id)
      for index in 0..<3 {
        try PlaceImageOperations.add(processed, to: saved.id, source: .photos, now: Date(timeIntervalSince1970: Double(index + 3)), id: UUID(), in: db)
      }
      #expect(throws: PlaceImageError.full) {
        try PlaceImageOperations.add(processed, to: saved.id, source: .photos, now: .now, id: UUID(), in: db)
      }
      try PlaceOperations.deletePlace(saved.id, in: db)
      #expect(try PlaceImageOperations.images(for: saved.id, in: db).isEmpty)
      #expect(throws: PlaceImageError.placeMissing) {
        try PlaceImageOperations.add(processed, to: saved.id, source: .photos, now: .now, id: UUID(), in: db)
      }
    }
    try await database.read { db in
      let columns = Set(try db.columns(in: "placeImages").map(\.name))
      #expect(columns == ["id", "placeID", "display", "thumbnail", "width", "height", "sourceKind", "sourceURL", "position", "createdAt"])
      #expect(try db.indexes(on: "placeImages").contains { $0.name == "index_placeImages_on_placeID" && $0.columns == ["placeID"] })
    }
  }

  @Test func labelsNormalizeAssignAndReadDistinctPlaceCounts() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_000)
    let place = MapPlace(id: UUID(), name: "Sample Restaurant", latitude: 40.7, longitude: -73.9)
    let authorID = UUID()
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let savedPlace = try PlaceOperations.add(place, kind: .food, householdID: household.id, now: now, id: UUID(), in: db)
      let facet = try PlaceLabelOperations.createFacet(name: "Cuisine", householdID: household.id, now: now, id: UUID(), in: db)
      let label = try PlaceLabelOperations.createLabel(name: "Sìchuān!", facetID: facet.id,
        householdID: household.id, now: now, id: { UUID() }, in: db)
      let same = try PlaceLabelOperations.createLabel(name: " sichuan ", facetID: facet.id,
        householdID: household.id, now: now, id: { UUID() }, in: db)
      #expect(same.id == label.id)
      try PlaceLabelOperations.assign(labelID: label.id, to: savedPlace.id, authorID: authorID, now: now, in: db)
      try PlaceLabelOperations.assign(labelID: label.id, to: savedPlace.id, authorID: nil, now: now.addingTimeInterval(5), in: db)
      let rows = try PlaceLabelAssignment.where { $0.placeID.eq(savedPlace.id) }.fetchAll(db)
      #expect(rows.count == 1)
      #expect(rows.first?.authorID == authorID)
      let vocabulary = try PlaceVocabulary.read(householdID: household.id, in: db)
      #expect(vocabulary.facets.first?.labels.first?.name == "Sìchuān!")
      #expect(vocabulary.facets.first?.labels.first?.placeCount == 1)
      #expect(vocabulary.survivorIDs[label.id] == label.id)
    }
  }

  @Test func sharedByMeHouseholdIsSeeded() async throws {
    try await database.write { db in
      let household = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 1))
      try Household.insert { Household.Draft(household) }.execute(db)
      _ = try Household.ensureDefault(in: db, sharing: { _ in .sharedByMe }, now: Date(timeIntervalSince1970: 10))
      let facets = try PlaceFacet.where { $0.householdID.eq(household.id) }.fetchAll(db)
      #expect(Set(facets.map(\.id)) == Set(PlaceFacetSeed.allCases.map { PlaceFacet.seededID(householdID: household.id, seed: $0) }))
    }
  }

  @Test func recreatingARenamedLabelsOldNameGetsARandomID() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 10)
    let fallback = UUID()
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let original = try PlaceLabelOperations.createLabel(name: "Sample", facetID: nil, householdID: household.id,
        now: now, id: { UUID() }, in: db)
      #expect(original.id == PlaceLabel.id(householdID: household.id, facetID: nil, normalizedName: "sample"))
      try PlaceLabelOperations.rename(original.id, to: "Renamed sample", now: now, in: db)
      let recreated = try PlaceLabelOperations.createLabel(name: "Sample", facetID: nil, householdID: household.id,
        now: now, id: { fallback }, in: db)
      #expect(recreated.id == fallback)
      #expect(try PlaceLabel.find(original.id).fetchOne(db)?.name == "Renamed sample")
    }
  }

  @Test func looseLabelsDeduplicateAndRaiseNameClashes() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 10)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let facet = try PlaceLabelOperations.createFacet(name: "Mood", householdID: household.id, now: now, id: UUID(), in: db)
      let loose = try PlaceLabelOperations.createLabel(name: "Takeout", facetID: nil, householdID: household.id,
        now: now, id: { UUID() }, in: db)
      #expect(try PlaceLabelOperations.createLabel(name: "takeout", facetID: nil, householdID: household.id,
        now: now, id: { UUID() }, in: db).id == loose.id)
      let other = try PlaceLabelOperations.createLabel(name: "Date night", facetID: nil, householdID: household.id,
        now: now, id: { UUID() }, in: db)
      #expect(throws: PlaceLabelError.nameTaken(loose.id)) {
        try PlaceLabelOperations.rename(other.id, to: "TAKEOUT", now: now, in: db)
      }
      let faceted = try PlaceLabelOperations.createLabel(name: "Takeout", facetID: facet.id, householdID: household.id,
        now: now, id: { UUID() }, in: db)
      #expect(throws: PlaceLabelError.nameTaken(loose.id)) {
        try PlaceLabelOperations.move(faceted.id, toFacet: nil, now: now, in: db)
      }
      #expect(try PlaceLabel.where { $0.householdID.eq(household.id) }.fetchAll(db).filter { $0.facetID == nil }.count == 2)
    }
  }

  @Test func defaultHouseholdSeedsStableFacets() async throws {
    try await database.write { db in
      let household = try Household.ensureDefault(in: db, sharing: { _ in .private }, now: Date(timeIntervalSince1970: 10), ids: { UUID() })
      let facets = try PlaceFacet.where { $0.householdID.eq(household.id) }.fetchAll(db)
      #expect(facets.count == 2)
      #expect(facets.first(where: { $0.seedKey == .neighborhood })?.id == PlaceFacet.seededID(householdID: household.id, seed: .neighborhood))
      #expect(facets.first(where: { $0.seedKey == .cuisine })?.position == 1)
      #expect(facets.first(where: { $0.seedKey == .cuisine })?.name == PlaceFacetSeed.cuisine.title)
      #expect(Set(facets.compactMap(\.seedKey)) == Set(PlaceFacetSeed.allCases))
    }
  }

  @Test func labelsV13TablesAndIndexesExist() async throws {
    try await database.read { db in
      #expect(Set(try db.columns(in: "placeFacets").map(\.name)) == ["id", "householdID", "name", "seedKey", "position", "createdAt", "updatedAt"])
      #expect(Set(try db.columns(in: "placeLabels").map(\.name)) == ["id", "householdID", "facetID", "name", "createdAt", "updatedAt"])
      #expect(Set(try db.columns(in: "placeLabelAssignments").map(\.name)) == ["id", "placeID", "labelID", "authorID", "createdAt"])
      let indexes = Set(try ["placeFacets", "placeLabels", "placeLabelAssignments"].flatMap { try db.indexes(on: $0).map(\.name) })
      #expect(indexes.isSuperset(of: ["index_placeFacets_on_householdID", "index_placeLabels_on_householdID",
        "index_placeLabels_on_facetID", "index_placeLabelAssignments_on_placeID", "index_placeLabelAssignments_on_labelID"]))
    }
  }

  @Test func labelOperationsRejectNormalizeMoveMergeAndDelete() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 100)
    let placeA = MapPlace(id: UUID(), name: "A", latitude: 40, longitude: -73)
    let placeB = MapPlace(id: UUID(), name: "B", latitude: 40, longitude: -73)
    let authorID = UUID()
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let a = try PlaceOperations.add(placeA, kind: .food, householdID: household.id, now: now, id: UUID(), in: db)
      let b = try PlaceOperations.add(placeB, kind: .food, householdID: household.id, now: now, id: UUID(), in: db)
      let seeded = try PlaceLabelOperations.createFacet(name: " Cuisine ", householdID: household.id, now: now, id: UUID(), in: db)
      let loose = try PlaceLabelOperations.createLabel(name: "Extra", facetID: nil, householdID: household.id,
        now: now, id: { UUID() }, in: db)
      #expect(loose.name == "Extra")
      #expect(throws: PlaceLabelError.emptyName) {
        try PlaceLabelOperations.createLabel(name: "  !! ", facetID: nil, householdID: household.id, now: now, id: { UUID() }, in: db)
      }
      let normalized = try PlaceLabelOperations.createLabel(name: " Sìchuān! ", facetID: seeded.id,
        householdID: household.id, now: now, id: { UUID() }, in: db)
      #expect(normalized.name == "Sìchuān!")
      #expect(try PlaceLabelOperations.createLabel(name: "sichuan", facetID: seeded.id,
        householdID: household.id, now: now, id: { UUID() }, in: db).id == normalized.id)
      let collision = try PlaceLabelOperations.createLabel(name: "Sichuan", facetID: nil,
        householdID: household.id, now: now, id: { UUID() }, in: db)
      try PlaceLabelOperations.assign(labelID: normalized.id, to: a.id, authorID: authorID, now: now, in: db)
      try PlaceLabelOperations.assign(labelID: collision.id, to: b.id, authorID: authorID, now: now, in: db)
      #expect(throws: PlaceLabelError.nameTaken(normalized.id)) { try PlaceLabelOperations.move(collision.id, toFacet: seeded.id, now: now, in: db) }
      let target = try PlaceLabelOperations.createLabel(name: "Different", facetID: seeded.id,
        householdID: household.id, now: now, id: { UUID() }, in: db)
      try PlaceLabelOperations.assign(labelID: target.id, to: b.id, authorID: nil, now: now, in: db)
      try PlaceLabelOperations.merge(normalized.id, into: target.id, now: now.addingTimeInterval(1), in: db)
      #expect(try PlaceLabelAssignment.where { $0.labelID.eq(target.id) }.fetchAll(db).map(\.placeID).count == 2)
      #expect(try PlaceLabelAssignment.where { $0.labelID.eq(target.id) && $0.placeID.eq(a.id) }.fetchOne(db)?.authorID == authorID)
      let alternate = try PlaceLabelOperations.createLabel(name: "Alternate", facetID: seeded.id,
        householdID: household.id, now: now, id: { UUID() }, in: db)
      try PlaceLabelOperations.assign(labelID: alternate.id, to: a.id, authorID: authorID, now: now, in: db)
      try PlaceLabelOperations.assign(labelID: target.id, to: a.id, replacingFacet: seeded.id,
        authorID: authorID, now: now, in: db)
      #expect(try PlaceLabelAssignment.where { $0.placeID.eq(a.id) }.fetchAll(db).map(\.labelID) == [target.id])
      #expect(throws: PlaceLabelError.sameLabel) { try PlaceLabelOperations.merge(target.id, into: target.id, now: now, in: db) }
      try PlaceLabelOperations.delete(label: collision.id, in: db)
      #expect(try PlaceLabelAssignment.where { $0.labelID.eq(collision.id) }.fetchAll(db).isEmpty)
      try PlaceLabelOperations.unassign(labelID: target.id, from: a.id, in: db)
      #expect(try PlaceLabelAssignment.where { $0.labelID.eq(target.id) && $0.placeID.eq(a.id) }.fetchOne(db) == nil)
      try PlaceLabelOperations.rename(target.id, to: "  Renamed  ", now: now, in: db)
      #expect(try PlaceLabel.find(target.id).fetchOne(db)?.name == "Renamed")
      #expect(throws: PlaceLabelError.emptyName) { try PlaceLabelOperations.rename(target.id, to: " !! ", now: now, in: db) }
      try PlaceLabelOperations.delete(label: loose.id, in: db)
    }
  }

  @Test func facetOperationsDeduplicateRefuseSeedAndLoosenLabels() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 100)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let neighborhood = PlaceFacet(id: PlaceFacet.seededID(householdID: household.id, seed: .neighborhood),
        householdID: household.id, name: PlaceFacetSeed.neighborhood.title, seedKey: .neighborhood,
        position: 0, createdAt: now, updatedAt: now)
      try PlaceFacet.insert { PlaceFacet.Draft(neighborhood) }.execute(db)
      try PlaceFacet.insert { PlaceFacet.Draft(PlaceFacet(id: UUID(), householdID: household.id, name: "Cuisine",
        position: 2, createdAt: now, updatedAt: now)) }.execute(db)
      let cuisine = try PlaceFacet.where { $0.householdID.eq(household.id) && $0.name.eq("Cuisine") }.fetchOne(db)!
      #expect(try PlaceLabelOperations.createFacet(name: " cuisine ", householdID: household.id, now: now, id: UUID(), in: db).id == cuisine.id)
      let loose = try PlaceLabelOperations.createLabel(name: "Sichuan", facetID: nil, householdID: household.id, now: now, id: { UUID() }, in: db)
      let attached = try PlaceLabelOperations.createLabel(name: "Sichuan", facetID: cuisine.id, householdID: household.id, now: now, id: { UUID() }, in: db)
      try PlaceLabelOperations.deleteFacet(cuisine.id, now: now, in: db)
      #expect(try PlaceFacet.find(cuisine.id).fetchOne(db) == nil)
      #expect(try PlaceLabel.find(attached.id).fetchOne(db) == nil)
      #expect(try PlaceLabel.find(loose.id).fetchOne(db) != nil)
      #expect(throws: PlaceLabelError.seededFacet) { try PlaceLabelOperations.deleteFacet(neighborhood.id, now: now, in: db) }
      let blank = try PlaceLabelOperations.createFacet(name: " New facet ", householdID: household.id, now: now, id: UUID(), in: db)
      #expect(blank.name == "New facet")
      #expect(throws: PlaceLabelError.emptyName) { try PlaceLabelOperations.createFacet(name: " !! ", householdID: household.id, now: now, id: UUID(), in: db) }
      #expect(throws: PlaceLabelError.nameTaken(neighborhood.id)) { try PlaceLabelOperations.renameFacet(blank.id, to: " Neighborhood ", now: now, in: db) }
      try PlaceLabelOperations.moveFacets(fromOffsets: IndexSet(integer: 1), toOffset: 0, householdID: household.id, now: now, in: db)
      let positions = try PlaceFacet.where { $0.householdID.eq(household.id) }.fetchAll(db).map(\.position)
      #expect(positions.sorted() == Array(0..<positions.count))
    }
  }

  @Test func convergenceCoalescesDuplicateFacetsLabelsAndAssignments() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 100)
    let place = MapPlace(id: UUID(), name: "Noodles", latitude: 40, longitude: -73)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let saved = try PlaceOperations.add(place, kind: .food, householdID: household.id, now: now, id: UUID(), in: db)
      let seededID = PlaceFacet.seededID(householdID: household.id, seed: .cuisine)
      let seeded = PlaceFacet(id: seededID, householdID: household.id, name: "Cuisine", seedKey: .cuisine, position: 0, createdAt: now, updatedAt: now)
      let seededDuplicate = PlaceFacet(id: UUID(), householdID: household.id, name: "Cuisine", seedKey: .cuisine, position: 1, createdAt: now, updatedAt: now)
      let customA = PlaceFacet(id: UUID(), householdID: household.id, name: "Style", position: 2, createdAt: now, updatedAt: now)
      let customB = PlaceFacet(id: UUID(), householdID: household.id, name: " style ", position: 3, createdAt: now, updatedAt: now)
      for facet in [seeded, seededDuplicate, customA, customB] { try PlaceFacet.insert { PlaceFacet.Draft(facet) }.execute(db) }
      let first = PlaceLabel(id: UUID(), householdID: household.id, facetID: seeded.id, name: "Curry", createdAt: now, updatedAt: now)
      let second = PlaceLabel(id: UUID(), householdID: household.id, facetID: seededDuplicate.id, name: "curry", createdAt: now.addingTimeInterval(1), updatedAt: now)
      let third = PlaceLabel(id: UUID(), householdID: household.id, facetID: customB.id, name: "Modern", createdAt: now, updatedAt: now)
      for label in [first, second, third] { try PlaceLabel.insert { PlaceLabel.Draft(label) }.execute(db) }
      try PlaceLabelAssignment.insert { PlaceLabelAssignment.Draft(PlaceLabelAssignment(id: PlaceLabelAssignment.id(placeID: saved.id, labelID: second.id), placeID: saved.id, labelID: second.id, authorID: nil, createdAt: now)) }.execute(db)
      let before = try PlaceVocabulary.read(householdID: household.id, in: db)
      #expect(before.survivorIDs[second.id] == first.id)
      #expect(before.facets.first(where: { $0.seedKey == .cuisine })?.labels.count == 1)
      try PlaceLabelOperations.converge(householdID: household.id, now: now.addingTimeInterval(5), in: db)
      #expect(try PlaceFacet.find(seededDuplicate.id).fetchOne(db) == nil)
      #expect(try PlaceFacet.where { $0.householdID.eq(household.id) }.fetchAll(db)
        .filter { $0.seedKey == nil && PlaceLabel.normalized($0.name) == "style" }.count == 1)
      #expect(try PlaceLabel.find(second.id).fetchOne(db) == nil)
      #expect(try PlaceLabel.find(first.id).fetchOne(db) != nil)
      #expect(try PlaceLabelAssignment.where { $0.labelID.eq(first.id) }.fetchAll(db).count == 1)
      let vocabulary = try PlaceVocabulary.read(householdID: household.id, in: db)
      #expect(vocabulary.facets.count == 2)
      #expect(vocabulary.facets.first(where: { $0.seedKey == .cuisine })?.labels.count == 1)
    }
  }

  @Test func privateHouseholdRepointMergesFacetsAndLabelsWhileIncomingShareCascadesLoser() async throws {
    let survivor = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 1))
    let loser = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 2))
    let now = Date(timeIntervalSince1970: 100)
    let place = MapPlace(id: UUID(), name: "Cafe", latitude: 40, longitude: -73)
    try await database.write { db in
      for household in [survivor, loser] { try Household.insert { Household.Draft(household) }.execute(db) }
      let saved = try PlaceOperations.add(place, kind: .food, householdID: loser.id, now: now, id: UUID(), in: db)
      for household in [survivor, loser] {
        for seed in PlaceFacetSeed.allCases {
          let facet = PlaceFacet(id: PlaceFacet.seededID(householdID: household.id, seed: seed), householdID: household.id,
            name: seed.title, seedKey: seed, position: seed == .neighborhood ? 0 : 1, createdAt: now, updatedAt: now)
          try PlaceFacet.insert { PlaceFacet.Draft(facet) }.execute(db)
          if seed == .cuisine {
            let label = PlaceLabel(id: UUID(), householdID: household.id, facetID: facet.id, name: "Sichuan", createdAt: now, updatedAt: now)
            try PlaceLabel.insert { PlaceLabel.Draft(label) }.execute(db)
            if household.id == loser.id {
              try PlaceLabelAssignment.insert { PlaceLabelAssignment.Draft(PlaceLabelAssignment(
                id: PlaceLabelAssignment.id(placeID: saved.id, labelID: label.id), placeID: saved.id,
                labelID: label.id, authorID: nil, createdAt: now)) }.execute(db)
            }
          }
        }
      }
      _ = try Household.ensureDefault(in: db, sharing: { _ in .private }, now: now)
      #expect(try PlaceFacet.where { $0.householdID.eq(survivor.id) }.fetchAll(db).count == 2)
      #expect(try PlaceLabel.where { $0.householdID.eq(survivor.id) }.fetchAll(db).count == 1)
      #expect(try PlaceLabelAssignment.fetchAll(db).count == 1)
      #expect(try Household.find(loser.id).fetchOne(db) == nil)
    }

    let sharedOwner = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 3))
    let sharedLoser = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 4))
    let sharedPlace = MapPlace(id: UUID(), name: "Shared cafe", latitude: 40, longitude: -73)
    try await database.write { db in
      for household in [sharedOwner, sharedLoser] { try Household.insert { Household.Draft(household) }.execute(db) }
      _ = try PlaceOperations.add(sharedPlace, kind: .food, householdID: sharedLoser.id, now: now, id: UUID(), in: db)
      let stranded = PlaceLabel(id: UUID(), householdID: sharedLoser.id, name: "Private", createdAt: now, updatedAt: now)
      try PlaceLabel.insert { PlaceLabel.Draft(stranded) }.execute(db)
      _ = try Household.ensureDefault(in: db, sharing: { $0.id == sharedOwner.id ? .sharedWithMe : .private }, now: now)
      #expect(try Household.find(sharedLoser.id).fetchOne(db) == nil)
      #expect(try PlaceLabel.find(stranded.id).fetchOne(db) == nil)
      #expect(try Place.where { $0.householdID.eq(sharedLoser.id) }.fetchAll(db).isEmpty)
      #expect(try PlaceFacet.where { $0.householdID.eq(sharedOwner.id) }.fetchAll(db).isEmpty)
    }
  }

  @Test func tiedPicturePositionsReadInCreationOrderAndTheNextWriteRenumbers() async throws {
    let household = Household(id: UUID())
    let place = MapPlace(id: UUID(), name: "Sample Bakery", latitude: 40.7, longitude: -73.9)
    let processed = ProcessedImage(display: Data([1, 2]), thumbnail: Data([3]), width: 1, height: 1)
    let later = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let earlier = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let saved = try PlaceOperations.add(place, kind: .food, householdID: household.id, in: db)
      let withoutPictures = try PlaceOperations.add(
        MapPlace(id: UUID(), name: "Pictureless Cafe", latitude: 40.71, longitude: -73.91),
        kind: .food, householdID: household.id, in: db
      )
      // Two devices each added a cover offline, so both rows synced in at position 0.
      for (id, seconds) in [(later, 20.0), (earlier, 10.0)] {
        let row = PlaceImage(id: id, placeID: saved.id, image: processed, sourceKind: .photos,
          position: 0, createdAt: Date(timeIntervalSince1970: seconds))
        try PlaceImage.insert { PlaceImage.Draft(row) }.execute(db)
      }
      #expect(try PlaceImageOperations.images(for: saved.id, in: db).map(\.id) == [earlier, later])
      let covers = PlaceImageCoverProjection.make(try PlaceImageCoverProjection.query.fetchAll(db))
      #expect(covers[saved.id]?.id == earlier)
      #expect(covers[withoutPictures.id] == nil)
      let third = try PlaceImageOperations.add(processed, to: saved.id, source: .photos,
        now: Date(timeIntervalSince1970: 30), id: UUID(), in: db)
      let images = try PlaceImageOperations.images(for: saved.id, in: db)
      #expect(images.map(\.id) == [earlier, later, third.id])
      #expect(images.map(\.position) == [0, 1, 2])
    }
  }

  @Test func foundWebsiteImagesWriteInOrderFillRoomAndSkipDuplicateURLs() async throws {
    let household = Household(id: UUID())
    let place = MapPlace(id: UUID(), name: "Found Cafe", latitude: 40.7, longitude: -73.9)
    let existing = ProcessedImage(display: Data([1]), thumbnail: Data([2]), width: 640, height: 480)
    let urls = (1...5).map { URL(string: "https://example.test/photo\($0).jpg")! }
    let found = urls.map { PlaceImageOperations.FoundImage(image: existing, sourceURL: $0) }

    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let saved = try PlaceOperations.add(place, kind: .food, householdID: household.id, in: db)
      let inserted = try PlaceImageOperations.addFoundIfNone(
        Array(found.prefix(3)), to: saved.id, source: .website, now: Date(timeIntervalSince1970: 1),
        makeID: { UUID() }, in: db
      )
      #expect(inserted.map(\.sourceURL) == urls.prefix(3).map(\.absoluteString))
      #expect(inserted.map(\.position) == [0, 1, 2])
      #expect(try PlaceImageOperations.addFoundIfNone(
        [found[3]], to: saved.id, source: .website, now: .now, makeID: { UUID() }, in: db
      ).isEmpty)

      let appended = try PlaceImageOperations.addFound(
        [found[0], found[3], found[4]], to: saved.id, source: .website,
        now: Date(timeIntervalSince1970: 2), makeID: { UUID() }, in: db
      )
      #expect(appended.map(\.sourceURL) == [urls[3].absoluteString])
      let images = try PlaceImageOperations.images(for: saved.id, in: db)
      #expect(images.map(\.sourceURL) == urls.prefix(4).map(\.absoluteString))
      #expect(images.map(\.position) == [0, 1, 2, 3])

      let emptyPlace = try PlaceOperations.add(
        MapPlace(id: UUID(), name: "No Picture Cafe", latitude: 40.71, longitude: -73.91),
        kind: .food, householdID: household.id, in: db
      )
      #expect(try PlaceImageOperations.addFoundIfNone(
        found, to: emptyPlace.id, source: .website, now: .now, makeID: { UUID() }, in: db
      ).count == PlaceImageOperations.limit)
      #expect(try PlaceImageOperations.addFoundIfNone(
        found, to: UUID(), source: .website, now: .now, makeID: { UUID() }, in: db
      ).isEmpty)
      #expect(throws: PlaceImageError.placeMissing) {
        try PlaceImageOperations.addFound(
          found, to: UUID(), source: .website, now: .now, makeID: { UUID() }, in: db
        )
      }
    }
  }

  @Test func migrationV20AddsNullableCrowdListColumns() async throws {
    try await database.read { db in
      let listColumns = Set(try db.columns(in: "placeLists").map(\.name))
      let shortName = try #require(try db.columns(in: "placeLists").first { $0.name == "shortName" })
      let icon = try #require(try db.columns(in: "placeLists").first { $0.name == "publisherIcon" })
      let rating = try #require(try db.columns(in: "placeListEntries").first { $0.name == "ratingAsListed" })
      let entryColumns = Set(try db.columns(in: "placeListEntries").map(\.name))
      let listIndexes = try db.indexes(on: "placeLists")
      let entryIndexes = try db.indexes(on: "placeListEntries")
      #expect(listColumns == [
        "id", "householdID", "title", "publisher", "pageURL", "importedAt", "createdAt", "updatedAt", "shortName", "coverage", "publisherIcon"
      ])
      #expect(entryColumns == [
        "id", "listID", "placeID", "rank", "nameAsListed", "detailsAsListed", "addressAsListed", "blurb",
        "firstSeenOn", "leftOn", "createdAt", "updatedAt", "ratingAsListed", "mentions", "pageURL"
      ])
      #expect(!icon.isNotNull)
      #expect(!shortName.isNotNull)
      #expect(!rating.isNotNull)
      #expect(listIndexes.contains { $0.name == "index_placeLists_on_householdID" && $0.columns == ["householdID"] })
      #expect(listIndexes.contains { $0.name == "index_placeLists_on_pageURL" && $0.columns == ["pageURL"] })
      #expect(entryIndexes.contains { $0.name == "index_placeListEntries_on_listID" && $0.columns == ["listID"] })
      #expect(entryIndexes.contains { $0.name == "index_placeListEntries_on_placeID" && $0.columns == ["placeID"] })
    }
  }

  @Test func shortNameDerivesAndRenameStoresOnlyCustomValues() async throws {
    #expect(PlaceListShortName.derived(title: "The 100 Best Restaurants", publisher: "The New York Times") == "NYT 100")
    #expect(PlaceListShortName.derived(title: "The 38 Essential Restaurants", publisher: "Eater") == "Eater 38")
    #expect(PlaceListShortName.derived(title: "Best Cafes", publisher: "The New Yorker") == "NY")
    #expect(PlaceListShortName.derived(title: "Long title with no publisher", publisher: nil) == "Long title with ")

    let household = Household(id: UUID())
    let list = PlaceList(id: UUID(), householdID: household.id, title: "The 100 Best Restaurants",
      publisher: "The New York Times", pageURL: "https://example.com", importedAt: .now, createdAt: .now, updatedAt: .now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceList.insert { PlaceList.Draft(list) }.execute(db)
      try PlaceListOperations.rename(list.id, title: list.title, publisher: list.publisher,
        shortName: "  Times 100  ", now: .now, in: db)
      #expect(try PlaceList.find(list.id).fetchOne(db)?.shortName == "Times 100")
      try PlaceListOperations.rename(list.id, title: list.title, publisher: list.publisher,
        shortName: "NYT 100", now: .now, in: db)
      #expect(try PlaceList.find(list.id).fetchOne(db)?.shortName == nil)
      try PlaceListOperations.rename(list.id, title: list.title, publisher: list.publisher,
        shortName: "   ", now: .now, in: db)
      #expect(try PlaceList.find(list.id).fetchOne(db)?.shortName == nil)
      // The field was filled with "NYT 100" and left alone while the publisher changed: still nil.
      try PlaceListOperations.rename(list.id, title: list.title, publisher: "Eater",
        shortName: "NYT 100", now: .now, in: db)
      #expect(try PlaceList.find(list.id).fetchOne(db)?.shortName == nil)
      try PlaceListOperations.rename(list.id, title: list.title, publisher: list.publisher,
        shortName: "Times 100", now: .now, in: db)
      _ = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Retitled",
        publisher: "Someone Else", pageURL: list.pageURL, entries: [], now: .now, ids: UUID.init, in: db)
      let reimported = try #require(try PlaceList.find(list.id).fetchOne(db))
      #expect(reimported.shortName == "Times 100")
      #expect(PlaceListShortName.value(for: reimported) == "Times 100")
    }
  }

  @Test func placeListImportReconcilesEntriesAndPlaceStanding() async throws {
    let household = Household(id: UUID())
    let mapPlace = MapPlace(id: UUID(), name: "Example Cafe", latitude: 40.7, longitude: -73.9,
      pointOfInterestCategory: MKPointOfInterestCategory.cafe.rawValue, address: "12 Main St", mapItemIdentifier: "map-example")
    let listID = UUID()
    let day1 = Date(timeIntervalSince1970: 1_796_000_000)
    let day2 = Date(timeIntervalSince1970: 1_796_086_400)
    let day3 = Date(timeIntervalSince1970: 1_796_172_800)
    let day4 = Date(timeIntervalSince1970: 1_796_259_200)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let first = try PlaceListOperations.importList(householdID: household.id, listID: listID,
        title: "Sample list", publisher: "Sample publisher", pageURL: "https://example.com/list/", entries: [
          PlaceListImportEntry(place: mapPlace, kind: .coffee, rank: 8, nameAsListed: "Example Cafe",
            ratingAsListed: "8.4", detailsAsListed: "Coffee · Brooklyn", addressAsListed: "12 Main St", blurb: String(repeating: "x", count: 150),
            imageURL: " https://images.example/cafe.jpg ", been: true)
        ], now: day1, ids: UUID.init, in: db)
      #expect(first.list.id == listID)
      #expect(first.addedCount == 1)
      #expect(first.updatedCount == 0)
      #expect(first.leftCount == 0)
      #expect(first.ratedCount == 1)
      #expect(first.photos == [PlaceListPhoto(placeID: try #require(try PlaceListEntry.fetchAll(db).first?.placeID),
        imageURL: "https://images.example/cafe.jpg")])
      let original = try PlaceListEntry.fetchAll(db).first!
      #expect(original.ratingAsListed == "8.4")
      let place = try Place.find(original.placeID).fetchOne(db)!
      #expect(place.kind == .coffee)
      #expect(place.standing == .tried(nil))

      let updated = try PlaceListOperations.importList(householdID: household.id, listID: UUID(),
        title: "Changed title", publisher: "Changed publisher", pageURL: "https://EXAMPLE.com/list?edition=2#top", entries: [
          PlaceListImportEntry(place: mapPlace, kind: .food, rank: 3, nameAsListed: "The Example Cafe",
            ratingAsListed: "7.2", detailsAsListed: "Updated details", blurb: String(repeating: "x", count: 900), been: false)
        ], now: day2, ids: UUID.init, in: db)
      #expect(updated.list.id == listID)
      #expect(updated.addedCount == 0)
      #expect(updated.updatedCount == 1)
      #expect(updated.leftCount == 0)
      #expect(updated.ratedCount == 1)
      #expect(updated.list.title == "Sample list")
      #expect(updated.photos.isEmpty)
      let revised = try PlaceListEntry.fetchAll(db).first!
      #expect(revised.id == original.id)
      #expect(revised.firstSeenOn == original.firstSeenOn)
      #expect(revised.rank == 3)
      #expect(revised.ratingAsListed == "7.2")
      #expect(revised.detailsAsListed == "Updated details")
      #expect(revised.blurb == String(repeating: "x", count: 900))
      #expect(revised.leftOn == nil)
      #expect(try Place.where { $0.householdID.eq(household.id) }.fetchAll(db).count == 1)
      #expect(try Place.find(place.id).fetchOne(db)?.standing == .tried(nil))

      _ = try PlaceListOperations.importList(householdID: household.id, listID: UUID(),
        title: "Ignored", publisher: nil, pageURL: "https://example.com/list", entries: [
          PlaceListImportEntry(place: mapPlace, kind: .food, rank: 3, nameAsListed: "The Example Cafe",
            detailsAsListed: "Updated details", been: false)
        ], now: day3, ids: UUID.init, in: db)
      #expect(try PlaceListEntry.find(original.id).fetchOne(db)?.ratingAsListed == "7.2")

      _ = try PlaceListOperations.importList(householdID: household.id, listID: UUID(),
        title: "Ignored", publisher: nil, pageURL: "https://example.com/list", entries: [], now: day4,
        ids: UUID.init, in: db)
      #expect(try PlaceListEntry.find(original.id).fetchOne(db)?.leftOn != nil)
      #expect(try Place.find(place.id).fetchOne(db) != nil)
      #expect(PlaceListEntry.id(listID: listID, placeID: place.id) == original.id)
      try PlaceListOperations.delete(listID, in: db)
      #expect(try PlaceListEntry.fetchAll(db).isEmpty)
      #expect(try Place.find(place.id).fetchOne(db) != nil)
      try PlaceOperations.deletePlace(place.id, in: db)
      #expect(try Place.find(place.id).fetchOne(db) == nil)
    }
  }

  @Test func crowdListRestagingKeepsFloorsDetailsAndEntriesAndPromotesCoverage() async throws {
    let household = Household(id: UUID())
    let listID = UUID()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let firstMapPlace = MapPlace(id: UUID(), name: "Invented Dumpling Room", latitude: 40.7, longitude: -73.9,
      mapItemIdentifier: "invented-dumplings")
    let secondMapPlace = MapPlace(id: UUID(), name: "Invented Noodle Room", latitude: 40.71, longitude: -73.91,
      mapItemIdentifier: "invented-noodles")
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let favorite = PlaceLabel(id: UUID(), householdID: household.id, name: "Favorite", createdAt: now, updatedAt: now)
      try PlaceLabel.insert { PlaceLabel.Draft(favorite) }.execute(db)
      _ = try PlaceListOperations.importList(householdID: household.id, listID: listID, title: "Invented Thread",
        publisher: "r/InventedFood", pageURL: "https://reddit.com/r/InventedFood/comments/abc/thread", entries: [
          PlaceListImportEntry(place: firstMapPlace, kind: .food, rank: nil, nameAsListed: firstMapPlace.name,
            detailsAsListed: "Invented dumplings 6+", blurb: "Invented quote", been: true, mentions: 6),
          PlaceListImportEntry(place: secondMapPlace, kind: .food, rank: nil, nameAsListed: secondMapPlace.name, mentions: 2),
        ], labeling: PlaceListLabeling(addNeighborhoods: false, labelIDs: [favorite.id]), kind: .crowd(.partial),
        now: now, ids: UUID.init, in: db)
      let firstEntry = try #require(try PlaceListEntry.fetchAll(db).first { $0.nameAsListed == firstMapPlace.name })
      let firstPlaceID = firstEntry.placeID
      let assignmentID = PlaceLabelAssignment.id(placeID: firstPlaceID, labelID: favorite.id)
      _ = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Ignored",
        publisher: "r/InventedFood", pageURL: "https://www.reddit.com/r/inventedfood/comments/abc/other-slug", entries: [
          PlaceListImportEntry(place: firstMapPlace, savedPlaceID: firstPlaceID, kind: .food, rank: nil,
            nameAsListed: firstMapPlace.name, detailsAsListed: "New dumplings 8×", blurb: "New quote", been: false, mentions: 8),
        ], kind: .crowd(.whole), now: now.addingTimeInterval(10), ids: UUID.init, in: db)
      let list = try #require(try PlaceList.find(listID).fetchOne(db))
      let first = try #require(try PlaceListEntry.where { $0.placeID.eq(firstPlaceID) }.fetchOne(db))
      let second = try #require(try PlaceListEntry.fetchAll(db).first { $0.nameAsListed == secondMapPlace.name })
      #expect(list.coverage == .whole)
      #expect(first.mentions == 8)
      #expect(first.blurb == "New quote")
      #expect(first.detailsAsListed == "New dumplings 8×")
      #expect(try Place.find(firstPlaceID).fetchOne(db)?.standing == .tried(nil))
      #expect(try PlaceLabelAssignment.find(assignmentID).fetchOne(db) != nil)
      #expect(try Place.where { $0.householdID.eq(household.id) }.fetchAll(db).count == 2)
      #expect(second.leftOn == nil)
      #expect(try PlaceList.fetchAll(db).map(\.id) == [listID])
      #expect(try PlaceListEntry.fetchAll(db).allSatisfy { $0.leftOn == nil })

      _ = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Ignored",
        publisher: "r/InventedFood", pageURL: "https://old.reddit.com/r/INVENTEDFOOD/comments/ABC/slug?utm=x", entries: [
          PlaceListImportEntry(place: firstMapPlace, savedPlaceID: firstPlaceID, kind: .food, rank: nil,
            nameAsListed: firstMapPlace.name, mentions: 5),
        ], kind: .crowd(.partial), now: now.addingTimeInterval(20), ids: UUID.init, in: db)
      #expect(try PlaceListEntry.where { $0.placeID.eq(firstPlaceID) }.fetchOne(db)?.mentions == 8)
      #expect(try PlaceList.find(listID).fetchOne(db)?.coverage == .whole)
    }
  }

  @Test func placeListImportReusesMapPlacesPreservesStandingAndUsesNewYorkDays() async throws {
    let household = Household(id: UUID())
    let dayNearMidnightUTC = ISO8601DateFormatter().date(from: "2026-12-01T02:00:00Z")!
    let notForUs = Place(id: UUID(), householdID: household.id, name: "Saved Bar", latitude: 40.71, longitude: -73.95,
      mapItemIdentifier: "saved-bar", standing: .notForUs)
    let tried = Place(id: UUID(), householdID: household.id, name: "Tried Cafe", latitude: 40.72, longitude: -73.96,
      mapItemIdentifier: "tried-cafe", standing: .tried(.wouldReturn))
    let newPlace = MapPlace(id: UUID(), name: "New Cafe", latitude: 40.73, longitude: -73.97,
      mapItemIdentifier: "new-cafe")
    let listID = UUID()
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      for place in [notForUs, tried] { try Place.insert { Place.Draft(place) }.execute(db) }
      let entries = [
        PlaceListImportEntry(place: MapPlace(id: UUID(), name: "Saved Bar", latitude: 40.71, longitude: -73.95,
          mapItemIdentifier: "saved-bar"), kind: .food, rank: 1, nameAsListed: "Saved Bar", been: true),
        PlaceListImportEntry(place: MapPlace(id: UUID(), name: "Tried Cafe", latitude: 40.72, longitude: -73.96,
          mapItemIdentifier: "tried-cafe"), kind: .coffee, rank: 2, nameAsListed: "Tried Cafe", been: true),
        PlaceListImportEntry(place: newPlace, kind: .coffee, rank: 3, nameAsListed: "New Cafe")
      ]
      _ = try PlaceListOperations.importList(householdID: household.id, listID: listID, title: "Saved",
        publisher: nil, pageURL: "https://example.com/saved", entries: entries, now: dayNearMidnightUTC,
        ids: UUID.init, in: db)
      let savedRows = try PlaceListEntry.where { $0.listID.eq(listID) }.fetchAll(db)
      #expect(savedRows.count == 3)
      #expect(Set(savedRows.map(\.placeID)).count == 3)
      #expect(try Place.where { $0.householdID.eq(household.id) }.fetchAll(db).count == 3)
      #expect(try Place.find(notForUs.id).fetchOne(db)?.standing == .notForUs)
      #expect(try Place.find(tried.id).fetchOne(db)?.standing == .tried(.wouldReturn))
      let newSavedPlaceID = savedRows.first { $0.nameAsListed == "New Cafe" }!.placeID
      #expect(try Place.find(newSavedPlaceID).fetchOne(db)?.standing == .toTry(.someday))
      let newEntry = savedRows.first { $0.nameAsListed == "New Cafe" }!
      #expect(newEntry.firstSeenOn == StayRules.normalized(dayNearMidnightUTC, calendar: Calendar(identifier: .gregorian)))

      _ = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Saved",
        publisher: nil, pageURL: "https://example.com/saved", entries: [], now: dayNearMidnightUTC.addingTimeInterval(86_400),
        ids: UUID.init, in: db)
      #expect(try PlaceListEntry.find(newEntry.id).fetchOne(db)?.leftOn != nil)
      _ = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Saved",
        publisher: nil, pageURL: "https://example.com/saved", entries: [entries[2]],
        now: dayNearMidnightUTC.addingTimeInterval(172_800), ids: UUID.init, in: db)
      #expect(try PlaceListEntry.find(newEntry.id).fetchOne(db)?.leftOn == nil)
      #expect(try PlaceListEntry.find(newEntry.id).fetchOne(db)?.firstSeenOn == newEntry.firstSeenOn)

      try PlaceOperations.deletePlace(notForUs.id, in: db)
      #expect(try PlaceList.find(listID).fetchOne(db) != nil)
      #expect(try PlaceListEntry.where { $0.listID.eq(listID) }.fetchAll(db).allSatisfy { $0.placeID != notForUs.id })
    }
  }

  @Test func listImportReturnsOnlyOnePhotoForEachPlaceNewToTheList() async throws {
    let household = Household(id: UUID())
    let returning = MapPlace(id: UUID(), name: "Returning Cafe", latitude: 40.7, longitude: -73.9,
      mapItemIdentifier: "returning-cafe")
    let added = MapPlace(id: UUID(), name: "New Cafe", latitude: 40.71, longitude: -73.91,
      mapItemIdentifier: "new-cafe")
    let listID = UUID()
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let first = try PlaceListOperations.importList(householdID: household.id, listID: listID,
        title: "Sample", publisher: nil, pageURL: "https://example.com/list", entries: [
          PlaceListImportEntry(place: returning, kind: .coffee, rank: 1, nameAsListed: returning.name,
            imageURL: "https://images.example/returning.jpg")
        ], now: .now, ids: UUID.init, in: db)
      #expect(first.photos.count == 1)

      let known = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Ignored",
        publisher: nil, pageURL: "https://example.com/list", entries: [
          PlaceListImportEntry(place: returning, kind: .coffee, rank: 1, nameAsListed: returning.name,
            imageURL: "https://images.example/known-new-url.jpg")
        ], now: .now, ids: UUID.init, in: db)
      #expect(known.photos.isEmpty)

      _ = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Ignored",
        publisher: nil, pageURL: "https://example.com/list", entries: [], now: .now, ids: UUID.init, in: db)
      let returningAndDuplicateNew = try PlaceListOperations.importList(householdID: household.id, listID: UUID(),
        title: "Ignored", publisher: nil, pageURL: "https://example.com/list", entries: [
          PlaceListImportEntry(place: returning, kind: .coffee, rank: 1, nameAsListed: returning.name,
            imageURL: "https://images.example/returning-again.jpg"),
          PlaceListImportEntry(place: added, kind: .coffee, rank: 2, nameAsListed: "New Cafe",
            imageURL: "https://images.example/new-first.jpg"),
          PlaceListImportEntry(place: added, kind: .coffee, rank: 3, nameAsListed: "The New Cafe",
            imageURL: "https://images.example/new-duplicate.jpg")
        ], now: .now, ids: UUID.init, in: db)
      #expect(returningAndDuplicateNew.photos.count == 1)
      #expect(returningAndDuplicateNew.photos.first?.imageURL == "https://images.example/new-first.jpg")
      #expect(try PlaceListEntry.where { $0.listID.eq(listID) }.fetchAll(db).filter { $0.leftOn == nil }.count == 2)
    }
  }

  @Test func listImportAppliesNeighborhoodsOnlyToNewEntriesInTheSameTransaction() async throws {
    let household = Household(id: UUID()), now = Date(timeIntervalSince1970: 1_800_000_000)
    let facet = PlaceFacet(id: UUID(), householdID: household.id, name: "Neighborhood", seedKey: .neighborhood,
      position: 0, createdAt: now, updatedAt: now)
    let greenpoint = PlaceLabel(id: UUID(), householdID: household.id, facetID: facet.id,
      name: "Greenpoint", createdAt: now, updatedAt: now)
    let williamsburg = PlaceLabel(id: UUID(), householdID: household.id, facetID: facet.id,
      name: "Williamsburg", createdAt: now, updatedAt: now)
    let savedWithoutLabel = Place(id: UUID(), householdID: household.id, name: "Saved unlabeled", latitude: 40.72, longitude: -73.9)
    let savedWithLabel = Place(id: UUID(), householdID: household.id, name: "Saved labeled", latitude: 40.73, longitude: -73.9)
    let untouchedExisting = Place(id: UUID(), householdID: household.id, name: "Known entry", latitude: 40.74, longitude: -73.9)
    let newMapPlace = MapPlace(id: UUID(), name: "New cafe", latitude: 40.71, longitude: -73.9,
      mapItemIdentifier: "new-cafe")
    let offMapPlace = MapPlace(id: UUID(), name: "No labels cafe", latitude: 40.75, longitude: -73.9,
      mapItemIdentifier: "no-labels-cafe")
    let newlyAddedUpdatePlace = MapPlace(id: UUID(), name: "New update cafe", latitude: 40.76, longitude: -73.9,
      mapItemIdentifier: "new-update-cafe")
    let existingAssignment = PlaceLabelAssignment(id: PlaceLabelAssignment.id(placeID: savedWithLabel.id, labelID: williamsburg.id),
      placeID: savedWithLabel.id, labelID: williamsburg.id, createdAt: now)
    let lookup: @Sendable (Double, Double) -> String? = { _, _ in "Greenpoint" }

    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceFacet.insert { PlaceFacet.Draft(facet) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(greenpoint); PlaceLabel.Draft(williamsburg) }.execute(db)
      try Place.insert { Place.Draft(savedWithoutLabel); Place.Draft(savedWithLabel); Place.Draft(untouchedExisting) }.execute(db)
      try PlaceLabelAssignment.insert { PlaceLabelAssignment.Draft(existingAssignment) }.execute(db)

      let importEntries = [
        PlaceListImportEntry(place: newMapPlace, kind: .food, rank: 1, nameAsListed: newMapPlace.name),
        PlaceListImportEntry(place: MapPlace(id: savedWithoutLabel.id, name: savedWithoutLabel.name,
          latitude: savedWithoutLabel.latitude, longitude: savedWithoutLabel.longitude), savedPlaceID: savedWithoutLabel.id,
          kind: .food, rank: 2, nameAsListed: savedWithoutLabel.name),
        PlaceListImportEntry(place: MapPlace(id: savedWithLabel.id, name: savedWithLabel.name,
          latitude: savedWithLabel.latitude, longitude: savedWithLabel.longitude), savedPlaceID: savedWithLabel.id,
          kind: .food, rank: 3, nameAsListed: savedWithLabel.name)
      ]
      let imported = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "New list",
        publisher: nil, pageURL: "https://example.com/new", entries: importEntries,
        labeling: PlaceListLabeling(), neighborhoodName: lookup, now: now, ids: UUID.init, in: db)
      let importedEntries = try PlaceListEntry.where { $0.listID.eq(imported.list.id) }.fetchAll(db)
      let importAssignments = try PlaceLabelAssignment.fetchAll(db)
      #expect(importedEntries.count == 3)
      #expect(importAssignments.contains { $0.placeID == importedEntries.first { $0.nameAsListed == "New cafe" }!.placeID && $0.labelID == greenpoint.id })
      #expect(importAssignments.contains { $0.placeID == savedWithoutLabel.id && $0.labelID == greenpoint.id })
      #expect(importAssignments.contains { $0.placeID == savedWithLabel.id && $0.labelID == williamsburg.id })
      #expect(importAssignments.filter { $0.placeID == savedWithLabel.id }.count == 1)

      let noLabelResult = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "No labels",
        publisher: nil, pageURL: "https://example.com/no-labels",
        entries: [PlaceListImportEntry(place: offMapPlace, kind: .food, rank: 1, nameAsListed: offMapPlace.name)],
        labeling: PlaceListLabeling(addNeighborhoods: false), neighborhoodName: lookup, now: now, ids: UUID.init, in: db)
      let offMapID = try #require(try PlaceListEntry.where { $0.listID.eq(noLabelResult.list.id) }.fetchAll(db).first?.placeID)
      #expect(!(try PlaceLabelAssignment.fetchAll(db)).contains { $0.placeID == offMapID })

      let updateListID = UUID()
      let knownEntry = PlaceListImportEntry(place: MapPlace(id: untouchedExisting.id, name: untouchedExisting.name,
        latitude: untouchedExisting.latitude, longitude: untouchedExisting.longitude), savedPlaceID: untouchedExisting.id,
        kind: .food, rank: 1, nameAsListed: untouchedExisting.name)
      _ = try PlaceListOperations.importList(householdID: household.id, listID: updateListID, title: "Update",
        publisher: nil, pageURL: "https://example.com/update", entries: [knownEntry],
        labeling: PlaceListLabeling(addNeighborhoods: false), now: now, ids: UUID.init, in: db)
      let updated = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Ignored",
        publisher: nil, pageURL: "https://example.com/update", entries: [knownEntry,
          PlaceListImportEntry(place: newlyAddedUpdatePlace, kind: .food, rank: 2, nameAsListed: newlyAddedUpdatePlace.name)],
        labeling: PlaceListLabeling(), neighborhoodName: lookup, now: now.addingTimeInterval(1), ids: UUID.init, in: db)
      let updateEntries = try PlaceListEntry.where { $0.listID.eq(updated.list.id) }.fetchAll(db)
      let updateAssignments = try PlaceLabelAssignment.fetchAll(db)
      #expect(updateEntries.count == 2)
      #expect(!updateAssignments.contains { $0.placeID == untouchedExisting.id })
      let newUpdateID = try #require(updateEntries.first { $0.nameAsListed == newlyAddedUpdatePlace.name }?.placeID)
      #expect(updateAssignments.contains { $0.placeID == newUpdateID && $0.labelID == greenpoint.id })
    }
  }

  @Test func importUpdatesOldestDuplicateCanonicalPageIdentity() async throws {
    let household = Household(id: UUID())
    let older = PlaceList(id: UUID(), householdID: household.id, title: "Older", pageURL: "https://example.com/list",
      importedAt: .distantPast, createdAt: Date(timeIntervalSince1970: 1), updatedAt: .distantPast)
    let newer = PlaceList(id: UUID(), householdID: household.id, title: "Newer", pageURL: "https://example.com/list/",
      importedAt: .distantPast, createdAt: Date(timeIntervalSince1970: 2), updatedAt: .distantPast)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      for list in [newer, older] { try PlaceList.insert { PlaceList.Draft(list) }.execute(db) }
      let updated = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "New title",
        publisher: nil, pageURL: "https://EXAMPLE.com/list?edition=3", entries: [], now: .now, ids: UUID.init, in: db)
      #expect(updated.list.id == older.id)
      #expect(updated.list.title == "Older")
      try PlaceListOperations.rename(older.id, title: "Renamed", publisher: "Publisher", now: .now, in: db)
      #expect(try PlaceList.find(older.id).fetchOne(db)?.publisher == "Publisher")
      try PlaceListOperations.delete(older.id, in: db)
      #expect(try PlaceList.find(newer.id).fetchOne(db) == nil)
    }
  }

  @Test func householdConvergenceMovesPrivateListsAndCascadesSharedLoserLists() async throws {
    let privateRoot = Household(id: UUID(), createdAt: .distantPast)
    let privateHousehold = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 1))
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let privatePlace = MapPlace(id: UUID(), name: "Private place", latitude: 40.7, longitude: -73.9,
      mapItemIdentifier: "private-place")
    try await database.write { db in
      for household in [privateRoot, privateHousehold] {
        try Household.insert { Household.Draft(household) }.execute(db)
      }
      let privateList = try PlaceListOperations.importList(householdID: privateHousehold.id, listID: UUID(),
        title: "Private", publisher: nil, pageURL: "https://example.com/private", entries: [
          PlaceListImportEntry(place: privatePlace, kind: .food, rank: 1, nameAsListed: privatePlace.name)
        ], now: now, ids: UUID.init, in: db)
      let privateEntry = try PlaceListEntry.where { $0.listID.eq(privateList.list.id) }.fetchOne(db)!
      let privateSurvivor = try Household.ensureDefault(in: db) { _ in .private }
      #expect(privateSurvivor.id == privateRoot.id)
      #expect(try PlaceList.find(privateList.list.id).fetchOne(db)?.householdID == privateRoot.id)
      #expect(try PlaceListEntry.find(privateEntry.id).fetchOne(db) != nil)

      let sharedRoot = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 2))
      let sharedLoser = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 3))
      let sharedPlace = MapPlace(id: UUID(), name: "Shared place", latitude: 40.8, longitude: -73.8,
        mapItemIdentifier: "shared-place")
      for household in [sharedRoot, sharedLoser] {
        try Household.insert { Household.Draft(household) }.execute(db)
      }
      let sharedList = try PlaceListOperations.importList(householdID: sharedLoser.id, listID: UUID(),
        title: "Shared", publisher: nil, pageURL: "https://example.com/shared", entries: [
          PlaceListImportEntry(place: sharedPlace, kind: .food, rank: 1, nameAsListed: sharedPlace.name)
        ], now: now, ids: UUID.init, in: db)
      let sharedEntry = try PlaceListEntry.where { $0.listID.eq(sharedList.list.id) }.fetchOne(db)!
      let sharedSurvivor = try Household.ensureDefault(in: db) { household in
        if household.id == sharedRoot.id { .sharedWithMe }
        else if household.id == sharedLoser.id { .sharedByMe }
        else { .private }
      }
      #expect(sharedSurvivor.id == sharedRoot.id)
      #expect(try PlaceList.find(sharedList.list.id).fetchOne(db) == nil)
      #expect(try PlaceListEntry.find(sharedEntry.id).fetchOne(db) == nil)
    }
  }

  @Test func migrationV7CreatesTasteNotesWithItsHouseholdIndex() async throws {
    try await database.read { db in
      let columns = Set(try db.columns(in: "tasteNotes").map(\.name))
      #expect(columns == ["id", "householdID", "authorID", "subject", "body", "createdAt", "updatedAt"])
      let index = try db.indexes(on: "tasteNotes").first { $0.name == "index_tasteNotes_on_householdID" }
      #expect(index?.columns == ["householdID"])
      #expect(index?.isUnique == false)
    }
  }

  @Test func migrationV25PreservesExistingReactions() async throws {
    let legacy = try SQLiteData.defaultDatabase(configuration: Configuration())
    let migrator = BrightLightsDatabaseMigrations.makeMigrator()
    try migrator.migrate(legacy, upTo: "Add try for a table v24")
    try await legacy.write { db in
      try db.execute(sql: """
        INSERT INTO households (id, name, createdAt) VALUES ('h', 'Household', '2001-01-01T00:00:00.000Z');
        INSERT INTO sources (id, householdID, registryID, name, type, priority, area, mode, method, listingURL,
          registeredHosts, excludedHosts, cadence, lastCheckOutcome, consecutiveFailures, createdAt)
        VALUES ('s', 'h', 'source', 'Source', 'venue', 'core', 'NYC', 'manual', 'manual', 'https://example.test',
          '[]', '[]', 'weekly', 'never', 0, '2001-01-01T00:00:00.000Z');
        INSERT INTO listings (id, sourceID, stableKey, title, performers, startsAt, status, rung, capturedBy, firstSeenAt, updatedAt)
        VALUES ('l', 's', 'run', 'Run', '[]', '2001-01-01T00:00:00.000Z', 'listed', 'model', 'mac',
          '2001-01-01T00:00:00.000Z', '2001-01-01T00:00:00.000Z');
        INSERT INTO reactions (id, listingID, kind, updatedAt) VALUES ('r', 'l', 'booked', '2001-01-01T00:00:00.000Z');
        """)
    }
    try migrator.migrate(legacy)
    try await legacy.read { db in
      let count = try Int.fetchOne(db, sql: "SELECT count(*) FROM reactions WHERE id = 'r' AND kind = 'booked' AND attendsAt IS NULL")
      #expect(count == 1)
    }
  }

  @Test func migrationV8AddsNullableTasteSuggestion() async throws {
    try await database.read { db in
      let columns = try db.columns(in: "tasteRecords")
      let suggestion = try #require(columns.first { $0.name == "suggestion" })
      #expect(suggestion.isNotNull == false)
    }
  }

  @Test func placesMigrationCreatesBothTablesAndIndexes() async throws {
    try await database.read { db in
      let placeColumns = Set(try db.columns(in: "places").map(\.name))
      let visitColumns = Set(try db.columns(in: "placeVisits").map(\.name))
      let placeIndexes = try db.indexes(on: "places")
      let visitIndexes = try db.indexes(on: "placeVisits")
      #expect(placeColumns == [
        "id", "householdID", "name", "latitude", "longitude", "address", "mapItemIdentifier", "websiteURL",
        "kind", "meals", "standing", "authorID", "note", "whenKind", "seasonStart", "seasonEnd",
        "onceStart", "onceEnd", "createdAt", "updatedAt", "businessStatus", "priceLevel", "bookingWindow",
        "bookingURL", "dossier", "refreshedAt", "hours", "hoursSource", "hoursSourceURL", "hoursAsPrinted",
        "hoursReadAt", "hoursCheckedAt", "triesForTableSince"
      ])
      #expect(visitColumns == [
        "id", "placeID", "day", "meal", "note", "authorID", "createdAt"
      ])
      #expect(placeIndexes.contains { $0.name == "index_places_on_householdID" && $0.columns == ["householdID"] })
      #expect(placeIndexes.contains { $0.name == "index_places_on_mapItemIdentifier" && $0.columns == ["mapItemIdentifier"] })
      #expect(visitIndexes.contains { $0.name == "index_placeVisits_on_placeID" && $0.columns == ["placeID"] })
    }
  }

  @Test func stayPlanMigrationAndOperationsPreserveOnePinPerPlaceAndStay() async throws {
    let household = Household(id: UUID())
    let stay = Stay(id: UUID(), householdID: household.id, arrivesOn: Date(timeIntervalSince1970: 1_800_000_000), departure: .open)
    let place = Place(id: UUID(), householdID: household.id, name: "Fixture", latitude: 1, longitude: 2)
    try await database.read { db in
      #expect(Set(try db.columns(in: "stayPlanItems").map(\.name)) == [
        "id", "stayID", "placeID", "day", "meal", "authorID", "createdAt", "updatedAt"
      ])
      let index = try db.indexes(on: "stayPlanItems").first { $0.name == "index_stayPlanItems_on_stayID" }
      #expect(index?.columns == ["stayID"])
      #expect(index?.isUnique == false)
    }
    let day = Date(timeIntervalSince1970: 1_800_086_400)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Stay.insert { Stay.Draft(stay) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      let firstOptional = try StayPlanOperations.pin(placeID: place.id, to: stay.id, day: day, meal: .dinner, in: db)
      let first = try #require(firstOptional)
      let secondOptional = try StayPlanOperations.pin(placeID: place.id, to: stay.id, meal: .lunch, in: db)
      let second = try #require(secondOptional)
      #expect(first.id == second.id)
      #expect(try StayPlanItem.fetchCount(db) == 1)
      #expect(try StayPlanItem.find(first.id).fetchOne(db)?.meal == .lunch)
      try PlaceOperations.deletePlace(place.id, in: db)
      #expect(try StayPlanItem.fetchCount(db) == 0)
    }
  }

  @Test func movingNotGotToCopiesUnvisitedPlacesToTheNextStayAndKeepsHistory() async throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let march1 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 1))!
    let march3 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 3))!
    let march10 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 10))!
    let march12 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 12))!
    let march14 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 14))!
    let household = Household(id: UUID())
    let old = Stay(id: UUID(), householdID: household.id, arrivesOn: march1, departure: .booked(march3))
    let next = Stay(id: UUID(), householdID: household.id, arrivesOn: march12, departure: .booked(march14))
    let unvisited = Place(id: UUID(), householdID: household.id, name: "Unvisited", latitude: 1, longitude: 2)
    let visited = Place(id: UUID(), householdID: household.id, name: "Visited", latitude: 1, longitude: 2)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Stay.insert { Stay.Draft(old) }.execute(db)
      try Stay.insert { Stay.Draft(next) }.execute(db)
      try Place.insert { Place.Draft(unvisited) }.execute(db)
      try Place.insert { Place.Draft(visited) }.execute(db)
      let unvisitedItem = StayPlanItem(id: StayPlanItem.id(stayID: old.id, placeID: unvisited.id), stayID: old.id, placeID: unvisited.id, meal: .dinner)
      let visitedItem = StayPlanItem(id: StayPlanItem.id(stayID: old.id, placeID: visited.id), stayID: old.id, placeID: visited.id)
      try StayPlanItem.insert { StayPlanItem.Draft(unvisitedItem) }.execute(db)
      try StayPlanItem.insert { StayPlanItem.Draft(visitedItem) }.execute(db)
      let visits = [PlaceVisit(id: UUID(), placeID: visited.id, day: march3)]
      let moved = try StayPlanOperations.moveNotGotToNextStay(
        from: old.id, visits: visits, authorID: nil, now: march10, in: db
      )
      #expect(moved == 1)
      #expect(try StayPlanItem.find(unvisitedItem.id).fetchOne(db) != nil)
      #expect(try StayPlanItem.find(visitedItem.id).fetchOne(db) != nil)
      let newItemOptional = try StayPlanItem.find(StayPlanItem.id(stayID: next.id, placeID: unvisited.id)).fetchOne(db)
      let newItem = try #require(newItemOptional)
      #expect(newItem.day == nil)
      #expect(newItem.meal == .dinner)
    }
  }

  @Test func movingNotGotToKeepsPinsAlreadyInTheNextStay() async throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let march1 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 1))!
    let march3 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 3))!
    let march10 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 10))!
    let march12 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 12))!
    let march13 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 13))!
    let march14 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 14))!
    let household = Household(id: UUID())
    let old = Stay(id: UUID(), householdID: household.id, arrivesOn: march1, departure: .booked(march3))
    let next = Stay(id: UUID(), householdID: household.id, arrivesOn: march12, departure: .booked(march14))
    let place = Place(id: UUID(), householdID: household.id, name: "Already planned", latitude: 1, longitude: 2)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Stay.insert { Stay.Draft(old) }.execute(db)
      try Stay.insert { Stay.Draft(next) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      try StayPlanOperations.pin(placeID: place.id, to: old.id, meal: .lunch, in: db)
      try StayPlanOperations.pin(placeID: place.id, to: next.id, day: march13, meal: .dinner, in: db)
      for _ in 0..<2 {
        let moved = try StayPlanOperations.moveNotGotToNextStay(
          from: old.id, visits: [], authorID: nil, now: march10, in: db
        )
        #expect(moved == 0)
      }
      let kept = try #require(try StayPlanItem.find(StayPlanItem.id(stayID: next.id, placeID: place.id)).fetchOne(db))
      #expect(kept.day == march13)
      #expect(kept.meal == .dinner)
    }
  }

  @Test func repinningToAnotherStayMovesThePin() async throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let march1 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 1))!
    let march3 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 3))!
    let march12 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 12))!
    let march14 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 14))!
    let household = Household(id: UUID())
    let first = Stay(id: UUID(), householdID: household.id, arrivesOn: march1, departure: .booked(march3))
    let second = Stay(id: UUID(), householdID: household.id, arrivesOn: march12, departure: .booked(march14))
    let place = Place(id: UUID(), householdID: household.id, name: "Moving", latitude: 1, longitude: 2)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Stay.insert { Stay.Draft(first) }.execute(db)
      try Stay.insert { Stay.Draft(second) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      try StayPlanOperations.pin(placeID: place.id, to: first.id, meal: .lunch, in: db)
      try StayPlanOperations.repin(placeID: place.id, from: first.id, to: first.id, meal: .dinner, in: db)
      #expect(try StayPlanItem.find(StayPlanItem.id(stayID: first.id, placeID: place.id)).fetchOne(db)?.meal == .dinner)
      try StayPlanOperations.repin(placeID: place.id, from: first.id, to: second.id, meal: .dinner, in: db)
      #expect(try StayPlanItem.find(StayPlanItem.id(stayID: first.id, placeID: place.id)).fetchOne(db) == nil)
      #expect(try StayPlanItem.find(StayPlanItem.id(stayID: second.id, placeID: place.id)).fetchOne(db)?.meal == .dinner)
      #expect(try StayPlanItem.fetchCount(db) == 1)
    }
  }

  @Test func clampedDayKeepsADayInsideTheStay() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let march1 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 1))!
    let march12 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 12))!
    let march13Evening = calendar.date(from: DateComponents(year: 2027, month: 3, day: 13, hour: 20))!
    let march13 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 13))!
    let march14 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 14))!
    let march20 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 20))!
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: march12, departure: .booked(march14))
    #expect(stay.dayRange(calendar: calendar) == march12...march14)
    #expect(stay.clampedDay(march1, calendar: calendar) == march12)
    #expect(stay.clampedDay(march13Evening, calendar: calendar) == march13)
    #expect(stay.clampedDay(march20, calendar: calendar) == march14)
  }

  @Test func placeStandingAndMealsRoundTrip() {
    let standings = [
      "toTry.high", "toTry.normal", "toTry.someday", "tried", "tried.ourPlace", "tried.wouldReturn",
      "tried.onceWasEnough", "notForUs"
    ]
    for rawValue in standings { #expect(PlaceStanding(rawValue: rawValue)?.rawValue == rawValue) }
    withKnownIssue("unknown standing falls back to normal and reports an issue", isIntermittent: false) {
      #expect(PlaceStanding(rawValue: "future.value") == .toTry(.normal))
    }
    #expect(Meals(rawValue: "dinner,breakfast,lunch").rawValue == "breakfast,lunch,dinner")
    #expect(Meals(rawValue: "").values.isEmpty)
    #expect(Meals([.lateNight, .breakfast]).rawValue == "breakfast,lateNight")
    #expect(Meal.allCases.map(\.title) == ["Breakfast", "Lunch", "Dinner", "Late night"])
  }

  @Test func placeWhenRoundTripsAndAlwaysClearsUnusedColumns() {
    var place = Place(id: UUID(), householdID: UUID(), name: "Fixture", latitude: 1, longitude: 2)
    let yearly = PlaceWhen.yearly(from: MonthDay(month: 11, day: 20), to: MonthDay(month: 1, day: 5))
    place.when = yearly
    #expect(place.when == yearly)
    #expect(place.seasonStart == 1120)
    #expect(place.seasonEnd == 105)
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let once = PlaceWhen.once(from: start, to: start.addingTimeInterval(86_400))
    place.when = once
    #expect(place.when == once)
    #expect(place.seasonStart == nil && place.seasonEnd == nil)
    place.when = .always
    #expect(place.when == .always)
    #expect(place.onceStart == nil && place.onceEnd == nil && place.seasonStart == nil && place.seasonEnd == nil)
  }

  @Test func placeOperationsDeduplicateCaptureAndLogVisit() async throws {
    let householdID = UUID()
    let mapID = "maps:fixture-place"
    let captured = MapPlace(id: UUID(), name: "Fixture Cafe", latitude: 40.7, longitude: -73.9,
      pointOfInterestCategory: "restaurant", address: "123 Fiction St", mapItemIdentifier: mapID)
    try await database.write { db in
      try Household.insert { Household.Draft(Household(id: householdID)) }.execute(db)
      let place = try PlaceOperations.add(captured, kind: .food, householdID: householdID, in: db)
      let duplicate = try PlaceOperations.add(captured, kind: .food, householdID: householdID, in: db)
      #expect(duplicate.id == place.id)
      #expect(try Place.fetchCount(db) == 1)
      let visit = PlaceVisit(id: UUID(), placeID: place.id, day: Date(timeIntervalSince1970: 1_800_000_000))
      try PlaceOperations.logVisit(visit, in: db)
      #expect(try Place.find(place.id).fetchOne(db)?.standing == .tried(nil))
      try PlaceOperations.setStanding(.tried(.ourPlace), authorID: nil, for: place.id, in: db)
      try PlaceOperations.logVisit(PlaceVisit(id: UUID(), placeID: place.id, day: visit.day), verdict: .onceWasEnough, in: db)
      #expect(try Place.find(place.id).fetchOne(db)?.standing == .tried(.ourPlace))
      try PlaceOperations.deletePlace(place.id, in: db)
      #expect(try PlaceVisit.fetchCount(db) == 0)
    }
  }

  @Test func placeEditAndVisitKeepStandingAttributionAndNewYorkDay() async throws {
    let householdID = UUID()
    let authorID = UUID()
    let calendar = Calendar(identifier: .gregorian)
    var newYorkCalendar = calendar
    newYorkCalendar.timeZone = TimeZone(identifier: "America/New_York")!
    let nyCalendar = newYorkCalendar
    let visitDate = nyCalendar.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 15))!
    try await database.write { db in
      let household = Household(id: householdID)
      try Household.insert { Household.Draft(household) }.execute(db)
      let place = try PlaceOperations.add(
        MapPlace(id: UUID(), name: "Fixture Bistro", latitude: 40.7, longitude: -73.9),
        kind: .food, householdID: householdID, in: db
      )
      let visit = PlaceVisit(id: UUID(), placeID: place.id, day: visitDate, authorID: authorID)
      try PlaceOperations.logVisit(visit, verdict: .ourPlace, in: db)
      try PlaceOperations.updateDetails(
        name: "Remote name", kind: place.kind, meals: place.meals, address: place.address,
        websiteURL: place.websiteURL, note: place.note, when: place.when, basedOn: place, updatedAt: visit.createdAt,
        for: place.id, in: db
      )
      try PlaceOperations.updateDetails(
        name: place.name, kind: place.kind, meals: place.meals, address: place.address,
        websiteURL: place.websiteURL, note: "A new note",
        when: .yearly(from: MonthDay(month: 11, day: 20), to: MonthDay(month: 1, day: 5)),
        basedOn: place, updatedAt: visit.createdAt,
        for: place.id, in: db
      )
      try PlaceOperations.updateDetails(
        name: place.name, kind: place.kind, meals: place.meals, address: place.address,
        websiteURL: place.websiteURL, note: "A newer note", when: place.when, basedOn: place,
        updatedAt: visit.createdAt, for: place.id, in: db
      )

      let updated = try #require(try Place.find(place.id).fetchOne(db))
      let storedVisit = try #require(try PlaceVisit.find(visit.id).fetchOne(db))
      #expect(updated.name == "Remote name")
      #expect(updated.note == "A newer note")
      #expect(updated.when == .yearly(from: MonthDay(month: 11, day: 20), to: MonthDay(month: 1, day: 5)))
      #expect(updated.standing == .tried(.ourPlace))
      #expect(updated.authorID == authorID)
      #expect(nyCalendar.dateComponents([.year, .month, .day, .hour], from: storedVisit.day)
        == DateComponents(year: 2026, month: 11, day: 25, hour: 0))
    }
  }

  @Test func placeWhenEditClearsTheColumnsTheNewCaseDoesNotUse() async throws {
    var nyCalendar = Calendar(identifier: .gregorian)
    nyCalendar.timeZone = TimeZone(identifier: "America/New_York")!
    let start = nyCalendar.date(from: DateComponents(year: 2027, month: 3, day: 3))!
    let end = nyCalendar.date(from: DateComponents(year: 2027, month: 3, day: 5))!
    try await database.write { db in
      let householdID = UUID()
      try Household.insert { Household.Draft(Household(id: householdID)) }.execute(db)
      let place = try PlaceOperations.add(
        MapPlace(id: UUID(), name: "Pop-up", latitude: 40.7, longitude: -73.9),
        kind: .shop, householdID: householdID, in: db
      )
      func update(_ when: PlaceWhen, basedOn original: Place) throws -> Place {
        try PlaceOperations.updateDetails(
          name: original.name, kind: original.kind, meals: original.meals, address: original.address,
          websiteURL: original.websiteURL, note: original.note, when: when, basedOn: original,
          updatedAt: original.updatedAt, for: place.id, in: db
        )
        return try #require(try Place.find(place.id).fetchOne(db))
      }

      let once = try update(.once(from: start, to: end), basedOn: place)
      #expect(once.whenKind == .once)
      #expect(once.onceStart == start && once.onceEnd == end)
      #expect(once.seasonStart == nil && once.seasonEnd == nil)

      let yearly = try update(.yearly(from: MonthDay(month: 6, day: 1), to: MonthDay(month: 8, day: 31)), basedOn: once)
      #expect(yearly.whenKind == .yearly)
      #expect(yearly.seasonStart == 601 && yearly.seasonEnd == 831)
      #expect(yearly.onceStart == nil && yearly.onceEnd == nil)

      let always = try update(.always, basedOn: yearly)
      #expect(always.whenKind == .always)
      #expect(always.seasonStart == nil && always.seasonEnd == nil)
      #expect(always.onceStart == nil && always.onceEnd == nil)
    }
  }

  @Test func householdConvergenceRepointsPrivatePlacesAndCascadesSharedOnes() async throws {
    try await database.write { db in
      let survivor = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 1))
      let loser = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 2))
      try Household.insert { Household.Draft(survivor); Household.Draft(loser) }.execute(db)
      let place = Place(id: UUID(), householdID: loser.id, name: "Fixture Park", latitude: 40, longitude: -73)
      try Place.insert { Place.Draft(place) }.execute(db)
      let visit = PlaceVisit(id: UUID(), placeID: place.id, day: .now)
      try PlaceVisit.insert { PlaceVisit.Draft(visit) }.execute(db)
      _ = try Household.ensureDefault(in: db, sharing: { _ in .private })
      #expect(try Place.find(place.id).fetchOne(db)?.householdID == survivor.id)
      #expect(try PlaceVisit.find(visit.id).fetchOne(db) != nil)
    }
  }

  @Test func householdConvergenceDeletesPlacesFromLosingSharedHousehold() async throws {
    try await database.write { db in
      let survivor = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 1))
      let loser = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 2))
      try Household.insert { Household.Draft(survivor); Household.Draft(loser) }.execute(db)
      let place = Place(id: UUID(), householdID: loser.id, name: "Shared loser", latitude: 40, longitude: -73)
      try Place.insert { Place.Draft(place) }.execute(db)
      let visit = PlaceVisit(id: UUID(), placeID: place.id, day: .now)
      try PlaceVisit.insert { PlaceVisit.Draft(visit) }.execute(db)
      _ = try Household.ensureDefault(in: db) { household in
        household.id == survivor.id ? .sharedWithMe : .private
      }
      #expect(try Household.find(loser.id).fetchOne(db) == nil)
      #expect(try Place.find(place.id).fetchOne(db) == nil)
      #expect(try PlaceVisit.find(visit.id).fetchOne(db) == nil)
    }
  }

  @Test func listingTimeRoundTripsThroughColumns() {
    let opens = Date(timeIntervalSince1970: 1_800_000_000)
    let closes = Date(timeIntervalSince1970: 1_800_100_000)
    var listing = Listing(
      id: UUID(), sourceID: UUID(), stableKey: "run", title: "The Play",
      startsAt: opens, rung: .model, capturedBy: .mac
    )
    listing.time = .run(opens: opens, closes: closes)
    #expect(listing.time == .run(opens: opens, closes: closes))
    listing.time = .performance(closes)
    #expect(listing.time == .performance(closes))
  }

  @Test func stayDepartureRoundTripsThroughColumns() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date, departure: .tentative(date))
    #expect(stay.departure == .tentative(date))
    let openStay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date, departure: .open)
    #expect(openStay.departure == .open)
  }

  @Test func registrySeeds45ActiveSourcesAndPreservesCheckHistory() async throws {
    try await database.write { db in
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let seeded = try Source.fetchAll(db)
      #expect(seeded.count == 45)
      #expect(seeded.filter { $0.mode == .automated }.count == 19)
      #expect(seeded.filter { $0.mode == .manual }.count == 26)
      guard let source = seeded.first else { return }
      try Source.find(source.id).update {
        $0.lastCheckedAt = #bind(Date(timeIntervalSince1970: 1_800_000_000))
        $0.lastCheckOutcome = #bind(.failed)
        $0.lastListingCount = #bind(7)
        $0.consecutiveFailures = #bind(3)
      }.execute(db)
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let updated = try Source.find(source.id).fetchOne(db)
      #expect(updated?.lastCheckOutcome == .failed)
      #expect(updated?.lastListingCount == 7)
      #expect(updated?.consecutiveFailures == 3)
    }
  }

  @Test func sourcePageURLFallsBackToRegistryPage() {
    let source = Source(
      id: UUID(), householdID: UUID(), registryID: "test", name: "Test", type: "venue",
      priority: "core", area: "NYC", mode: .manual, method: "manual",
      listingURL: "https://example.com/events", registeredHosts: "[\"example.com\"]", cadence: "weekly"
    )
    #expect(source.pageURL == source.listingURL)
    #expect(Source(
      id: source.id, householdID: source.householdID, registryID: source.registryID,
      name: source.name, type: source.type, priority: source.priority, area: source.area,
      mode: source.mode, method: source.method, listingURL: source.listingURL,
      startPageURL: "https://example.com/calendar", registeredHosts: source.registeredHosts,
      cadence: "weekly"
    ).pageURL == "https://example.com/calendar")
  }

  @Test func registrySyncPreservesSourceFixesAndClearsStartPageWhenRegistryCatchesUp() async throws {
    try await database.write { db in
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let source = try #require(Source.fetchAll(db).first { $0.registryID == "town-hall" })
      try Source.find(source.id).update {
        $0.startPageURL = #bind("https://thetownhall.org/calendar")
        $0.flaggedAt = #bind(Date(timeIntervalSince1970: 1_800_000_000))
        $0.flagNote = #bind("wrong page")
      }.execute(db)

      try Source.syncFromRegistry(data: registryData(
        id: source.registryID, name: source.name, listingURL: "https://thetownhall.org/calendar"
      ), in: db, sharing: { _ in .private })
      let updated = try #require(try Source.find(source.id).fetchOne(db))
      #expect(updated.startPageURL == nil)
      #expect(updated.flaggedAt == Date(timeIntervalSince1970: 1_800_000_000))
      #expect(updated.flagNote == "wrong page")
    }
  }

  @Test func registrySyncPreservesSourceFixesWhenOtherRegistryFieldsChange() async throws {
    try await database.write { db in
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let source = try #require(Source.fetchAll(db).first { $0.registryID == "town-hall" })
      let startPage = "https://thetownhall.org/calendar"
      let flaggedAt = Date(timeIntervalSince1970: 1_800_000_000)
      try Source.find(source.id).update {
        $0.startPageURL = #bind(startPage)
        $0.flaggedAt = #bind(flaggedAt)
        $0.flagNote = #bind("wrong page")
      }.execute(db)

      try Source.syncFromRegistry(data: registryData(
        id: source.registryID, name: "Town Hall Updated", listingURL: source.listingURL
      ), in: db, sharing: { _ in .private })
      let updated = try #require(try Source.find(source.id).fetchOne(db))
      #expect(updated.name == "Town Hall Updated")
      #expect(updated.startPageURL == startPage)
      #expect(updated.flaggedAt == flaggedAt)
      #expect(updated.flagNote == "wrong page")
    }
  }

  @Test func unchangedRegistrySyncDoesNotTouchSourceSyncMetadata() async throws {
    try await database.write { db in
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      guard let source = try Source.fetchAll(db).first else { return }
      try Source.find(source.id).update {
        $0.startPageURL = #bind("https://example.com/app-page")
        $0.flaggedAt = #bind(Date(timeIntervalSince1970: 1_800_000_000))
        $0.flagNote = #bind("does not read")
      }.execute(db)
    }
    let before = try await database.read { db in
      try SyncMetadata.where { $0.recordType.eq("sources") }
        .fetchAll(db)
        .map { "\($0.id.recordPrimaryKey):\($0.userModificationTime)" }
        .sorted()
    }
    try await database.write { db in
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
    }
    let after = try await database.read { db in
      try SyncMetadata.where { $0.recordType.eq("sources") }
        .fetchAll(db)
        .map { "\($0.id.recordPrimaryKey):\($0.userModificationTime)" }
        .sorted()
    }
    #expect(!before.isEmpty)
    #expect(after == before)
  }

  @Test func offlineRegistryDuplicatesConvergeAndKeepListings() async throws {
    try await database.write { db in
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let sources = try Source.fetchAll(db)
      let original = try #require(sources.first)
      let duplicate = Source(
        id: UUID(), householdID: original.householdID, registryID: original.registryID,
        name: "stale duplicate", type: original.type, priority: original.priority,
        area: original.area, mode: original.mode, method: original.method,
        listingURL: original.listingURL, registeredHosts: original.registeredHosts,
        cadence: original.cadence, createdAt: Date(timeIntervalSince1970: 1)
      )
      try Source.insert { Source.Draft(duplicate) }.execute(db)
      let canonicalBeforeConvergence = try Source.canonical.fetchAll(db)
      #expect(canonicalBeforeConvergence.count == 45)
      #expect(canonicalBeforeConvergence.first { $0.registryID == original.registryID }?.id == duplicate.id)
      let listing = Listing(
        id: UUID(), sourceID: original.id, stableKey: "source-test:event", title: "Test",
        startsAt: Date(timeIntervalSince1970: 1_800_000_000), rung: .adapter, capturedBy: .mac
      )
      try Listing.insert { Listing.Draft(listing) }.execute(db)
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let remaining = try Source.where { $0.registryID.eq(original.registryID) }.fetchAll(db)
      let repointed = try Listing.find(listing.id).fetchOne(db)
      #expect(remaining.count == 1)
      #expect(remaining.first?.id == duplicate.id)
      #expect(repointed?.sourceID == duplicate.id)
    }
  }

  @Test func convergenceQueuesHouseholdAndSourceLoserDeletionsForCloudKit() async throws {
    let loserHouseholdID = UUID()
    let loserSourceID = UUID()
    try await database.write { db in
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let household = try Household.ensureDefault(in: db, sharing: { _ in .private })
      let source = try #require(Source.fetchAll(db).first)
      let loserHousehold = Household(id: loserHouseholdID, createdAt: household.createdAt.addingTimeInterval(1))
      let loserSource = Source(
        id: loserSourceID, householdID: loserHousehold.id, registryID: source.registryID,
        name: "duplicate source", type: source.type, priority: source.priority, area: source.area,
        mode: source.mode, method: source.method, adapter: source.adapter, adapterVenue: source.adapterVenue,
        listingURL: source.listingURL, registeredHosts: source.registeredHosts,
        excludedHosts: source.excludedHosts, cadence: source.cadence,
        createdAt: source.createdAt.addingTimeInterval(1)
      )
      try Household.insert { Household.Draft(loserHousehold) }.execute(db)
      try Source.insert { Source.Draft(loserSource) }.execute(db)
    }

    try await database.write { db in
      _ = try Household.ensureDefault(in: db, sharing: { _ in .private })
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
    }

    let deletedRecordIDs = try await database.read { db in
      try SyncMetadata.where { $0._isDeleted }
        .fetchAll(db)
        .map { "\($0.id.recordPrimaryKey):\($0.recordType)" }
    }
    #expect(deletedRecordIDs.contains("\(loserHouseholdID.uuidString.lowercased()):households"))
    #expect(deletedRecordIDs.contains("\(loserSourceID.uuidString.lowercased()):sources"))
  }

  @Test func defaultHouseholdChoosesOldestAndRepointsSources() async throws {
    try await database.write { db in
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let oldest = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 1))
      let newer = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 2))
      try Household.insert {
        Household.Draft(oldest)
        Household.Draft(newer)
      }.execute(db)
      let source = try #require(Source.fetchAll(db).first)
      try Source.find(source.id).update { $0.householdID = #bind(newer.id) }.execute(db)
      let oldPerson = Person(
        id: Person.id(householdID: oldest.id, recordName: "jon-record"), householdID: oldest.id,
        iCloudUserRecordName: "jon-record", displayName: "Jon"
      )
      let newPerson = Person(
        id: Person.id(householdID: newer.id, recordName: "jon-record"), householdID: newer.id,
        iCloudUserRecordName: "jon-record", displayName: ""
      )
      try Person.insert { Person.Draft(oldPerson); Person.Draft(newPerson) }.execute(db)
      let olderTaste = TasteRecord(
        id: TasteRecord.id(householdID: oldest.id, sourceRegistryID: "venue", stableKey: "show"),
        householdID: oldest.id, sourceRegistryID: "venue", sourceName: "Venue", stableKey: "show",
        title: "Older", performers: "", startsAt: Date(timeIntervalSince1970: 1), kind: .kept,
        authorID: oldPerson.id, firstDecidedAt: Date(timeIntervalSince1970: 1),
        updatedAt: Date(timeIntervalSince1970: 10)
      )
      let newerTaste = TasteRecord(
        id: TasteRecord.id(householdID: newer.id, sourceRegistryID: "venue", stableKey: "show"),
        householdID: newer.id, sourceRegistryID: "venue", sourceName: "Venue", stableKey: "show",
        title: "Newer", performers: "", startsAt: Date(timeIntervalSince1970: 1), kind: .interested,
        suggestion: .keep,
        authorID: newPerson.id, firstDecidedAt: Date(timeIntervalSince1970: 2),
        updatedAt: Date(timeIntervalSince1970: 20)
      )
      let nonCollidingTaste = TasteRecord(
        id: TasteRecord.id(householdID: newer.id, sourceRegistryID: "venue", stableKey: "other"),
        householdID: newer.id, sourceRegistryID: "venue", sourceName: "Venue", stableKey: "other",
        title: "Other", performers: "", startsAt: Date(timeIntervalSince1970: 1), kind: .kept,
        authorID: newPerson.id, firstDecidedAt: Date(timeIntervalSince1970: 3),
        updatedAt: Date(timeIntervalSince1970: 30)
      )
      try TasteRecord.insert {
        TasteRecord.Draft(olderTaste)
        TasteRecord.Draft(newerTaste)
        TasteRecord.Draft(nonCollidingTaste)
      }.execute(db)
      let tasteNote = TasteNote(
        id: UUID(), householdID: newer.id, authorID: newPerson.id,
        subject: "The Show", body: "A note written by Wendy",
        createdAt: Date(timeIntervalSince1970: 2), updatedAt: Date(timeIntervalSince1970: 20)
      )
      try TasteNote.insert { TasteNote.Draft(tasteNote) }.execute(db)
      let listing = Listing(
        id: UUID(), sourceID: source.id, stableKey: "attributed", title: "Show",
        startsAt: Date(timeIntervalSince1970: 100), rung: .adapter, capturedBy: .mac
      )
      try Listing.insert { Listing.Draft(listing) }.execute(db)
      let reaction = Reaction(
        id: UUID(), listingID: listing.id, kind: .kept, authorID: newPerson.id,
        updatedAt: Date(timeIntervalSince1970: 20)
      )
      try Reaction.insert { Reaction.Draft(reaction) }.execute(db)
      let capturedPlace = MapPlace(id: UUID(), name: "New household cafe", latitude: 40.72, longitude: -73.94)
      let savedPlace = try PlaceOperations.add(capturedPlace, kind: .food, householdID: newer.id, in: db)
      let picture = try PlaceImageOperations.add(
        ProcessedImage(display: Data([1]), thumbnail: Data([2]), width: 1, height: 1),
        to: savedPlace.id, source: .photos, now: Date(timeIntervalSince1970: 99), id: UUID(), in: db
      )
      let defaultHousehold = try Household.ensureDefault(in: db, sharing: { _ in .private })
      #expect(defaultHousehold.id == oldest.id)
      #expect(try Household.fetchAll(db).count == 1)
      #expect(try Place.find(savedPlace.id).fetchOne(db)?.householdID == oldest.id)
      #expect(try PlaceImage.find(picture.id).fetchOne(db)?.placeID == savedPlace.id)
      #expect(try Source.where { $0.householdID.neq(oldest.id) }.fetchCount(db) == 0)
      let rekeyedTasteID = TasteRecord.id(householdID: oldest.id, sourceRegistryID: "venue", stableKey: "show")
      #expect(try TasteRecord.fetchAll(db).filter { $0.stableKey == "show" }.count == 1)
      #expect(try TasteRecord.find(rekeyedTasteID).fetchOne(db)?.title == "Newer")
      #expect(try TasteRecord.find(rekeyedTasteID).fetchOne(db)?.suggestion == .keep)
      let rekeyedPersonID = Person.id(householdID: oldest.id, recordName: "jon-record")
      let rekeyedOtherTasteID = TasteRecord.id(householdID: oldest.id, sourceRegistryID: "venue", stableKey: "other")
      #expect(try TasteRecord.find(rekeyedOtherTasteID).fetchOne(db)?.authorID == rekeyedPersonID)
      #expect(try TasteNote.find(tasteNote.id).fetchOne(db)?.householdID == oldest.id)
      #expect(try TasteNote.find(tasteNote.id).fetchOne(db)?.authorID == rekeyedPersonID)
      #expect(try Person.fetchAll(db).filter { $0.iCloudUserRecordName == "jon-record" }.count == 1)
      #expect(try Reaction.find(reaction.id).fetchOne(db)?.authorID == rekeyedPersonID)
    }
  }

  @Test func participantKeepsTheSharedSeedAndDeletesItsPrivateDuplicate() async throws {
    let privateHousehold = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 1))
    let sharedHousehold = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 2))
    try await database.write { db in
      try Household.insert { Household.Draft(privateHousehold) }.execute(db)
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let privateSources = try Source.fetchAll(db)
      #expect(privateSources.count == 45)

      try Household.insert { Household.Draft(sharedHousehold) }.execute(db)
      let sharedSources = privateSources.map { copy($0, to: sharedHousehold.id) }
      for source in sharedSources { try Source.insert { Source.Draft(source) }.execute(db) }

      let privateListing = try makeListing(sourceID: privateSources[0].id, key: "private", title: "Private")
      let sharedListing = try makeListing(sourceID: sharedSources[0].id, key: "shared", title: "Shared")
      try Listing.insert { Listing.Draft(privateListing); Listing.Draft(sharedListing) }.execute(db)
      let privateReaction = Reaction(id: UUID(), listingID: privateListing.id, kind: .kept)
      let sharedReaction = Reaction(id: UUID(), listingID: sharedListing.id, kind: .interested)
      try Reaction.insert { Reaction.Draft(privateReaction); Reaction.Draft(sharedReaction) }.execute(db)

      let states: [UUID: HouseholdSharing] = [
        privateHousehold.id: .private, sharedHousehold.id: .sharedWithMe
      ]
      let sharing: (Household) -> HouseholdSharing = { states[$0.id, default: .private] }
      let survivor = try Household.ensureDefault(in: db, sharing: sharing)
      try Source.syncFromRegistry(in: db, sharing: sharing)

      #expect(survivor.id == sharedHousehold.id)
      #expect(try Household.fetchAll(db).map(\.id) == [sharedHousehold.id])
      let remainingSources = try Source.fetchAll(db)
      #expect(remainingSources.count == 45)
      #expect(Set(remainingSources.map(\.id)) == Set(sharedSources.map(\.id)))
      #expect(Set(remainingSources.map(\.id)).isDisjoint(with: Set(privateSources.map(\.id))))
      #expect(try Listing.find(privateListing.id).fetchOne(db) == nil)
      #expect(try Reaction.find(privateReaction.id).fetchOne(db) == nil)
      let survivingSharedListing = try #require(try Listing.find(sharedListing.id).fetchOne(db))
      #expect(survivingSharedListing.sourceID == sharedListing.sourceID)
      #expect(survivingSharedListing.title == sharedListing.title)
      let survivingSharedReaction = try #require(try Reaction.find(sharedReaction.id).fetchOne(db))
      #expect(survivingSharedReaction.listingID == sharedReaction.listingID)
      #expect(survivingSharedReaction.kind == sharedReaction.kind)
      #expect(try Household.find(sharedHousehold.id).fetchOne(db)?.registryVersion == nil)
    }
  }

  @Test func participantDoesNotSeedOrAdvanceRegistryVersion() async throws {
    let household = Household(
      id: UUID(), createdAt: Date(timeIntervalSince1970: 1), registryVersion: "1.3"
    )
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let participant: (Household) -> HouseholdSharing = { _ in .sharedWithMe }
      try Source.syncFromRegistry(
        data: registryData(id: "new-source", name: "New", listingURL: "https://example.com", version: "1.4"),
        in: db, sharing: participant
      )
      #expect(try Source.fetchAll(db).isEmpty)
      #expect(try Household.find(household.id).fetchOne(db)?.registryVersion == "1.3")
    }
  }

  @Test func sharedOwnerDeletesLoserChildrenWithoutReparenting() async throws {
    let privateHousehold = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 1))
    let sharedHousehold = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 2))
    let stay = Stay(
      id: UUID(), householdID: privateHousehold.id, arrivesOn: Date(timeIntervalSince1970: 10), departure: .open
    )
    let taste = TasteRecord(
      id: TasteRecord.id(householdID: privateHousehold.id, sourceRegistryID: "venue", stableKey: "show"),
      householdID: privateHousehold.id, sourceRegistryID: "venue", sourceName: "Venue", stableKey: "show",
      title: "Show", performers: "", startsAt: Date(timeIntervalSince1970: 100), kind: .kept,
      firstDecidedAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: 2)
    )
    let tasteNote = TasteNote(id: UUID(), householdID: privateHousehold.id, body: "Private note")
    try await database.write { db in
      try Household.insert { Household.Draft(privateHousehold); Household.Draft(sharedHousehold) }.execute(db)
      try Stay.insert { Stay.Draft(stay) }.execute(db)
      try TasteRecord.insert { TasteRecord.Draft(taste) }.execute(db)
      try TasteNote.insert { TasteNote.Draft(tasteNote) }.execute(db)
      let states: [UUID: HouseholdSharing] = [
        privateHousehold.id: .private, sharedHousehold.id: .sharedByMe
      ]
      let sharing: (Household) -> HouseholdSharing = { states[$0.id, default: .private] }
      let survivor = try Household.ensureDefault(in: db, sharing: sharing)
      #expect(survivor.id == sharedHousehold.id)
      #expect(try Household.fetchAll(db).map(\.id) == [sharedHousehold.id])
      #expect(try Stay.fetchAll(db).isEmpty)
      #expect(try TasteRecord.fetchAll(db).isEmpty)
      #expect(try TasteNote.fetchAll(db).isEmpty)
    }
  }

  @Test func registryAddsTheDeclaredPaginationRules() async throws {
    try await database.write { db in
      try Source.syncFromRegistry(in: db, sharing: { _ in .private })
      let sources = try Source.fetchAll(db)
      #expect(sources.first { $0.registryID == "bowery-ballroom" }?.pagination?.contains("mercuryeastpresents.com") == true)
      #expect(sources.first { $0.registryID == "the-stand" }?.pagination?.contains("months_ahead") == true)
      #expect(sources.first { $0.registryID == "ny-comedy-club" }?.pagination?.contains("months_ahead") == true)
      #expect(sources.first { $0.registryID == "brooklyn-steel" }?.feedURL == "https://aegwebprod.blob.core.windows.net/json/events/59/events.json")
      #expect(sources.first { $0.registryID == "caveat" }?.feedURL == "https://caveat.nyc/api/events/listings")
      #expect(sources.first { $0.registryID == "union-hall" }?.adapter == "spacecraftEvents")
      #expect(sources.first { $0.registryID == "union-hall" }?.listingURL == "https://unionhallny.com/calendar")
      #expect(Source.checkingOptions(for: "union-hall")?.captureHelper == "spacecraftScroll")
      #expect(Source.checkingOptions(for: "union-hall")?.detailPages?.maxPerPass == 30)
      #expect(sources.first { $0.registryID == "greene-space" }?.listingURL == "https://wnyc.org/events")
      #expect(sources.first { $0.registryID == "ucb" }?.mode == .manual)
      #expect(sources.first { $0.registryID == "ucb" }?.method == "manual")
      #expect(sources.first { $0.registryID == "ucb" }?.cadence == "weekly")
    }
  }

  @Test func changedListingContentUpdatesTheExistingRow() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let old = try makeListing(sourceID: sourceID, key: "event", title: "Old title")
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    try await database.write { db in
      try Listing.insert { Listing.Draft(old) }.execute(db)
      let counts = try Listing.reconcile(
        [extracted("event", title: "New title")], sourceID: sourceID, complete: true,
        now: now, makeID: UUID.init, in: db
      )
      #expect(counts == ListingReconcileCounts(changed: 1))
      #expect(counts.written == 1)
      let updated = try #require(try Listing.find(old.id).fetchOne(db))
      #expect(updated.id == old.id)
      #expect(updated.title == "New title")
      #expect(updated.updatedAt == now)
    }
  }

  @Test func provenanceOnlyChangeDoesNotWrite() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let old = try makeListing(sourceID: sourceID, key: "event", title: "Same", rung: .adapter)
    try await database.write { db in
      try Listing.insert { Listing.Draft(old) }.execute(db)
      let counts = try Listing.reconcile(
        [extracted("event", title: "Same", rung: .model)], sourceID: sourceID,
        complete: true, now: .now, makeID: UUID.init, in: db
      )
      #expect(counts == ListingReconcileCounts())
      #expect(counts.written == 0)
      #expect(try Listing.find(old.id).fetchOne(db)?.rung == .adapter)
    }
  }

  @Test func missingListingIsRestoredWhenItReturnsAndPartialChecksLeaveItAlone() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    let retained = try makeListing(sourceID: sourceID, key: "retained", title: "Retained", date: now.addingTimeInterval(86_400))
    let absent = try makeListing(sourceID: sourceID, key: "absent", title: "Absent", date: now.addingTimeInterval(86_400))
    try await database.write { db in
      try Listing.insert { Listing.Draft(retained); Listing.Draft(absent) }.execute(db)
      _ = try Listing.reconcile([extracted("retained", title: "Retained")], sourceID: sourceID,
        complete: false, now: now, makeID: UUID.init, in: db)
      #expect(try Listing.find(absent.id).fetchOne(db)?.status == .listed)
      _ = try Listing.reconcile([extracted("retained", title: "Retained")], sourceID: sourceID,
        complete: true, now: now, makeID: UUID.init, in: db)
      #expect(try Listing.find(absent.id).fetchOne(db)?.status == .missing)
      _ = try Listing.reconcile([extracted("retained", title: "Retained"), extracted("absent", title: "Absent")],
        sourceID: sourceID, complete: true, now: now, makeID: UUID.init, in: db)
      #expect(try Listing.find(absent.id).fetchOne(db)?.status == .listed)
    }
  }

  @Test func reconcileCountsNewChangedRestoredAndMarkedMissingListings() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    let changed = try makeListing(sourceID: sourceID, key: "changed", title: "Old title")
    let restored = try makeListing(sourceID: sourceID, key: "restored", title: "Back again")
    let restoredRow = Listing(id: restored.id, sourceID: restored.sourceID, stableKey: restored.stableKey,
      title: restored.title, performers: restored.performers, room: restored.room, ticketURL: restored.ticketURL,
      onSaleAt: restored.onSaleAt, startsAt: restored.startsAt, closesAt: restored.closesAt,
      status: .missing, rung: restored.rung, capturedBy: restored.capturedBy,
      firstSeenAt: restored.firstSeenAt, updatedAt: restored.updatedAt)
    let absent = try makeListing(sourceID: sourceID, key: "absent", title: "No longer listed",
      date: now.addingTimeInterval(86_400))
    try await database.write { db in
      try Listing.insert { Listing.Draft(changed); Listing.Draft(restoredRow); Listing.Draft(absent) }.execute(db)
      let counts = try Listing.reconcile([
        extracted("changed", title: "New title"),
        extracted("restored", title: "Back again"),
        extracted("new", title: "Brand new")
      ], sourceID: sourceID, complete: true, now: now, makeID: UUID.init, in: db)
      #expect(counts.new == 1)
      #expect(counts.changed == 2)
      #expect(counts.markedMissing == 1)
      #expect(counts.written == 4)
    }
  }

  @Test func duplicateListingsConvergeAndKeepTheirReaction() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let earlier = Date(timeIntervalSince1970: 1_800_000_000)
    let survivor = try makeListing(sourceID: sourceID, key: "event", title: "Show", firstSeenAt: earlier)
    let loser = try makeListing(sourceID: sourceID, key: "event", title: "Show", firstSeenAt: earlier.addingTimeInterval(1))
    try await database.write { db in
      try Listing.insert { Listing.Draft(survivor); Listing.Draft(loser) }.execute(db)
      let reaction = Reaction(id: UUID(), listingID: loser.id, kind: .booked)
      try Reaction.insert { Reaction.Draft(reaction) }.execute(db)
      _ = try Listing.reconcile([extracted("event", title: "Show")], sourceID: sourceID,
        complete: true, now: .now, makeID: UUID.init, in: db)
      #expect(try Listing.where { $0.sourceID.eq(sourceID) }.fetchCount(db) == 1)
      #expect(try Reaction.find(reaction.id).fetchOne(db)?.listingID == survivor.id)
    }
  }

  @Test func pruningDeletesExpiredListingsAndTheirReactionsButKeepsTasteRecords() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let cutoff = Date(timeIntervalSince1970: 1_900_000_000)
    let expired = try makeListing(sourceID: sourceID, key: "old-reacted", title: "Kept", date: cutoff.addingTimeInterval(-1))
    let future = try makeListing(sourceID: sourceID, key: "future-cleared", title: "Cleared", date: cutoff.addingTimeInterval(86_400))
    let reaction = Reaction(id: UUID(), listingID: expired.id, kind: .kept, updatedAt: cutoff.addingTimeInterval(-100))
    try await database.write { db in
      try Listing.insert { Listing.Draft(expired); Listing.Draft(future) }.execute(db)
      try Reaction.insert { Reaction.Draft(reaction) }.execute(db)
      try Reaction.insert { Reaction.Draft(Reaction(id: UUID(), listingID: future.id, kind: .cleared)) }.execute(db)
      try Listing.pruneExpired(before: cutoff, in: db)
      #expect(try Listing.find(expired.id).fetchOne(db) == nil)
      #expect(try Reaction.where { $0.listingID.eq(expired.id) }.fetchCount(db) == 0)
      #expect(try TasteRecord.fetchCount(db) == 2)
      #expect(try Listing.find(future.id).fetchOne(db) != nil)
    }
  }

  @Test func tasteRecordIDIsStableAndInputSensitiveWithVersionEightBits() {
    let household = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let expected = TasteRecord.id(householdID: household, sourceRegistryID: "venue", stableKey: "event")
    #expect(expected == TasteRecord.id(householdID: household, sourceRegistryID: "venue", stableKey: "event"))
    #expect(expected != TasteRecord.id(householdID: UUID(), sourceRegistryID: "venue", stableKey: "event"))
    #expect(expected != TasteRecord.id(householdID: household, sourceRegistryID: "other", stableKey: "event"))
    #expect(expected != TasteRecord.id(householdID: household, sourceRegistryID: "venue", stableKey: "other"))
    let bytes = withUnsafeBytes(of: expected.uuid) { Array($0) }
    #expect(bytes[6] >> 4 == 8)
    #expect(bytes[8] >> 6 == 2)
  }

  @Test func attendingNightSurvivesWentAndClearsOnKept() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    var run = try makeListing(sourceID: sourceID, key: "night", title: "Invented Run")
    run.closesAt = run.startsAt.addingTimeInterval(4 * 86_400)
    let listing = run
    let night = listing.startsAt.addingTimeInterval(86_400 + 3600)
    try await database.write { db in
      try Listing.insert { Listing.Draft(listing) }.execute(db)
      func react(_ kind: ReactionKind, night: Date? = nil) throws {
        try Reaction.upsertForListing(Reaction(id: UUID(), listingID: listing.id, kind: kind, attendsAt: night), in: db)
      }
      func stored() throws -> Reaction? { try Reaction.where { $0.listingID.eq(listing.id) }.fetchOne(db) }
      try react(.booked, night: night)
      try react(.went)
      #expect(try stored()?.attendsAt == night)
      let record = try #require(try TasteRecord.fetchAll(db).first { $0.stableKey == "night" })
      #expect(record.startsAt == night)
      #expect(record.closesAt == nil)
      try react(.kept)
      #expect(try stored()?.attendsAt == nil)
      let single = Listing(id: UUID(), sourceID: sourceID, stableKey: "single", title: "Single",
        startsAt: night, rung: .model, capturedBy: .mac)
      try Listing.insert { Listing.Draft(single) }.execute(db)
      try Reaction.upsertForListing(Reaction(id: UUID(), listingID: single.id, kind: .booked, attendsAt: night), in: db)
      #expect(try Reaction.where { $0.listingID.eq(single.id) }.fetchOne(db)?.attendsAt == nil)
    }
  }

  @Test func reactionsUpsertTasteRecordAndPreserveFirstDecisionTime() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let listing = try makeListing(sourceID: sourceID, key: "taste-upsert", title: "Show")
    let first = Date(timeIntervalSince1970: 1_800_000_000)
    let later = first.addingTimeInterval(300)
    try await database.write { db in
      try Listing.insert { Listing.Draft(listing) }.execute(db)
      try Reaction.upsertForListing(Reaction(id: UUID(), listingID: listing.id, kind: .kept, note: "first", updatedAt: first), suggestion: .keep, in: db)
      try Reaction.upsertForListing(Reaction(id: UUID(), listingID: listing.id, kind: .booked, note: "later", updatedAt: later), in: db)
      let household = try #require(try Source.find(sourceID).fetchOne(db)?.householdID)
      let id = TasteRecord.id(householdID: household, sourceRegistryID: sourceID.uuidString, stableKey: listing.stableKey)
      let record = try #require(try TasteRecord.find(id).fetchOne(db))
      #expect(record.kind == .booked)
      #expect(record.note == "later")
      #expect(record.firstDecidedAt == first)
      #expect(record.updatedAt == later)
      #expect(record.title == listing.title)
      #expect(record.suggestion == .keep)
    }
  }

  @Test func reactionOutsideScreenDoesNotAddSuggestion() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let listing = try makeListing(sourceID: sourceID, key: "no-suggestion", title: "No suggestion")
    try await database.write { db in
      try Listing.insert { Listing.Draft(listing) }.execute(db)
      try Reaction.upsertForListing(
        Reaction(id: UUID(), listingID: listing.id, kind: .kept, updatedAt: Date(timeIntervalSince1970: 1)), in: db
      )
      let householdID = try #require(try Source.find(sourceID).fetchOne(db)?.householdID)
      let id = TasteRecord.id(householdID: householdID, sourceRegistryID: sourceID.uuidString, stableKey: listing.stableKey)
      #expect(try TasteRecord.find(id).fetchOne(db)?.suggestion == nil)
    }
  }

  @Test func screeningWritesKeptAndClearedAndSkipsExistingReactions() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let existing = try makeListing(sourceID: sourceID, key: "already", title: "Already reacted")
    let kept = try makeListing(sourceID: sourceID, key: "kept", title: "Keep")
    let cleared = try makeListing(sourceID: sourceID, key: "cleared", title: "Clear")
    let time = Date(timeIntervalSince1970: 1_800_000_000)
    try await database.write { db in
      try Listing.insert { Listing.Draft(existing); Listing.Draft(kept); Listing.Draft(cleared) }.execute(db)
      try Reaction.insert { Reaction.Draft(Reaction(id: UUID(), listingID: existing.id, kind: .booked)) }.execute(db)
      let written = try Reaction.screen(
        kept: [existing.id, kept.id], cleared: [cleared.id],
        suggestions: [kept.id: .keep, cleared.id: .clear], authorID: nil, now: time, in: db
      )
      #expect(written == 2)
      #expect(try Reaction.where { $0.listingID.eq(existing.id) }.fetchOne(db)?.kind == .booked)
      #expect(try Reaction.where { $0.listingID.eq(kept.id) }.fetchOne(db)?.kind == .kept)
      #expect(try Reaction.where { $0.listingID.eq(cleared.id) }.fetchOne(db)?.kind == .cleared)
      #expect(try TasteRecord.fetchCount(db) == 2)
      #expect(try TasteRecord.where { $0.stableKey.eq("kept") }.fetchOne(db)?.suggestion == .keep)
      #expect(try TasteRecord.where { $0.stableKey.eq("cleared") }.fetchOne(db)?.suggestion == .clear)
    }
  }

  @Test func screeningAcrossSourcesKeepsEachTasteRecordWithItsSource() async throws {
    let firstSource = UUID()
    let secondSource = UUID()
    try await createSource(id: firstSource)
    try await createSource(id: secondSource)
    let kept = try makeListing(sourceID: firstSource, key: "first", title: "First")
    let cleared = try makeListing(sourceID: secondSource, key: "second", title: "Second")
    let later = try makeListing(sourceID: secondSource, key: "later", title: "Later")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    try await database.write { db in
      try Listing.insert { [kept, cleared, later].map(Listing.Draft.init) }.execute(db)
      let written = try Reaction.screen(kept: [kept.id], cleared: [cleared.id],
        suggestions: [kept.id: .keep, cleared.id: .clear], authorID: nil, now: now, in: db)
      #expect(written == 2)
      let records = try TasteRecord.fetchAll(db)
      #expect(records.first { $0.stableKey == kept.stableKey }?.sourceRegistryID == firstSource.uuidString)
      #expect(records.first { $0.stableKey == cleared.stableKey }?.sourceRegistryID == secondSource.uuidString)
      #expect(records.first { $0.stableKey == kept.stableKey }?.suggestion == .keep)
      #expect(records.first { $0.stableKey == cleared.stableKey }?.suggestion == .clear)
      #expect(try Reaction.where { $0.listingID.eq(later.id) }.fetchOne(db) == nil)
    }
  }

  @Test func tasteBackfillIsIdempotent() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let listing = try makeListing(sourceID: sourceID, key: "backfill", title: "Legacy reaction")
    try await database.write { db in
      try Listing.insert { Listing.Draft(listing) }.execute(db)
      try Reaction.insert { Reaction.Draft(Reaction(id: UUID(), listingID: listing.id, kind: .interested)) }.execute(db)
      #expect(try TasteRecord.backfill(in: db) == 1)
      #expect(try TasteRecord.backfill(in: db) == 0)
      #expect(try TasteRecord.fetchCount(db) == 1)
    }
  }

  @Test func recapturingClearedListingDoesNotMakeItNewAgain() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let listing = try makeListing(sourceID: sourceID, key: "screened", title: "Already cleared")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    try await database.write { db in
      try Listing.insert { Listing.Draft(listing) }.execute(db)
      try Reaction.upsertForListing(Reaction(id: UUID(), listingID: listing.id, kind: .cleared, updatedAt: now), in: db)
      _ = try Listing.reconcile([extracted("screened", title: listing.title)], sourceID: sourceID,
        complete: false, now: now, makeID: UUID.init, in: db)
      let source = try #require(try Source.find(sourceID).fetchOne(db))
      let currentListing = try #require(try Listing.find(listing.id).fetchOne(db))
      let reaction = try #require(try Reaction.where { $0.listingID.eq(listing.id) }.fetchOne(db))
      let projection = NewProjection(
        listings: [currentListing], sources: [source], reactions: [reaction], tasteRecordIDs: [], now: now
      )
      #expect(projection.total == 0)
    }
  }

  @Test func changedListingEventURLIsReconciled() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let listing = try makeListing(sourceID: sourceID, key: "event-url-change", title: "Invented Show")
    let eventURL = URL(string: "https://events.example/invented-show")!
    let extractedListing = ExtractedListing(
      stableKey: listing.stableKey, title: listing.title, time: .performance(listing.startsAt),
      eventURL: eventURL, rung: .adapter
    )
    try await database.write { db in
      try Listing.insert { Listing.Draft(listing) }.execute(db)
      let result = try Listing.reconcile([extractedListing], sourceID: sourceID, complete: false,
        now: Date(timeIntervalSince1970: 1_800_000_000), makeID: UUID.init, in: db)
      #expect(result.changed == 1)
      #expect(try Listing.find(listing.id).fetchOne(db)?.eventURL == eventURL.absoluteString)
    }
  }

  @Test func duplicateListingRowsShareTheScreeningDecision() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let first = try makeListing(sourceID: sourceID, key: "duplicate-event", title: "Same event")
    let second = try makeListing(sourceID: sourceID, key: "duplicate-event", title: "Same event")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    try await database.write { db in
      try Listing.insert { Listing.Draft(first); Listing.Draft(second) }.execute(db)
      try Reaction.upsertForListing(
        Reaction(id: UUID(), listingID: first.id, kind: .cleared, updatedAt: now), in: db
      )
      let source = try #require(try Source.find(sourceID).fetchOne(db))
      let tasteRecord = try #require(try TasteRecord.fetchAll(db).first)
      let projection = NewProjection(
        listings: [first, second], sources: [source], reactions: [Reaction(id: UUID(), listingID: first.id, kind: .cleared)],
        tasteRecordIDs: [tasteRecord.id], now: now
      )
      #expect(projection.total == 0)
      let written = try Reaction.screen(kept: [], cleared: [second.id], authorID: nil, now: now, in: db)
      #expect(written == 0)
      #expect(try Reaction.where { $0.listingID.eq(second.id) }.fetchOne(db) == nil)
    }
  }

  @Test func registryRetirementAndReturnAreReconciled() async throws {
    let original = Data(#"{"registry_version":"1.3","sources":[{"id":"bowery-ballroom","name":"Bowery Ballroom","source_type":"venue","priority":"core","listing_url":"https://example.com/bowery","registered_hosts":["example.com"],"mode":"automated","method":"structured_html","cadence":"weekly"}]}"#.utf8)
    let retired = Data(#"{"registry_version":"1.3","sources":[]}"#.utf8)
    try await database.write { db in
      try Source.syncFromRegistry(data: original, in: db, sharing: { _ in .private })
      let source = try #require(Source.fetchAll(db).first { $0.registryID == "bowery-ballroom" })
      try Source.syncFromRegistry(data: retired, in: db, sharing: { _ in .private })
      #expect(try Source.find(source.id).fetchOne(db)?.retiredAt != nil)
      try Source.syncFromRegistry(data: original, in: db, sharing: { _ in .private })
      #expect(try Source.find(source.id).fetchOne(db)?.retiredAt == nil)
    }
  }

  @Test func olderRegistryCannotWriteOrRetireAndNewerRegistryCan() async throws {
    try await database.write { db in
      try Source.syncFromRegistry(data: registryData(
        id: "bowery", name: "Original", listingURL: "https://example.com/old", version: "1.3"
      ), in: db, sharing: { _ in .private })
      let source = try #require(Source.fetchAll(db).first { $0.registryID == "bowery" })
      try Source.syncFromRegistry(data: registryData(
        id: "bowery", name: "Older build", listingURL: "https://example.com/older", version: "1.2"
      ), in: db, sharing: { _ in .private })
      let afterOlder = try #require(try Source.find(source.id).fetchOne(db))
      #expect(afterOlder.name == "Original")
      #expect(afterOlder.listingURL == "https://example.com/old")
      #expect(afterOlder.retiredAt == nil)
      #expect(try Household.find(source.householdID).fetchOne(db)?.registryVersion == "1.3")

      try Source.syncFromRegistry(data: registryData(
        id: "bowery", name: "Updated", listingURL: "https://example.com/new", version: "1.4"
      ), in: db, sharing: { _ in .private })
      #expect(try Source.find(source.id).fetchOne(db)?.name == "Updated")
      #expect(try Household.find(source.householdID).fetchOne(db)?.registryVersion == "1.4")
    }
  }

  @Test func olderRegistryStillConvergesDuplicatesButInsertsAndRetiresNothing() async throws {
    try await database.write { db in
      try Source.syncFromRegistry(data: registryData(
        id: "bowery", name: "Original", listingURL: "https://example.com/old", version: "1.3"
      ), in: db, sharing: { _ in .private })
      let original = try #require(Source.fetchAll(db).first { $0.registryID == "bowery" })
      let duplicate = Source(
        id: UUID(), householdID: original.householdID, registryID: original.registryID,
        name: "offline duplicate", type: original.type, priority: original.priority,
        area: original.area, mode: original.mode, method: original.method,
        listingURL: original.listingURL, registeredHosts: original.registeredHosts,
        cadence: original.cadence, createdAt: Date(timeIntervalSince1970: 1)
      )
      try Source.insert { Source.Draft(duplicate) }.execute(db)
      let listing = Listing(
        id: UUID(), sourceID: original.id, stableKey: "source-test:event", title: "Test",
        startsAt: Date(timeIntervalSince1970: 1_800_000_000), rung: .adapter, capturedBy: .mac
      )
      try Listing.insert { Listing.Draft(listing) }.execute(db)

      try Source.syncFromRegistry(data: registryData(
        id: "townhall", name: "Older build only", listingURL: "https://example.com/townhall", version: "1.2"
      ), in: db, sharing: { _ in .private })

      let remaining = try Source.where { $0.registryID.eq("bowery") }.fetchAll(db)
      #expect(remaining.map(\.id) == [duplicate.id])
      #expect(remaining.first?.retiredAt == nil)
      #expect(try Listing.find(listing.id).fetchOne(db)?.sourceID == duplicate.id)
      #expect(try Source.where { $0.registryID.eq("townhall") }.fetchAll(db).isEmpty)
      #expect(try Household.find(original.householdID).fetchOne(db)?.registryVersion == "1.3")
    }
  }

  @Test func missingGuardUsesOnlyCheckedFutureRows() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    for (total, found, held, marked) in [(48, 2, 46, 0), (445, 388, 0, 57), (5, 1, 0, 4)] {
      let sourceID = UUID()
      try await createSource(id: sourceID)
      try await database.write { db in
        let rows = (0..<total).map { index in
          Listing(id: UUID(), sourceID: sourceID, stableKey: "show-\(index)", title: "Show \(index)",
            startsAt: now.addingTimeInterval(86_400), rung: .adapter, capturedBy: .mac)
        }
        for row in rows { try Listing.insert { Listing.Draft(row) }.execute(db) }
        let items = rows.prefix(found).map {
          ExtractedListing(stableKey: $0.stableKey, title: $0.title, time: .performance($0.startsAt), rung: .adapter)
        }
        let counts = try Listing.reconcile(items, sourceID: sourceID, complete: true, now: now, makeID: UUID.init, in: db)
        #expect(counts.heldBack == held)
        #expect(counts.markedMissing == marked)
      }
    }
  }

  @Test func browserRowsBecomeEligibleOnlyAfterACheck() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let start = now.addingTimeInterval(86_400)
    let browser = Listing(id: UUID(), sourceID: sourceID, stableKey: "browser", title: "Browser",
      startsAt: start, rung: .model, capturedBy: .browser)
    try await database.write { db in
      try Listing.insert { Listing.Draft(browser) }.execute(db)
      _ = try Listing.reconcile([], sourceID: sourceID, complete: true, now: now, makeID: UUID.init, in: db)
      #expect(try Listing.find(browser.id).fetchOne(db)?.status == .listed)
      let item = ExtractedListing(stableKey: "browser", title: "Browser", time: .performance(start), rung: .model)
      _ = try Listing.reconcile([item], sourceID: sourceID, complete: true, now: now, makeID: UUID.init, in: db)
      #expect(try Listing.find(browser.id).fetchOne(db)?.capturedBy == .mac)
      _ = try Listing.reconcile([], sourceID: sourceID, complete: true, now: now, makeID: UUID.init, in: db)
      #expect(try Listing.find(browser.id).fetchOne(db)?.status == .missing)
    }
  }

  @Test func feedIdentityKeepsDecisionsAndMergesOnlyUnambiguousTwins() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let prefix = sourceID.uuidString + ":"
    let hash = prefix + String(repeating: "a", count: 64)
    let url = prefix + "https://example.com/show"
    let start = Date(timeIntervalSince1970: 1_900_000_000)
    let browser = Listing(id: UUID(), sourceID: sourceID, stableKey: hash, title: "  The Show ",
      startsAt: start, rung: .model, capturedBy: .browser)
    let keyed = Listing(id: UUID(), sourceID: sourceID, stableKey: url, title: "The Show",
      startsAt: start, rung: .adapter, capturedBy: .mac)
    let item = ExtractedListing(stableKey: url, title: "the show", time: .performance(start), rung: .adapter)
    try await database.write { db in
      try Listing.insert { Listing.Draft(browser) }.execute(db)
      let kept = Reaction(id: UUID(), listingID: browser.id, kind: .cleared, updatedAt: start)
      try Reaction.insert { Reaction.Draft(kept) }.execute(db)
      let first = try Listing.reconcile([item], sourceID: sourceID, complete: true, now: .now, makeID: UUID.init, in: db)
      #expect(first.new == 0)
      #expect(try Listing.where { $0.sourceID.eq(sourceID) }.fetchCount(db) == 1)
      #expect(try Listing.find(browser.id).fetchOne(db)?.stableKey == hash)
      #expect(try Reaction.find(kept.id).fetchOne(db)?.listingID == browser.id)
      try Listing.insert { Listing.Draft(keyed) }.execute(db)
      let later = Reaction(id: UUID(), listingID: keyed.id, kind: .kept, updatedAt: start.addingTimeInterval(1))
      try Reaction.insert { Reaction.Draft(later) }.execute(db)
      _ = try Listing.reconcile([item], sourceID: sourceID, complete: true, now: .now, makeID: UUID.init, in: db)
      #expect(try Listing.where { $0.sourceID.eq(sourceID) }.fetchCount(db) == 1)
      #expect(try Reaction.find(later.id).fetchOne(db)?.listingID == keyed.id)
      #expect(try Reaction.find(kept.id).fetchOne(db) == nil)
    }
  }

  @Test func distinctURLsAndAmbiguousTitlesNeverJoin() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let prefix = sourceID.uuidString + ":"
    let start = Date(timeIntervalSince1970: 1_900_000_000)
    try await database.write { db in
      let keys = ["https://example.com/one", "https://example.com/two"]
      for key in keys {
        let row = Listing(id: UUID(), sourceID: sourceID, stableKey: prefix + key, title: "Show",
          startsAt: start, rung: .adapter, capturedBy: .mac)
        try Listing.insert { Listing.Draft(row) }.execute(db)
      }
      let items = [
        ExtractedListing(stableKey: prefix + String(repeating: "a", count: 64), title: "Show", time: .performance(start), rung: .model),
        ExtractedListing(stableKey: prefix + "https://example.com/three", title: "Show",
          time: .performance(start.addingTimeInterval(60)), rung: .adapter)
      ]
      let counts = try Listing.reconcile(items, sourceID: sourceID, complete: false, now: .now, makeID: UUID.init, in: db)
      #expect(counts.new == 2)
      #expect(try Listing.where { $0.sourceID.eq(sourceID) }.fetchCount(db) == 4)
    }
  }

  @Test func twoURLsWithOneTitleAndStartStayTwoShows() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let prefix = sourceID.uuidString + ":"
    let start = Date(timeIntervalSince1970: 1_900_000_000)
    let row = Listing(id: UUID(), sourceID: sourceID, stableKey: prefix + "https://example.com/room-a",
      title: "Show", startsAt: start, rung: .adapter, capturedBy: .mac)
    try await database.write { db in
      try Listing.insert { Listing.Draft(row) }.execute(db)
      let item = ExtractedListing(stableKey: prefix + "https://example.com/room-b", title: "Show",
        time: .performance(start), rung: .adapter)
      let counts = try Listing.reconcile([item], sourceID: sourceID, complete: false, now: .now, makeID: UUID.init, in: db)
      #expect(counts.new == 1)
      #expect(try Listing.where { $0.sourceID.eq(sourceID) }.fetchCount(db) == 2)
    }
  }

  @Test func aCaptureWithoutLinksKeepsTheFeedsLinks() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let prefix = sourceID.uuidString + ":"
    let hash = prefix + String(repeating: "a", count: 64)
    let start = Date(timeIntervalSince1970: 1_900_000_000)
    let onSale = Date(timeIntervalSince1970: 1_890_000_000)
    let link = "https://example.com/tickets"
    let row = Listing(id: UUID(), sourceID: sourceID, stableKey: hash, title: "Show",
      startsAt: start, status: .missing, rung: .model, capturedBy: .browser)
    try await database.write { db in
      try Listing.insert { Listing.Draft(row) }.execute(db)
      let fed = ExtractedListing(stableKey: prefix + "1706806", title: "Show", time: .performance(start),
        eventURL: URL(string: link), ticketURL: URL(string: link), onSaleDate: onSale, rung: .adapter)
      _ = try Listing.reconcile([fed], sourceID: sourceID, complete: true, now: .now, makeID: UUID.init, in: db)
      #expect(try Listing.find(row.id).fetchOne(db)?.status == .listed)
      let captured = ExtractedListing(stableKey: hash, title: "Show", time: .performance(start), rung: .model)
      let counts = try Listing.reconcile([captured], sourceID: sourceID, capturedBy: .browser, complete: false,
        now: .now, makeID: UUID.init, in: db)
      #expect(counts.written == 0)
      let stored = try Listing.find(row.id).fetchOne(db)
      #expect(stored?.eventURL == link)
      #expect(stored?.ticketURL == link)
      #expect(stored?.onSaleAt == onSale)
      #expect(stored?.capturedBy == .mac)
    }
  }

  @Test func fallbackNeverStealsAnExactKeyOrChangesAStoredURL() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let prefix = sourceID.uuidString + ":"
    let start = Date(timeIntervalSince1970: 1_900_000_000)
    let keyed = Listing(id: UUID(), sourceID: sourceID, stableKey: prefix + "https://example.com/a",
      title: "Show", startsAt: start, rung: .adapter, capturedBy: .mac)
    let hash = prefix + String(repeating: "a", count: 64)
    try await database.write { db in
      try Listing.insert { Listing.Draft(keyed) }.execute(db)
      let moved = ExtractedListing(stableKey: keyed.stableKey, title: "Show",
        time: .performance(start.addingTimeInterval(3600)), rung: .adapter)
      let other = ExtractedListing(stableKey: hash, title: "Show", time: .performance(start), rung: .model)
      let counts = try Listing.reconcile([other, moved], sourceID: sourceID, complete: false,
        now: .now, makeID: UUID.init, in: db)
      #expect(counts.new == 1)
      #expect(try Listing.find(keyed.id).fetchOne(db)?.startsAt == start.addingTimeInterval(3600))
    }
  }

  @Test func hashWithStoredURLDoesNotJoinAnotherURL() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let prefix = sourceID.uuidString + ":"
    let start = Date(timeIntervalSince1970: 1_900_000_000)
    let row = Listing(id: UUID(), sourceID: sourceID, stableKey: prefix + String(repeating: "a", count: 64),
      title: "Show", eventURL: "https://example.com/a", startsAt: start, rung: .model, capturedBy: .mac)
    try await database.write { db in
      try Listing.insert { Listing.Draft(row) }.execute(db)
      let item = ExtractedListing(stableKey: prefix + "https://example.com/b", title: "Show",
        time: .performance(start), rung: .adapter)
      let counts = try Listing.reconcile([item], sourceID: sourceID, complete: false, now: .now, makeID: UUID.init, in: db)
      #expect(counts.new == 1)
      #expect(try Listing.find(row.id).fetchOne(db)?.eventURL == "https://example.com/a")
    }
  }

  @Test func differentStartDoesNotJoinHash() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let prefix = sourceID.uuidString + ":"
    let start = Date(timeIntervalSince1970: 1_900_000_000)
    let row = Listing(id: UUID(), sourceID: sourceID, stableKey: prefix + String(repeating: "a", count: 64),
      title: "Show", startsAt: start, rung: .model, capturedBy: .browser)
    try await database.write { db in
      try Listing.insert { Listing.Draft(row) }.execute(db)
      let item = ExtractedListing(stableKey: prefix + "https://example.com/a", title: "Show",
        time: .performance(start.addingTimeInterval(60)), rung: .adapter)
      #expect(try Listing.reconcile([item], sourceID: sourceID, complete: false,
        now: .now, makeID: UUID.init, in: db).new == 1)
    }
  }

  @Test func twoExtractedCandidatesDoNotTakeOneBrowserRow() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let prefix = sourceID.uuidString + ":"
    let start = Date(timeIntervalSince1970: 1_900_000_000)
    let row = Listing(id: UUID(), sourceID: sourceID, stableKey: prefix + String(repeating: "a", count: 64),
      title: "Show", startsAt: start, rung: .model, capturedBy: .browser)
    try await database.write { db in
      try Listing.insert { Listing.Draft(row) }.execute(db)
      let items = ["a", "b"].map {
        ExtractedListing(stableKey: prefix + "https://example.com/" + $0, title: "Show", time: .performance(start), rung: .adapter)
      }
      #expect(try Listing.reconcile(items, sourceID: sourceID, complete: false,
        now: .now, makeID: UUID.init, in: db).new == 2)
    }
  }

  @Test func canonicalURLSpellingPreservesHashRow() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let start = Date(timeIntervalSince1970: 1_900_000_000)
    let prefix = sourceID.uuidString + ":"
    let row = Listing(id: UUID(), sourceID: sourceID, stableKey: prefix + String(repeating: "a", count: 64),
      title: "Show", eventURL: "https://example.com/show/", startsAt: start, rung: .adapter, capturedBy: .mac)
    try await database.write { db in
      try Listing.insert { Listing.Draft(row) }.execute(db)
      let item = ExtractedListing(stableKey: prefix + "https://example.com/show", title: "Show",
        time: .performance(start), eventURL: URL(string: "https://example.com/show"), rung: .adapter)
      let counts = try Listing.reconcile([item], sourceID: sourceID, complete: true, now: .now, makeID: UUID.init, in: db)
      #expect(counts.new == 0)
      #expect(try Listing.find(row.id).fetchOne(db) != nil)
    }
  }

  @Test func differentURLFragmentsDoNotJoin() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let start = Date(timeIntervalSince1970: 1_900_000_000)
    let prefix = sourceID.uuidString + ":"
    let row = Listing(id: UUID(), sourceID: sourceID, stableKey: prefix + String(repeating: "a", count: 64),
      title: "Show", eventURL: "https://example.com/shows#/room-a", startsAt: start, rung: .model, capturedBy: .mac)
    try await database.write { db in
      try Listing.insert { Listing.Draft(row) }.execute(db)
      let item = ExtractedListing(stableKey: prefix + "https://example.com/shows", title: "Show",
        time: .performance(start), eventURL: URL(string: "https://example.com/shows#/room-b"), rung: .adapter)
      let counts = try Listing.reconcile([item], sourceID: sourceID, complete: false, now: .now, makeID: UUID.init, in: db)
      #expect(counts.new == 1)
      #expect(try Listing.find(row.id).fetchOne(db)?.eventURL == row.eventURL)
    }
  }

  @Test func sameEventFragmentMatchesDespiteStrippedStableKey() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let start = Date(timeIntervalSince1970: 1_900_000_000)
    let prefix = sourceID.uuidString + ":"
    let row = Listing(id: UUID(), sourceID: sourceID, stableKey: prefix + String(repeating: "a", count: 64),
      title: "Show", eventURL: "https://example.com/shows#/room-b", startsAt: start, rung: .model, capturedBy: .mac)
    try await database.write { db in
      try Listing.insert { Listing.Draft(row) }.execute(db)
      let item = ExtractedListing(stableKey: prefix + "https://example.com/shows", title: "Show",
        time: .performance(start), eventURL: URL(string: "https://example.com/shows#/room-b"), rung: .adapter)
      let counts = try Listing.reconcile([item], sourceID: sourceID, complete: false, now: .now, makeID: UUID.init, in: db)
      #expect(counts.new == 0)
      #expect(try Listing.find(row.id).fetchOne(db) != nil)
    }
  }

  @Test func encodedFragmentSeparatorsRemainDistinct() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let start = Date(timeIntervalSince1970: 1_900_000_000)
    let prefix = sourceID.uuidString + ":"
    let row = Listing(id: UUID(), sourceID: sourceID, stableKey: prefix + String(repeating: "a", count: 64),
      title: "Show", eventURL: "https://example.com/shows#/rooms/a%2Fb", startsAt: start, rung: .model, capturedBy: .mac)
    try await database.write { db in
      try Listing.insert { Listing.Draft(row) }.execute(db)
      let item = ExtractedListing(stableKey: prefix + "https://example.com/shows", title: "Show",
        time: .performance(start), eventURL: URL(string: "https://example.com/shows#/rooms/a/b"), rung: .adapter)
      let counts = try Listing.reconcile([item], sourceID: sourceID, complete: false, now: .now, makeID: UUID.init, in: db)
      #expect(counts.new == 1)
      #expect(try Listing.find(row.id).fetchOne(db)?.eventURL == row.eventURL)
    }
  }

  @Test func equivalentPercentEscapesMatch() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let start = Date(timeIntervalSince1970: 1_900_000_000)
    let prefix = sourceID.uuidString + ":"
    let row = Listing(id: UUID(), sourceID: sourceID, stableKey: prefix + String(repeating: "a", count: 64),
      title: "Show", eventURL: "https://example.com/shows#/rooms/a%2Fb", startsAt: start, rung: .model, capturedBy: .mac)
    try await database.write { db in
      try Listing.insert { Listing.Draft(row) }.execute(db)
      let item = ExtractedListing(stableKey: prefix + "https://example.com/shows", title: "Show",
        time: .performance(start), eventURL: URL(string: "https://example.com/shows#/rooms/a%2fb"), rung: .adapter)
      let counts = try Listing.reconcile([item], sourceID: sourceID, complete: false, now: .now, makeID: UUID.init, in: db)
      #expect(counts.new == 0)
      #expect(try Listing.find(row.id).fetchOne(db) != nil)
    }
  }

  @Test func dateOnlyReconciliationPreservesKnownTimeOnSameDay() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let day = Date(timeIntervalSince1970: 1_799_294_400)
    let start = ExtractedListing.Time.startOfNewYorkDay(day)
    let timed = start.addingTimeInterval(19.5 * 3600)
    let key = sourceID.uuidString + ":https://example.com/show"
    let row = Listing(id: UUID(), sourceID: sourceID, stableKey: key, title: "Show", startsAt: timed,
      rung: .adapter, capturedBy: .mac)
    try await database.write { db in
      try Listing.insert { Listing.Draft(row) }.execute(db)
      let item = ExtractedListing(stableKey: key, title: "Show", time: .day(start), rung: .model)
      _ = try Listing.reconcile([item], sourceID: sourceID, complete: false, now: start, makeID: UUID.init, in: db)
      let preserved = try #require(try Listing.find(row.id).fetchOne(db))
      #expect(preserved.startsAt == timed)
      #expect(preserved.rung == .adapter)
      var moved = item
      moved.time = .day(ExtractedListing.Time.endOfNewYorkDay(start))
      _ = try Listing.reconcile([moved], sourceID: sourceID, complete: false, now: start, makeID: UUID.init, in: db)
      let updated = try #require(try Listing.find(row.id).fetchOne(db))
      #expect(updated.time == moved.time)
      var filled = moved
      filled.time = .performance(ExtractedListing.Time.endOfNewYorkDay(start).addingTimeInterval(20 * 3600))
      _ = try Listing.reconcile([filled], sourceID: sourceID, complete: false, now: start, makeID: UUID.init, in: db)
      let timedRow = try #require(try Listing.find(row.id).fetchOne(db))
      #expect(timedRow.time == filled.time)
      #expect(timedRow.rung == .model)
    }
  }

  @Test func showsOnTheirLastDayAreNotMarkedMissing() async throws {
    let sourceID = UUID()
    try await createSource(id: sourceID)
    let day = ExtractedListing.Time.startOfNewYorkDay(Date(timeIntervalSince1970: 1_799_294_400))
    let untimed = try makeListing(sourceID: sourceID, key: "untimed", title: "Untimed", date: day)
    let run = Listing(id: UUID(), sourceID: sourceID, stableKey: "run", title: "Run",
      startsAt: day.addingTimeInterval(-7 * 86_400), closesAt: day, rung: .adapter, capturedBy: .mac)
    try await database.write { db in
      try Listing.insert { Listing.Draft(untimed); Listing.Draft(run) }.execute(db)
      let counts = try Listing.reconcile([extracted("other", title: "Other")], sourceID: sourceID,
        complete: true, now: day.addingTimeInterval(12 * 3600), makeID: UUID.init, in: db)
      #expect(counts.markedMissing == 0)
      #expect(try Listing.find(untimed.id).fetchOne(db)?.status == .listed)
      #expect(try Listing.find(run.id).fetchOne(db)?.status == .listed)
    }
  }

  private func makeListing(
    sourceID: UUID, key: String, title: String, date: Date = Date(timeIntervalSince1970: 1_900_000_000),
    rung: ExtractionRung = .adapter, firstSeenAt: Date = Date(timeIntervalSince1970: 1_700_000_000)
  ) throws -> Listing {
    Listing(id: UUID(), sourceID: sourceID, stableKey: key, title: title, startsAt: date,
      rung: rung, capturedBy: .mac, firstSeenAt: firstSeenAt)
  }

  private func copy(_ source: Source, to householdID: UUID) -> Source {
    Source(
      id: UUID(), householdID: householdID, registryID: source.registryID, name: source.name,
      type: source.type, priority: source.priority, area: source.area, mode: source.mode,
      method: source.method, adapter: source.adapter, adapterVenue: source.adapterVenue,
      listingURL: source.listingURL, startPageURL: source.startPageURL, feedURL: source.feedURL,
      flaggedAt: source.flaggedAt, flagNote: source.flagNote, registeredHosts: source.registeredHosts,
      excludedHosts: source.excludedHosts, cadence: source.cadence, lastCheckedAt: source.lastCheckedAt,
      lastCheckOutcome: source.lastCheckOutcome, lastListingCount: source.lastListingCount,
      consecutiveFailures: source.consecutiveFailures, pagination: source.pagination,
      retiredAt: source.retiredAt, lastContentHash: source.lastContentHash,
      lastCheckNote: source.lastCheckNote, createdAt: source.createdAt
    )
  }

  private func createSource(id: UUID) async throws {
    try await database.write { db in
      let household = try Household.ensureDefault(in: db, sharing: { _ in .private })
      let source = Source(id: id, householdID: household.id, registryID: id.uuidString, name: "Test source",
        type: "venue", priority: "core", area: "NYC", mode: .automated, method: "structured_html",
        listingURL: "https://example.com/events", registeredHosts: "[\"example.com\"]", cadence: "weekly")
      try Source.insert { Source.Draft(source) }.execute(db)
    }
  }

  private func extracted(_ key: String, title: String, rung: ExtractedListing.Rung = .adapter) -> ExtractedListing {
    ExtractedListing(stableKey: key, title: title, time: .performance(Date(timeIntervalSince1970: 1_900_000_000)), rung: rung)
  }

  @Test func sourceFixesMigrationAddsNullableFieldsToAV2Database() async throws {
    let legacyDatabase = try SQLiteData.defaultDatabase(configuration: Configuration())
    let migrator = BrightLightsDatabaseMigrations.makeMigrator()
    try migrator.migrate(legacyDatabase, upTo: "Add source checking state v2")
    try await legacyDatabase.write { db in
      try db.execute(sql: """
        INSERT INTO households (id, name, createdAt)
        VALUES ('household', 'Household', '2001-01-01T00:00:00.000Z');
        INSERT INTO sources (
          id, householdID, registryID, name, type, priority, area, mode, method, listingURL,
          registeredHosts, excludedHosts, cadence, lastCheckOutcome, consecutiveFailures, createdAt
        ) VALUES (
          'source', 'household', 'legacy', 'Legacy source', 'venue', 'core', 'NYC', 'manual', 'manual',
          'https://example.com/events', '["example.com"]', '[]', 'weekly', 'never', 0,
          '2001-01-01T00:00:00.000Z'
        );
        """)
    }
    try migrator.migrate(legacyDatabase)
    try await legacyDatabase.write { db in
      try db.execute(sql: """
        CREATE TEMP TABLE migration_assertion (value INTEGER CHECK (value = 1));
        INSERT INTO migration_assertion
        SELECT count(*) = 1 AND sum(startPageURL IS NULL AND flaggedAt IS NULL AND flagNote IS NULL) = 1
        FROM sources WHERE id = 'source';
        INSERT INTO migration_assertion
        SELECT count(*) = 1 AND registryVersion IS NULL FROM households WHERE id = 'household';
        """)
    }
  }

  @Test func capturePagesMigrationAddsNullableColumnToV18Sources() async throws {
    let legacyDatabase = try SQLiteData.defaultDatabase(configuration: Configuration())
    let migrator = BrightLightsDatabaseMigrations.makeMigrator()
    let sourceID = UUID()
    let householdID = UUID()
    try migrator.migrate(legacyDatabase, upTo: "Add place lenses v18")
    try await legacyDatabase.write { db in
      try db.execute(sql: """
        INSERT INTO households (id, name, createdAt)
        VALUES ('\(householdID.uuidString)', 'Household', '2026-12-01 00:00:00');
        INSERT INTO sources (
          id, householdID, registryID, name, type, priority, area, mode, method, listingURL,
          registeredHosts, excludedHosts, cadence, lastCheckOutcome, consecutiveFailures, createdAt
        ) VALUES (
          '\(sourceID.uuidString)', '\(householdID.uuidString)', 'legacy', 'Legacy source', 'venue', 'core', 'NYC', 'manual', 'manual',
          'https://example.com/events', '[]', '[]', 'weekly', 'never', 0, '2026-12-01 00:00:00'
        );
        """)
    }
    try migrator.migrate(legacyDatabase)
    let migrated = try await legacyDatabase.read { db in
      try Source.fetchAll(db)
    }
    #expect(migrated.count == 1)
    #expect(migrated.first?.capturePages == nil)
    #expect(migrated.first?.capturePageList == [])
    try await legacyDatabase.read { db in
      let columns = Set(try db.columns(in: "sources").map(\.name))
      #expect(columns.contains("capturePages"))
    }
  }

  @Test func listingEventURLMigrationKeepsV16ListingsReadable() async throws {
    let legacyDatabase = try SQLiteData.defaultDatabase(configuration: Configuration())
    let migrator = BrightLightsDatabaseMigrations.makeMigrator()
    try migrator.migrate(legacyDatabase, upTo: "Add place dossier v16")
    let householdID = UUID()
    let sourceID = UUID()
    let listingID = UUID()
    try await legacyDatabase.write { db in
      try db.execute(sql: """
        INSERT INTO households (id, name, createdAt)
        VALUES ('\(householdID.uuidString)', 'Invented household', '2026-12-01 00:00:00');
        INSERT INTO sources (
          id, householdID, registryID, name, type, priority, area, mode, method, listingURL,
          registeredHosts, excludedHosts, cadence, lastCheckOutcome, consecutiveFailures, createdAt
        ) VALUES (
          '\(sourceID.uuidString)', '\(householdID.uuidString)', 'invented-v16-source', 'Invented venue',
          'venue', 'core', 'NYC', 'manual', 'fixture', 'https://venue.example/calendar',
          '[]', '[]', 'weekly', 'never', 0, '2026-12-01 00:00:00'
        );
        INSERT INTO listings (
          id, sourceID, stableKey, title, performers, room, ticketURL, onSaleAt,
          startsAt, closesAt, status, rung, capturedBy, firstSeenAt, updatedAt
        ) VALUES (
          '\(listingID.uuidString)', '\(sourceID.uuidString)', 'invented-event', 'Invented show', '[]', NULL, NULL, NULL,
          '2027-02-01 00:00:00', NULL, 'listed', 'adapter', 'mac',
          '2026-12-01 00:00:00', '2026-12-01 00:00:00'
        )
        """)
    }
    try migrator.migrate(legacyDatabase)
    let migrated = try await legacyDatabase.read { db in
      try Listing.where { $0.stableKey.eq("invented-event") }.fetchOne(db)
    }
    #expect(migrated?.title == "Invented show")
    #expect(migrated?.eventURL == nil)
    let applied = try await legacyDatabase.read { db in try migrator.appliedIdentifiers(db) }
    #expect(applied.contains("Add listing event URL v17"))
  }

  private func registryData(id: String, name: String, listingURL: String, version: String = "1.10") -> Data {
    let registry: [String: Any] = ["registry_version": version, "sources": [[
      "id": id, "name": name, "source_type": "venue", "area": "NYC", "priority": "core",
      "listing_url": listingURL, "registered_hosts": ["thetownhall.org"], "mode": "manual",
      "method": "manual", "cadence": "weekly"
    ]]]
    return try! JSONSerialization.data(withJSONObject: registry)
  }
}

@Test func bundledVenueLocations() throws {
  let bell = try #require(Source.venueLocation(for: "bell-house"))
  #expect(bell.address == "149 Seventh St")
  #expect(Source.venueLocation(for: "donyc") == nil)
  let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Sources/BrightLightsSchema/Resources/registry.json")
  let data = try Data(contentsOf: path)
  let registry = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
  let sources = try #require(registry["sources"] as? [[String: Any]])
  for source in sources {
    guard let location = source["location"] as? [String: Any] else { continue }
    let address = try #require(location["address"] as? String)
    let lat = try #require(location["latitude"] as? Double)
    let lon = try #require(location["longitude"] as? Double)
    #expect(!address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    #expect((40.555...40.905).contains(lat))
    #expect((-74.135 ... -73.785).contains(lon))
  }
}
