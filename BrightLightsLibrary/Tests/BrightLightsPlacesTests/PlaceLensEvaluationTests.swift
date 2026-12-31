import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct PlaceLensEvaluationTests {
  @Test func mosaicFramesFillTheAreaWithTwoPointGutters() {
    let size = CGSize(width: 302, height: 202)
    let bounds = CGRect(origin: .zero, size: size)
    let expectedAreas: [CGFloat] = [0, 302 * 202, 300 * 202, 150 * 202 + 150 * 200, 300 * 200]
    for count in 0...4 {
      let frames = PlaceMosaic.frames(count: count, size: size)
      #expect(frames.count == count)
      #expect(frames.allSatisfy { bounds.contains($0) })
      #expect(frames.reduce(0) { $0 + $1.width * $1.height } == expectedAreas[count])
      for (index, frame) in frames.enumerated() {
        #expect(frames.dropFirst(index + 1).allSatisfy { !frame.intersects($0) })
      }
    }
    let two = PlaceMosaic.frames(count: 2, size: size)
    #expect(two[0] == CGRect(x: 0, y: 0, width: 150, height: 202))
    #expect(two[1] == CGRect(x: 152, y: 0, width: 150, height: 202))
    let three = PlaceMosaic.frames(count: 3, size: size)
    #expect(three[1].minX - three[0].maxX == 2)
    #expect(three[2].minY - three[1].maxY == 2)
    let four = PlaceMosaic.frames(count: 4, size: size)
    #expect(four[1].minX - four[0].maxX == 2)
    #expect(four[2].minY - four[0].maxY == 2)
  }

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

  @Test func malformedShelfIsBrokenAndBrokenBaseLeavesShelvesUnevaluated() throws {
    let now = Date(timeIntervalSince1970: 25)
    let householdID = UUID()
    let place = place(householdID, "Cafe")
    let shelf = PlaceLensShelf(id: UUID(), lensID: UUID(), query: "{", position: 0, createdAt: now, updatedAt: now)
    let resolvedLens = PlaceLens(id: shelf.lensID, householdID: householdID, name: "Food",
      baseQuery: try PlaceQuery().encode(), position: 0, createdAt: now, updatedAt: now)
    let context = PlaceQueryContext(vocabulary: .empty, labelIDs: [:], memberships: [:])

    let malformedShelfResult = PlaceLensEvaluation(lens: resolvedLens, shelves: [shelf], places: [place], context: context)
    #expect(malformedShelfResult.shelves.first?.state == .broken([.unreadable]))
    #expect(malformedShelfResult.remainder == [place])

    var brokenBase = resolvedLens
    brokenBase.baseQuery = "{"
    let brokenBaseResult = PlaceLensEvaluation(lens: brokenBase, shelves: [shelf], places: [place], context: context)
    #expect(brokenBaseResult.base == .broken([.unreadable]))
    #expect(brokenBaseResult.shelves.isEmpty)
    #expect(brokenBaseResult.remainder.isEmpty)
  }

  @Test func everythingElseWithoutShelvesIsTheWholeBase() throws {
    let now = Date(timeIntervalSince1970: 26)
    let householdID = UUID()
    let food = place(householdID, "Cafe")
    var bookstore = place(householdID, "Bookstore")
    bookstore.kind = .shop
    let lens = PlaceLens(id: UUID(), householdID: householdID, name: "All", baseQuery: try PlaceQuery().encode(),
      position: 0, createdAt: now, updatedAt: now)
    let context = PlaceQueryContext(vocabulary: .empty, labelIDs: [:], memberships: [:])

    let result = PlaceLensEvaluation(lens: lens, shelves: [], places: [bookstore, food], context: context)

    #expect(result.shelves.isEmpty)
    #expect(result.remainder == [bookstore, food])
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

  @Test func derivedTitleNamesLabelsStandingsAndWhatsGone() {
    let now = Date(timeIntervalSince1970: 40)
    let householdID = UUID()
    let facet = PlaceFacet(id: UUID(), householdID: householdID, name: "Cuisine", position: 0, createdAt: now, updatedAt: now)
    let sichuan = PlaceLabel(id: UUID(), householdID: householdID, facetID: facet.id, name: "Sichuan", createdAt: now, updatedAt: now)
    let noodles = PlaceLabel(id: UUID(), householdID: householdID, name: "Noodles", createdAt: now, updatedAt: now)
    func context(_ labels: [PlaceLabel]) -> PlaceQueryContext {
      PlaceQueryContext(vocabulary: PlaceVocabulary.make(householdID: householdID, facets: [facet], labels: labels, assignments: []),
        labelIDs: [:], memberships: [:])
    }
    let both = PlaceQuery(labelIDs: [sichuan.id, noodles.id])

    #expect(PlaceLensEvaluation.queryTitle(both, context: context([sichuan, noodles])) == "Sichuan · Noodles")
    var renamed = sichuan
    renamed.name = "Szechuan"
    #expect(PlaceLensEvaluation.queryTitle(both, context: context([renamed, noodles])) == "Szechuan · Noodles")
    #expect(PlaceLensEvaluation.queryTitle(both, context: context([noodles])) == "Noodles · Missing label")
    #expect(PlaceLensEvaluation.queryTitle(PlaceQuery(standings: [.notForUs, .toTry]), context: context([])) == "To try · Not for us")
    #expect(PlaceLensEvaluation.queryTitle(PlaceQuery(listIDs: [UUID()]), context: context([])) == "Missing list")
    #expect(PlaceLensEvaluation.problemTitle(.missingLabel(UUID())) == "Missing label")
  }

  @Test func lensesAndShelvesWithTheSamePositionOrderByCreatedAtThenID() {
    let householdID = UUID()
    let early = Date(timeIntervalSince1970: 1)
    let late = Date(timeIntervalSince1970: 2)
    let lowID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    let highID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    let lateLens = PlaceLens(id: lowID, householdID: householdID, name: "Late", baseQuery: "{}", position: 0, createdAt: late, updatedAt: late)
    let highLens = PlaceLens(id: highID, householdID: householdID, name: "High", baseQuery: "{}", position: 0, createdAt: early, updatedAt: early)
    let lowLens = PlaceLens(id: lowID, householdID: householdID, name: "Low", baseQuery: "{}", position: 0, createdAt: early, updatedAt: early)
    #expect(PlaceLensOperations.ordered([lateLens, highLens, lowLens]).map(\.name) == ["Low", "High", "Late"])

    let lensID = UUID()
    let lateShelf = PlaceLensShelf(id: lowID, lensID: lensID, title: "Late", query: "{}", position: 0, createdAt: late, updatedAt: late)
    let highShelf = PlaceLensShelf(id: highID, lensID: lensID, title: "High", query: "{}", position: 0, createdAt: early, updatedAt: early)
    let lowShelf = PlaceLensShelf(id: lowID, lensID: lensID, title: "Low", query: "{}", position: 0, createdAt: early, updatedAt: early)
    #expect(PlaceLensOperations.ordered([lateShelf, highShelf, lowShelf]).map(\.title) == ["Low", "High", "Late"])
  }

  @Test func suggestionsFollowVocabularyOrderAndOmitAllZeroAndExistingShelves() throws {
    let now = Date(timeIntervalSince1970: 50)
    let householdID = UUID()
    let cuisine = PlaceFacet(id: UUID(), householdID: householdID, name: "Cuisine", position: 0, createdAt: now, updatedAt: now)
    let spicy = PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Spicy", createdAt: now, updatedAt: now)
    let everyPlace = PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Everywhere", createdAt: now, updatedAt: now)
    let noodles = PlaceLabel(id: UUID(), householdID: householdID, name: "Noodles", createdAt: now, updatedAt: now)
    let nowhere = PlaceLabel(id: UUID(), householdID: householdID, name: "Nowhere", createdAt: now, updatedAt: now)
    var first = place(householdID, "First")
    var second = place(householdID, "Second")
    var third = place(householdID, "Third")
    var fourth = place(householdID, "Fourth")
    first.meals = Meals([.dinner])
    second.meals = Meals([.dinner])
    third.meals = Meals([.lunch])
    fourth.meals = Meals([.breakfast])
    third.kind = .coffee
    fourth.kind = .coffee
    let dumplings = PlaceLabel(id: UUID(), householdID: householdID, name: "Dumplings", createdAt: now, updatedAt: now)
    let list = PlaceList(id: UUID(), householdID: householdID, title: "Favorites", pageURL: "https://example.test/favorites",
      importedAt: now, createdAt: now, updatedAt: now)
    let assignments = [assignment(first, spicy, now), assignment(second, spicy, now),
      assignment(first, everyPlace, now), assignment(second, everyPlace, now), assignment(third, everyPlace, now),
      assignment(fourth, everyPlace, now), assignment(first, noodles, now), assignment(second, dumplings, now),
      assignment(third, dumplings, now)]
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [cuisine],
      labels: [spicy, everyPlace, noodles, nowhere, dumplings], assignments: assignments)
    let labelIDs = Dictionary(grouping: assignments, by: \.placeID).mapValues { Set($0.map(\.labelID)) }
    let context = PlaceQueryContext(vocabulary: vocabulary, labelIDs: labelIDs,
      memberships: [first.id: [PlaceListMembership(list: list, rank: nil)]], lists: [list])
    let existing = PlaceLensShelf(id: UUID(), lensID: UUID(), query: try PlaceQuery(labelIDs: [noodles.id]).encode(), position: 0, createdAt: now, updatedAt: now)

    let suggestions = PlaceLensSuggestions.make(basePlaces: [first, second, third, fourth], existingShelves: [existing], context: context)

    let groups = suggestions.reduce(into: [PlaceLensSuggestionGroup]()) { groups, suggestion in
      if !groups.contains(suggestion.group) { groups.append(suggestion.group) }
    }
    #expect(groups == [.facet(cuisine.id, "Cuisine"), .loose, .lists, .kinds, .meals])
    #expect(suggestions.filter { $0.group == .facet(cuisine.id, "Cuisine") }.map(\.name) == ["Spicy"])
    #expect(suggestions.filter { $0.group == .loose }.map(\.name) == ["Dumplings"])
    #expect(suggestions.filter { $0.group == .kinds }.map(\.name) == ["Coffee", "Food"])
    #expect(suggestions.filter { $0.group == .meals }.map(\.name) == ["Dinner", "Breakfast", "Lunch"])
    #expect(!suggestions.contains { ["Everywhere", "Noodles", "Nowhere"].contains($0.name) })
  }

  private func place(_ householdID: UUID, _ name: String) -> Place {
    Place(id: UUID(), householdID: householdID, name: name, latitude: 40.7, longitude: -73.9, kind: .food)
  }

  private func assignment(_ place: Place, _ label: PlaceLabel, _ date: Date) -> PlaceLabelAssignment {
    PlaceLabelAssignment(id: UUID(), placeID: place.id, labelID: label.id, createdAt: date)
  }
}
