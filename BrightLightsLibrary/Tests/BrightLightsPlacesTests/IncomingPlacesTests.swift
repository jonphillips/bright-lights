import BrightLightsExtraction
@testable import BrightLightsPlaces
import BrightLightsSchema
import Clocks
import Dependencies
import Foundation
import MapPlacesKit
import Testing

@Suite
@MainActor
struct IncomingPlacesTests {
  @Test func reimportSearchesOnlyUnmatchedRowsAndSkipsSearchForAnUnchangedList() async throws {
    let householdID = UUID()
    let place = Place(id: UUID(), householdID: householdID, name: "Known Cafe", latitude: 40.7, longitude: -73.9)
    let listID = UUID()
    let savedEntry = PlaceListEntry(id: UUID(), listID: listID, placeID: place.id, rank: 1,
      nameAsListed: "Known Cafe", firstSeenOn: .now, createdAt: .now, updatedAt: .now)
    let known = ExtractedListEntry(rank: 1, name: "Known Cafe")
    let new = ExtractedListEntry(rank: 2, name: "New Cafe")
    let matcher = ListMatching()
    let recorder = SearchRecorder()
    let result = try await matcher.matchReimport([known, new], savedEntries: [savedEntry], places: [place]) { entries in
      await recorder.record(entries)
      return ListMatchingResult(matches: entries.map { _ in .notFound }, throttleRetries: 0)
    }
    #expect(await recorder.entries.map(\.name) == ["New Cafe"])
    #expect(result.matches.count == 2)
    #expect(result.matches[0] == .matched(MapPlace(id: place.id, name: place.name, latitude: place.latitude,
      longitude: place.longitude, pointOfInterestCategory: place.kind.rawValue, mapItemIdentifier: nil)))

    let unchangedRecorder = SearchRecorder()
    _ = try await matcher.matchReimport([known], savedEntries: [savedEntry], places: [place]) { entries in
      await unchangedRecorder.record(entries)
      return ListMatchingResult(matches: [], throttleRetries: 0)
    }
    #expect(await unchangedRecorder.entries.isEmpty)
  }

  @Test func redditThreadIdentityNormalizesAliasesAndSlugs() {
    #expect(PlaceListPageIdentity.canonical("https://old.reddit.com/r/FoodNYC/comments/ABC123/slug/?utm=x")
      == "https://www.reddit.com/r/foodnyc/comments/abc123")
    #expect(PlaceListPageIdentity.canonical("https://www.reddit.com/r/foodnyc/comments/abc123")
      == "https://www.reddit.com/r/foodnyc/comments/abc123")
    #expect(PlaceListPageIdentity.canonical("https://example.com/places/list/?edition=2#top")
      == "https://example.com/places/list")
  }
  @Test func unchangedListNeedsNoReviewAndUsesUpdateAction() {
    let householdID = UUID()
    let listID = UUID()
    let placeID = UUID()
    let now = Date(timeIntervalSince1970: 10)
    let place = Place(id: placeID, householdID: householdID, name: "Cafe", latitude: 40.7, longitude: -73.9,
      mapItemIdentifier: "cafe-id", standing: .toTry(.someday))
    let list = PlaceList(id: listID, householdID: householdID, title: "Sample", publisher: "Publisher",
      pageURL: "https://example.com/list", importedAt: now, createdAt: now, updatedAt: now)
    let entry = PlaceListEntry(id: PlaceListEntry.id(listID: listID, placeID: placeID), listID: listID,
      placeID: placeID, rank: 1, nameAsListed: "Café", firstSeenOn: now, createdAt: now, updatedAt: now)
    let extracted = ListExtractionResult(entries: [ExtractedListEntry(rank: 1, name: "Cafe")], rung: .itemList)
    let model = ListImportModel(extraction: extracted,
      matching: ListMatchingResult(matches: [.notFound], throttleRetries: 0), pageURL: "https://EXAMPLE.com/list?edition=2")

    model.prepareReimport(lists: [list], entries: [entry], places: [place])

    #expect(model.rowsForReview.isEmpty)
    #expect(model.knownUpdateCount == 1)
    #expect(model.importButtonTitle == "Update")
    #expect(model.incoming.canImport)
  }

  @Test func importActionCountsOnlyRowsThatWillBeWritten() {
    let place = MapPlace(id: UUID(), name: "Known", latitude: 40.7, longitude: -73.9)
    let model = ListImportModel(
      extraction: ListExtractionResult(entries: [
        ExtractedListEntry(rank: 1, name: "Known"), ExtractedListEntry(rank: 2, name: "Unmatched")
      ], rung: .itemList),
      matching: ListMatchingResult(matches: [.matched(place), .notFound], throttleRetries: 0),
      pageURL: "https://example.com/list"
    )

    #expect(model.importButtonTitle == "Import 1")
    guard let unmatched = model.incoming.rows.last else { Issue.record("Expected the unmatched row"); return }
    model.skip(rowID: unmatched.id)
    #expect(model.importButtonTitle == "Import 1")
    #expect(model.incoming.canImport)
  }

  @Test func listPageIdentityAndRepeatedNamePairing() {
    #expect(PlaceListPageIdentity.canonical("https://EXAMPLE.com/places/list/?edition=2#top")
      == PlaceListPageIdentity.canonical("https://example.com/places/list"))
    let day = Date(timeIntervalSince1970: 10)
    let entries = [
      PlaceListEntry(id: UUID(), listID: UUID(), placeID: UUID(), rank: 9, nameAsListed: "Cafe", firstSeenOn: day, createdAt: day, updatedAt: day),
      PlaceListEntry(id: UUID(), listID: UUID(), placeID: UUID(), rank: 2, nameAsListed: "Café", firstSeenOn: day, createdAt: day, updatedAt: day)
    ]
    let incoming = [ExtractedListEntry(rank: 1, name: "Cafe"), ExtractedListEntry(rank: 8, name: "Cafe")]
    let matches = IncomingPlaces.existingEntries(for: incoming, among: entries)
    #expect(matches[0]?.rank == 2)
    #expect(matches[1]?.rank == 9)
  }

  @Test func captureListActionUsesCanonicalPageIdentity() {
    let list = PlaceList(id: UUID(), householdID: UUID(), title: "Sample", pageURL: "https://example.com/list",
      importedAt: .now, createdAt: .now, updatedAt: .now)

    #expect(CaptureListAction.action(for: nil, among: [list]) == .importList)
    #expect(CaptureListAction.action(for: URL(string: "https://example.com/new")!, among: [list]) == .importList)
    #expect(CaptureListAction.action(
      for: URL(string: "https://EXAMPLE.com/list/?edition=2#entry")!, among: [list]
    ) == .update(list))
  }

  @Test func importConfirmationNamesChangesAndOmitsZeroCounts() {
    let date = Date(timeIntervalSince1970: 1)
    let list = PlaceList(id: UUID(), householdID: UUID(), title: "The Best Restaurants", pageURL: "https://example.com",
      importedAt: date, createdAt: date, updatedAt: date)
    let update = PlaceListImportResult(list: list, photos: [], addedCount: 2, updatedCount: 18, leftCount: 1, ratedCount: 18)
    #expect(PlaceListImportConfirmation.message(for: update, isUpdate: true)
      == "Updated The Best Restaurants · 20 places · 2 new · 1 left · 18 rated")
    let unchanged = PlaceListImportResult(list: list, photos: [], updatedCount: 20)
    #expect(PlaceListImportConfirmation.message(for: unchanged, isUpdate: true) == "Updated The Best Restaurants · 20 places")
    let imported = PlaceListImportResult(list: list, photos: [], addedCount: 38)
    #expect(PlaceListImportConfirmation.message(for: imported, isUpdate: false) == "Imported The Best Restaurants · 38 places")
  }

  @Test func listPhotoPairingIncludesOnlyCurrentMatchedEntriesWithNonblankURLs() {
    let day = Date(timeIntervalSince1970: 10)
    let listID = UUID()
    let firstPlace = UUID()
    let formerPlace = UUID()
    let existing = [
      PlaceListEntry(id: UUID(), listID: listID, placeID: firstPlace, rank: 1, nameAsListed: "Cafe",
        firstSeenOn: day, createdAt: day, updatedAt: day),
      PlaceListEntry(id: UUID(), listID: listID, placeID: formerPlace, rank: 2, nameAsListed: "Former",
        firstSeenOn: day, leftOn: day, createdAt: day, updatedAt: day)
    ]
    let pairing = IncomingPlaces.listPhotos(for: [
      ExtractedListEntry(rank: 1, name: "Cafe", imageURL: " https://images.example/cafe.jpg "),
      ExtractedListEntry(rank: 2, name: "Former", imageURL: "https://images.example/former.jpg"),
      ExtractedListEntry(rank: 3, name: "Unmatched", imageURL: "https://images.example/new.jpg"),
      ExtractedListEntry(rank: 4, name: "No photo", imageURL: "  ")
    ], among: existing)

    #expect(pairing.photos == [PlaceListPhoto(placeID: firstPlace, imageURL: "https://images.example/cafe.jpg")])
    #expect(pairing.unpaired == 3)
  }

  @Test func duplicateMatchesNeedResolutionAndSkipCanBeUndone() {
    let place = MapPlace(id: UUID(), name: "Example", latitude: 40.7, longitude: -73.9, mapItemIdentifier: "same")
    var review = IncomingPlaces(origin: .list(pageURL: "https://example.com", title: nil, publisher: nil, updating: nil), rows: [
      IncomingPlaceRow(entry: ExtractedListEntry(rank: 14, name: "Example"), match: .matched(place, foundBy: nil)),
      IncomingPlaceRow(entry: ExtractedListEntry(rank: 21, name: "Example Two"), match: .matched(place, foundBy: nil))
    ])
    let rows = review.orderedRows
    #expect(rows.first?.entry.rank == 21)
    let loser = rows.first!
    #expect(review.duplicateRank(for: loser.id) == 14)
    #expect(!review.canImport)
    review.skip(rowID: loser.id)
    #expect(review.canImport)
    review.undoSkip(rowID: loser.id)
    #expect(!review.canImport)
  }

  @Test func existingRowWinsDuplicatePlaceEvenWhenANewRowHasBetterRank() {
    let place = MapPlace(id: UUID(), name: "Example", latitude: 40.7, longitude: -73.9, mapItemIdentifier: "same")
    let oldEntry = PlaceListEntry(id: UUID(), listID: UUID(), placeID: place.id, rank: 10,
      nameAsListed: "Example", firstSeenOn: .now, createdAt: .now, updatedAt: .now)
    let incoming = IncomingPlaces(origin: .list(pageURL: "https://example.com", title: nil,
      publisher: nil, updating: nil), rows: [
        IncomingPlaceRow(entry: ExtractedListEntry(rank: 1, name: "New spelling"), match: .matched(place, foundBy: nil)),
        IncomingPlaceRow(entry: ExtractedListEntry(rank: 10, name: "Example"), match: .matched(place, foundBy: nil),
          existingListEntry: oldEntry)
      ])
    let newRow = incoming.rows[0]
    let oldRow = incoming.rows[1]
    #expect(incoming.duplicateRank(for: newRow.id) == 10)
    #expect(incoming.duplicateRank(for: oldRow.id) == nil)
  }

  @Test func projectionOmitsMissingPlacesAndSortsFormerRowsByMostRecentDeparture() {
    let householdID = UUID()
    let listID = UUID()
    let today = Date(timeIntervalSince1970: 100)
    let older = Date(timeIntervalSince1970: 10)
    let newer = Date(timeIntervalSince1970: 20)
    let places = [
      Place(id: UUID(), householdID: householdID, name: "Tried", latitude: 1, longitude: 1, standing: .tried(.ourPlace)),
      Place(id: UUID(), householdID: householdID, name: "To try", latitude: 2, longitude: 2, standing: .toTry(.someday)),
      Place(id: UUID(), householdID: householdID, name: "Not for us", latitude: 3, longitude: 3, standing: .notForUs)
    ]
    func entry(_ place: Place, rank: Int, leftOn: Date? = nil) -> PlaceListEntry {
      PlaceListEntry(id: UUID(), listID: listID, placeID: place.id, rank: rank,
        nameAsListed: place.name, firstSeenOn: today, leftOn: leftOn, createdAt: today, updatedAt: today)
    }
    let entries = [entry(places[0], rank: 1), entry(places[1], rank: 2), entry(places[2], rank: 3),
      entry(places[0], rank: 4, leftOn: older), entry(places[1], rank: 5, leftOn: newer),
      PlaceListEntry(id: UUID(), listID: listID, placeID: UUID(), rank: 6, nameAsListed: "Missing",
        firstSeenOn: today, createdAt: today, updatedAt: today)]
    let projection = PlaceListProjection(entries: entries, places: places)
    #expect(projection.rows.count == 3)
    #expect(projection.notYetRows.map(\.place.name) == ["To try"])
    #expect(projection.score == PlaceListScore(been: 1, ourPlaces: 1, notForUs: 1, total: 3))
    #expect(projection.formerRows.map(\.leftOn) == [newer, older])
    #expect(projection.rows.map(\.pinGlyph) == [.rank(1), .rank(2), .rank(3)])
    #expect(projection.rows.map(\.pinStyle) == [.been, .notYet, .notForUs])
    #expect(projection.notYetRows.map(\.pinGlyph) == [.rank(2)])
  }

  @Test func unrankedPinUsesPlaceKindSymbolAndFormerEntriesHaveNoPin() {
    let place = Place(id: UUID(), householdID: UUID(), name: "Cafe", latitude: 1, longitude: 1, kind: .coffee)
    let listID = UUID()
    let current = PlaceListEntry(id: UUID(), listID: listID, placeID: place.id, rank: nil, nameAsListed: place.name,
      firstSeenOn: .now, createdAt: .now, updatedAt: .now)
    let former = PlaceListEntry(id: UUID(), listID: listID, placeID: place.id, rank: 2, nameAsListed: "Old cafe",
      firstSeenOn: .now, leftOn: .now, createdAt: .now, updatedAt: .now)

    let projection = PlaceListProjection(entries: [former, current], places: [place])

    #expect(projection.rows.map(\.pinGlyph) == [.symbol(PlaceKind.coffee.symbol)])
    #expect(projection.formerRows.map(\.id) == [former.id])
  }

  @Test func crowdPinShowsTheListsCountTextAboveOne() {
    let places = (0..<2).map { Place(id: UUID(), householdID: UUID(), name: "Cafe \($0)", latitude: 1, longitude: 1, kind: .coffee) }
    let listID = UUID()
    let entries = zip(places, [6, 1]).map { place, mentions in
      PlaceListEntry(id: UUID(), listID: listID, placeID: place.id, rank: nil, nameAsListed: place.name,
        firstSeenOn: .now, createdAt: .now, updatedAt: .now, mentions: mentions)
    }

    #expect(PlaceListProjection(entries: entries, places: places, coverage: .partial).rows.map(\.pinGlyph)
      == [.count("6+"), .symbol(PlaceKind.coffee.symbol)])
    #expect(PlaceListProjection(entries: entries, places: places, coverage: .whole).rows.map(\.pinGlyph)
      == [.count("6×"), .symbol(PlaceKind.coffee.symbol)])
    let partial = PlaceList(id: UUID(), householdID: UUID(), title: "Thread", publisher: "r/food", shortName: "Thread",
      pageURL: "https://reddit.com/thread", importedAt: .now, createdAt: .now, updatedAt: .now, coverage: .partial)
    let whole = PlaceList(id: UUID(), householdID: UUID(), title: "Thread", publisher: "r/food", shortName: "Thread",
      pageURL: "https://reddit.com/thread", importedAt: .now, createdAt: .now, updatedAt: .now, coverage: .whole)
    #expect(PlaceListMembership(list: partial, rank: nil, mentions: 1).badgeText == "Thread")
    #expect(PlaceListMembership(list: partial, rank: nil, mentions: 6).badgeText == "Thread · 6+")
    #expect(PlaceListMembership(list: whole, rank: nil, mentions: 6).badgeText == "Thread · 6×")
    #expect(PlaceListMembership(list: whole, rank: nil, mentions: 1).badgeText == "Thread")
  }

  @Test func crowdRowsOrderByMentionsThenNameWhileRankedRowsKeepRank() {
    let placeNames = ["Zebra", "Beta", "Alpha"]
    let places = placeNames.map { Place(id: UUID(), householdID: UUID(), name: $0, latitude: 1, longitude: 1) }
    let crowdEntries = [
      PlaceListEntry(id: UUID(), listID: UUID(), placeID: places[0].id, rank: nil, nameAsListed: "Zebra",
        firstSeenOn: .now, createdAt: .now, updatedAt: .now, mentions: 6),
      PlaceListEntry(id: UUID(), listID: UUID(), placeID: places[1].id, rank: nil, nameAsListed: "Beta",
        firstSeenOn: .now, createdAt: .now, updatedAt: .now, mentions: 6),
      PlaceListEntry(id: UUID(), listID: UUID(), placeID: places[2].id, rank: nil, nameAsListed: "Alpha",
        firstSeenOn: .now, createdAt: .now, updatedAt: .now, mentions: 3)
    ]
    #expect(PlaceListProjection(entries: crowdEntries, places: places, coverage: .whole).rows.map(\.entry.nameAsListed)
      == ["Beta", "Zebra", "Alpha"])

    let rankedEntries = [
      PlaceListEntry(id: UUID(), listID: UUID(), placeID: places[0].id, rank: 3, nameAsListed: "Zebra",
        firstSeenOn: .now, createdAt: .now, updatedAt: .now),
      PlaceListEntry(id: UUID(), listID: UUID(), placeID: places[2].id, rank: 1, nameAsListed: "Alpha",
        firstSeenOn: .now, createdAt: .now, updatedAt: .now)
    ]
    #expect(PlaceListProjection(entries: rankedEntries, places: places).rows.map(\.entry.rank) == [1, 3])
  }

  @Test func triedStandingStartsBeenOnWhileOtherStandingsDoNot() {
    let listID = UUID()
    let now = Date.now
    let places = [
      Place(id: UUID(), householdID: UUID(), name: "To try", latitude: 1, longitude: 1, standing: .toTry(.someday)),
      Place(id: UUID(), householdID: UUID(), name: "Tried", latitude: 2, longitude: 2, standing: .tried(nil)),
      Place(id: UUID(), householdID: UUID(), name: "Not for us", latitude: 3, longitude: 3, standing: .notForUs)
    ]
    var incoming = IncomingPlaces(origin: .list(pageURL: "https://example.com", title: nil,
      publisher: nil, updating: nil), rows: places.map { place in
        IncomingPlaceRow(entry: ExtractedListEntry(rank: nil, name: place.name),
          match: .matched(MapPlace(id: place.id, name: place.name, latitude: place.latitude, longitude: place.longitude), foundBy: nil))
      })
    for (index, place) in places.enumerated() {
      let entry = PlaceListEntry(id: UUID(), listID: listID, placeID: place.id, rank: nil,
        nameAsListed: place.name, firstSeenOn: now, createdAt: now, updatedAt: now)
      incoming.applyExisting(rowID: incoming.rows[index].id, entry: entry,
        place: MapPlace(id: place.id, name: place.name, latitude: place.latitude, longitude: place.longitude),
        standing: place.standing)
    }
    #expect(incoming.rows.map(\.been) == [false, true, false])
  }

  @Test func chatReviewDefaultsExistingLabelsAndTriedPlacesOnAndSupportsRemoval() throws {
    let place = MapPlace(id: UUID(), name: "Already ours", latitude: 40.7, longitude: -73.9)
    let existingLabelID = UUID()
    var incoming = IncomingPlaces(origin: .chat(title: "Chat picks", note: nil, fileURL: nil), rows: [
      IncomingPlaceRow(entry: ExtractedListEntry(name: "Already ours"), match: .matched(place, foundBy: nil),
        standing: .tried(nil), chatLabels: [
          IncomingChatLabel(facet: "Cuisine", name: "Sichuan", existingLabelID: existingLabelID, accepted: true),
          IncomingChatLabel(facet: "Cuisine", name: "Szechuan", existingLabelID: nil,
            closestLabelName: "Sichuan", accepted: false)
        ])
    ])
    let rowID = try #require(incoming.rows.first?.id)
    incoming.setStanding(rowID: rowID, .tried(nil))
    let row = try #require(incoming.rows.first)
    #expect(row.been)
    #expect(row.chatLabels.map(\.accepted) == [true, false])
    incoming.setChatLabel(rowID: row.id, labelID: "Cuisine|Sichuan", accepted: false)
    incoming.setChatLabel(rowID: row.id, labelID: "Cuisine|Szechuan", accepted: true)
    incoming.setAcceptsChatImage(rowID: row.id, false)
    #expect(incoming.rows.first?.chatLabels.map(\.accepted) == [false, true])
    #expect(incoming.rows.first?.acceptsChatImage == false)
  }

  @Test func chatMatchingRewritesMapResultToStoredPlaceAndStanding() async throws {
    let householdID = UUID()
    let stored = Place(id: UUID(), householdID: householdID, name: "Saved Cafe", latitude: 40.72,
      longitude: -73.95, address: "Saved address", mapItemIdentifier: "saved-cafe", standing: .notForUs)
    let mapResult = MapPlace(id: UUID(), name: "Saved Cafe", latitude: 40.721, longitude: -73.951,
      address: "Map address", mapItemIdentifier: "saved-cafe")
    let contract = try BLPlacesContract.decode(#"{"title":"Chat picks","places":[{"name":"Saved Cafe","why":"Invented reason"}]}"#)
    let search = MapPlaceSearchClient(search: { _, _ in [] }, searchPointsOfInterest: { _, _ in [mapResult] },
      complete: { _, _ in [] }, resolve: { _ in nil })
    let model = ListImportModel(chatContract: contract, fileURL: nil)
    await withDependencies {
      $0.mapPlaceSearch = search
      $0.continuousClock = ImmediateClock()
    } operation: {
      await model.prepareChatReview(facets: [], labels: [], assignments: [], places: [stored],
        householdID: householdID)
      await model.waitForBackgroundMatching()
      model.applyBackgroundMatches()
    }
    let row = try #require(model.incoming.rows.first)
    #expect(row.savedPlaceID == stored.id)
    #expect(row.matchedPlace?.id == stored.id)
    #expect(row.matchedPlace?.latitude == stored.latitude)
    #expect(row.matchedPlace?.address == stored.address)
    #expect(row.standing == .notForUs)
    #expect(!row.been)
  }

  @Test func pastesKeepTheirOwnMatchingEvenWhenGivenTheInboxMatcher() async throws {
    let firstContract = try BLPlacesContract.decode(#"{"title":"First","places":[{"name":"First Cafe","why":"Try it"}]}"#)
    let secondContract = try BLPlacesContract.decode(#"{"title":"Second","places":[{"name":"Second Cafe","why":"Try it"}]}"#)
    let first = ListImportModel(chatContract: firstContract, fileURL: nil)
    let second = ListImportModel(chatContract: secondContract, fileURL: nil)
    let inboxMatching = StagedPlaceMatching()
    let search = ControlledSearch()
    await withDependencies {
      $0.mapPlaceSearch = search.client
      $0.continuousClock = ImmediateClock()
    } operation: {
      await first.prepareChatReview(facets: [], labels: [], assignments: [], places: [],
        householdID: UUID(), matching: inboxMatching)
      await first.waitForBackgroundMatching()
      first.applyBackgroundMatches()
      await second.prepareChatReview(facets: [], labels: [], assignments: [], places: [],
        householdID: UUID(), matching: inboxMatching)
      await second.waitForBackgroundMatching()
      second.applyBackgroundMatches()
      #expect(first.incoming.rows.first?.matchedPlace?.name == "First Cafe")
      #expect(second.incoming.rows.first?.matchedPlace?.name == "Second Cafe")
      #expect(inboxMatching.progress.isEmpty)
      #expect(await search.queries == ["First Cafe", "Second Cafe"])
    }
  }

  @Test func closingPasteCancelsItsSearchAndLeavesTheRowSearching() async throws {
    let contract = try BLPlacesContract.decode(#"{"title":"Paste","places":[{"name":"Slow Cafe","why":"Try it"}]}"#)
    let model = ListImportModel(chatContract: contract, fileURL: nil)
    let search = ControlledSearch(blocking: ["Slow Cafe"])
    await withDependencies {
      $0.mapPlaceSearch = search.client
      $0.continuousClock = ImmediateClock()
    } operation: {
      await model.prepareChatReview(facets: [], labels: [], assignments: [], places: [], householdID: UUID())
      await search.waitForQuery("Slow Cafe")
      await model.cancelPasteMatching()
      await search.release("Slow Cafe")
      await model.waitForBackgroundMatching()
      model.applyBackgroundMatches()
      #expect(model.incoming.rows.first?.match == .searching)
      #expect(!model.incoming.canImport)
    }
  }

  @Test func reviewShowsProgressAndPreservesManualChoices() async throws {
    let contract = try BLPlacesContract.decode(#"{"title":"Inbox","places":[{"name":"First Cafe","why":"Try it"},{"name":"Manual Cafe","why":"Try it"},{"name":"Skip Cafe","why":"Try it"}]}"#)
    let fileURL = URL(fileURLWithPath: "/inbox/review.blplaces")
    let model = ListImportModel(chatContract: contract, fileURL: fileURL)
    let matching = StagedPlaceMatching()
    let search = ControlledSearch(blocking: ["Manual Cafe"])
    let manual = MapPlace(id: UUID(), name: "Chosen Cafe", latitude: 40.7, longitude: -73.9)
    #expect(model.incoming.rows.allSatisfy { $0.match == .searching })
    #expect(!model.incoming.canImport)
    await withDependencies {
      $0.mapPlaceSearch = search.client
      $0.continuousClock = ImmediateClock()
    } operation: {
      await model.prepareChatReview(facets: [], labels: [], assignments: [], places: [],
        householdID: UUID(), matching: matching)
      await search.waitForQuery("Manual Cafe")
      model.applyBackgroundMatches()
      #expect(model.incoming.rows[0].matchedPlace?.name == "First Cafe")
      #expect(model.incoming.rows[1].match == .searching)
      #expect(!model.incoming.canImport)
      model.resolve(rowID: model.incoming.rows[1].id, to: manual)
      model.skip(rowID: model.incoming.rows[2].id)
      await search.release("Manual Cafe")
      await model.waitForBackgroundMatching()
      model.applyBackgroundMatches()
      #expect(model.incoming.rows[1].matchedPlace?.id == manual.id)
      #expect(model.incoming.rows[2].match == .skipped)
      #expect(model.incoming.canImport)
    }
  }

  @Test func nameOnlyBadgeRequiresAnAddressAndUnrankedRowsSortLastByName() {
    let place = MapPlace(id: UUID(), name: "Cafe", latitude: 40.7, longitude: -73.9)
    let withAddress = IncomingPlaceRow(entry: ExtractedListEntry(rank: 2, name: "Cafe", address: "12 Main St"),
      match: .matched(place, foundBy: .name))
    let withoutAddress = IncomingPlaceRow(entry: ExtractedListEntry(rank: 2, name: "Cafe"),
      match: .matched(place, foundBy: .name))
    #expect(withAddress.wasMatchedByNameOnly)
    #expect(!withoutAddress.wasMatchedByNameOnly)

    let rows = IncomingPlaces(origin: .list(pageURL: "https://example.com", title: nil,
      publisher: nil, updating: nil), rows: [
        IncomingPlaceRow(entry: ExtractedListEntry(rank: nil, name: "Zed"), match: .matched(place, foundBy: nil)),
        IncomingPlaceRow(entry: ExtractedListEntry(rank: 8, name: "Ranked review"), match: .uncertain([place])),
        IncomingPlaceRow(entry: ExtractedListEntry(rank: nil, name: "Unranked review"), match: .notFound),
        IncomingPlaceRow(entry: ExtractedListEntry(rank: nil, name: "Alpha"), match: .matched(place, foundBy: nil))
      ])
    #expect(rows.orderedRows.map(\.entry.name) == ["Ranked review", "Unranked review", "Alpha", "Zed"])
  }

  @Test func placeListScoreCountsSharedStanding() {
    let householdID = UUID()
    let places = [
      Place(id: UUID(), householdID: householdID, name: "A", latitude: 0, longitude: 0, standing: .tried(.ourPlace)),
      Place(id: UUID(), householdID: householdID, name: "B", latitude: 0, longitude: 0, standing: .tried(nil)),
      Place(id: UUID(), householdID: householdID, name: "C", latitude: 0, longitude: 0, standing: .notForUs),
      Place(id: UUID(), householdID: householdID, name: "D", latitude: 0, longitude: 0, standing: .toTry(.someday))
    ]
    #expect(PlaceListScore(places: places) == PlaceListScore(been: 2, ourPlaces: 1, notForUs: 1, total: 4))
  }
}

@Suite struct MatchingProgressTests {
  @Test func describesActiveAndFinishedMatching() {
    #expect(MatchingProgress.text(done: 0, total: 40, toCheck: 0) == "Matching 0 of 40 · about 1 min left")
    #expect(MatchingProgress.text(done: 1, total: 40, toCheck: 0) == "Matching 1 of 40 · under a minute")
    #expect(MatchingProgress.text(done: 39, total: 40, toCheck: 0) == "Matching 39 of 40 · under a minute")
    #expect(MatchingProgress.text(done: 40, total: 40, toCheck: 12) == "Matched 40 of 40 · 12 to check")
    #expect(MatchingProgress.short(done: 2, total: 3, toCheck: 0) == "Matching 2 of 3")
    #expect(MatchingProgress.short(done: 3, total: 3, toCheck: 4) == "4 to check")
    #expect(MatchingProgress.text(done: 40, total: 40, toCheck: 0) == "Matched 40 of 40")
    #expect(MatchingProgress.short(done: 40, total: 40, toCheck: 0) == "All matched")
  }

  @Test func countsUncertainMissingAndFailedRowsToCheck() {
    let place = MapPlace(id: UUID(), name: "Cafe", latitude: 40.7, longitude: -73.9)
    let progress = StagedPlaceMatchProgress(done: 4, total: 4, results: [
      0: .init(match: .matched(place, foundBy: nil), foundAt: nil),
      1: .init(match: .uncertain([place]), foundAt: nil),
      2: .init(match: .notFound, foundAt: nil),
      3: .init(match: .searchFailed, foundAt: nil)
    ])
    #expect(progress.toCheck == 3)
  }
}

private actor SearchRecorder {
  private(set) var entries: [ExtractedListEntry] = []
  func record(_ entries: [ExtractedListEntry]) { self.entries = entries }
}
