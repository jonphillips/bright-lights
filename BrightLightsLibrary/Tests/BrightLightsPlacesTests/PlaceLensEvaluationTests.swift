import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct PlaceLensEvaluationTests {
  @Test func shelvesIntersectWithBaseMayOverlapAndRemainderExcludesValidShelves() throws {
    let now = Date(timeIntervalSince1970: 10)
    let householdID = UUID()
    let facet = PlaceFacet(id: UUID(), householdID: householdID, name: "Cuisine", position: 0, createdAt: now, updatedAt: now)
    let chinese = PlaceLabel(id: UUID(), householdID: householdID, facetID: facet.id, name: "Chinese", createdAt: now, updatedAt: now)
    let sichuan = PlaceLabel(id: UUID(), householdID: householdID, facetID: facet.id, name: "Sichuan", createdAt: now, updatedAt: now)
    let noodles = PlaceLabel(id: UUID(), householdID: householdID, name: "Noodles", createdAt: now, updatedAt: now)
    let first = place(householdID, "First")
    let second = place(householdID, "Second")
    let third = place(householdID, "Third")
    let assignments = [
      assignment(first, chinese, now), assignment(first, sichuan, now), assignment(first, noodles, now),
      assignment(second, chinese, now), assignment(second, sichuan, now), assignment(third, sichuan, now),
      assignment(third, noodles, now)
    ]
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [facet], labels: [chinese, sichuan, noodles], assignments: assignments)
    let labelIDs = Dictionary(grouping: assignments, by: \.placeID).mapValues { Set($0.map(\.labelID)) }
    let context = PlaceQueryContext(vocabulary: vocabulary, labelIDs: labelIDs, memberships: [:])
    let lens = PlaceLens(id: UUID(), householdID: householdID, name: "Chinese", baseQuery: try PlaceQuery(labelIDs: [chinese.id]).encode(), position: 0, createdAt: now, updatedAt: now)
    let shelves = [
      PlaceLensShelf(id: UUID(), lensID: lens.id, query: try PlaceQuery(labelIDs: [sichuan.id]).encode(), position: 0, createdAt: now, updatedAt: now),
      PlaceLensShelf(id: UUID(), lensID: lens.id, query: try PlaceQuery(labelIDs: [noodles.id]).encode(), position: 1, createdAt: now, updatedAt: now)
    ]

    let result = PlaceLensEvaluation(lens: lens, shelves: shelves, places: [first, second, third], context: context)

    #expect(result.score.total == 2)
    #expect(result.shelves[0].state == .places([first, second]))
    #expect(result.shelves[1].state == .places([first]))
    #expect(result.remainder.isEmpty)
    #expect(result.shelves[0].title == "Sichuan")
  }

  @Test func emptyShelvesAreNotBrokenAndBrokenShelfPlacesRemainInEverythingElse() throws {
    let now = Date(timeIntervalSince1970: 20)
    let householdID = UUID()
    let label = PlaceLabel(id: UUID(), householdID: householdID, name: "Chinese", createdAt: now, updatedAt: now)
    let place = place(householdID, "Noodles")
    let assignment = assignment(place, label, now)
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [], labels: [label], assignments: [assignment])
    let context = PlaceQueryContext(vocabulary: vocabulary, labelIDs: [place.id: [label.id]], memberships: [:])
    let lens = PlaceLens(id: UUID(), householdID: householdID, name: "Chinese", baseQuery: try PlaceQuery().encode(), position: 0, createdAt: now, updatedAt: now)
    let empty = PlaceLensShelf(id: UUID(), lensID: lens.id, query: try PlaceQuery(text: "absent").encode(), position: 0, createdAt: now, updatedAt: now)
    let missingID = UUID()
    let broken = PlaceLensShelf(id: UUID(), lensID: lens.id, query: try PlaceQuery(labelIDs: [missingID]).encode(), position: 1, createdAt: now, updatedAt: now)

    let result = PlaceLensEvaluation(lens: lens, shelves: [empty, broken], places: [place], context: context)

    #expect(result.shelves[0].state == .empty)
    #expect(result.shelves[1].state == .broken([.missingLabel(missingID)]))
    #expect(result.remainder == [place])
  }

  @Test func mosaicSkipsMissingAndDuplicateCoversAndStopsAfterFour() {
    let householdID = UUID()
    let places = (0..<6).map { place(householdID, "Place \($0)") }
    let firstCover = UUID()
    let secondCover = UUID()
    let thirdCover = UUID()
    let fourthCover = UUID()
    let covers = [places[1].id: firstCover, places[2].id: firstCover, places[3].id: secondCover,
      places[4].id: thirdCover, places[5].id: fourthCover]

    #expect(PlaceMosaic.coverIDs(places: places, coverIDsByPlaceID: covers) == [firstCover, secondCover, thirdCover, fourthCover])
  }

  private func place(_ householdID: UUID, _ name: String) -> Place {
    Place(id: UUID(), householdID: householdID, name: name, latitude: 40.7, longitude: -73.9, kind: .food)
  }

  private func assignment(_ place: Place, _ label: PlaceLabel, _ date: Date) -> PlaceLabelAssignment {
    PlaceLabelAssignment(id: UUID(), placeID: place.id, labelID: label.id, createdAt: date)
  }
}
