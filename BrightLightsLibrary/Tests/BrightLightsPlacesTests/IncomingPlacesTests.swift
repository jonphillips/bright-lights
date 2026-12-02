import BrightLightsExtraction
import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import MapPlacesKit
import Testing

@Suite
@MainActor
struct IncomingPlacesTests {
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
    review.undoSkip(rowID: loser.id, previous: .matched(place, foundBy: nil))
    #expect(!review.canImport)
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
