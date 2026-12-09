import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct PlaceQueryTests {
  @Test func countsExcludeTheSelectedORMemberAndRespectTheOtherDimensions() {
    let householdID = UUID()
    let now = Date(timeIntervalSince1970: 1)
    let cuisine = PlaceFacet(id: UUID(), householdID: householdID, name: "Cuisine", position: 0,
      createdAt: now, updatedAt: now)
    let chinese = PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Chinese",
      createdAt: now, updatedAt: now)
    let thai = PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Thai",
      createdAt: now, updatedAt: now)
    let williamsburg = PlaceLabel(id: UUID(), householdID: householdID, name: "Williamsburg",
      createdAt: now, updatedAt: now)
    let takeout = PlaceLabel(id: UUID(), householdID: householdID, name: "takeout", createdAt: now, updatedAt: now)
    let foodChinese = makePlace(householdID: householdID, name: "Chinese food", kind: .food)
    let drinkChinese = makePlace(householdID: householdID, name: "Chinese drink", kind: .drink)
    let foodThai = makePlace(householdID: householdID, name: "Thai food", kind: .food)
    let drinkThai = makePlace(householdID: householdID, name: "Thai drink", kind: .drink)
    let assignments = [
      assignment(foodChinese, chinese, now), assignment(drinkChinese, chinese, now), assignment(foodThai, thai, now),
      assignment(foodThai, williamsburg, now), assignment(foodThai, takeout, now), assignment(drinkThai, thai, now)
    ]
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [cuisine],
      labels: [chinese, thai, williamsburg, takeout], assignments: assignments)
    let labelIDs = Dictionary(grouping: assignments, by: \.placeID).mapValues { Set($0.map(\.labelID)) }
    let context = PlaceQueryContext(vocabulary: vocabulary, labelIDs: labelIDs, memberships: [:])
    let query = PlaceQuery(labelIDs: [chinese.id], kinds: [.food])
    let counts = PlaceQueryCounts(query: query, places: [foodChinese, drinkChinese, foodThai, drinkThai], context: context)
    let narrowed = PlaceQueryCounts(query: PlaceQuery(labelIDs: [chinese.id], kinds: [.food], text: "food"),
      places: [foodChinese, drinkChinese, foodThai, drinkThai], context: context)
    let subset = PlaceQueryCounts(query: query, places: [foodChinese, foodThai], context: context)
    let loose = PlaceQueryCounts(query: PlaceQuery(labelIDs: [williamsburg.id]),
      places: [foodChinese, foodThai, drinkThai], context: context)

    #expect(counts.labels[thai.id] == 1)
    #expect(counts.kinds[.drink] == 1)
    #expect(narrowed.labels[thai.id] == 1)
    #expect(narrowed.kinds[.drink] == 0)
    #expect(subset.labels[thai.id] == 1)
    #expect(loose.labels[takeout.id] == 1)
  }

  @Test func matchingCombinesMembersAndAppliesFacetOrLooseAndRules() {
    let householdID = UUID()
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let cuisine = PlaceFacet(id: UUID(), householdID: householdID, name: "Cuisine", position: 0,
      createdAt: now, updatedAt: now)
    let chinese = PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Chinese",
      createdAt: now, updatedAt: now)
    let thai = PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Thai",
      createdAt: now, updatedAt: now)
    let williamsburg = PlaceLabel(id: UUID(), householdID: householdID, name: "Williamsburg",
      createdAt: now, updatedAt: now)
    let takeout = PlaceLabel(id: UUID(), householdID: householdID, name: "takeout", createdAt: now, updatedAt: now)
    let chineseFood = makePlace(householdID: householdID, name: "Chinese Place", kind: .food,
      meals: [.dinner], standing: .toTry(.normal))
    let thaiFood = makePlace(householdID: householdID, name: "Thai Place", kind: .food,
      meals: [.lunch], standing: .tried(.ourPlace))
    let thaiDrink = makePlace(householdID: householdID, name: "Thai Drink", kind: .drink,
      meals: [], standing: .notForUs)
    let assignments = [
      assignment(chineseFood, chinese, now), assignment(chineseFood, williamsburg, now),
      assignment(thaiFood, thai, now), assignment(thaiFood, williamsburg, now), assignment(thaiFood, takeout, now),
      assignment(thaiDrink, thai, now), assignment(thaiDrink, takeout, now)
    ]
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [cuisine],
      labels: [chinese, thai, williamsburg, takeout], assignments: assignments)
    let labelIDs = Dictionary(grouping: assignments, by: \.placeID).mapValues { Set($0.map(\.labelID)) }
    let list = PlaceList(id: UUID(), householdID: householdID, title: "Guide", pageURL: "https://example.com/guide",
      importedAt: now, createdAt: now, updatedAt: now)
    let entries = [
      PlaceListEntry(id: UUID(), listID: list.id, placeID: chineseFood.id, rank: 1, nameAsListed: chineseFood.name,
        firstSeenOn: now, createdAt: now, updatedAt: now),
      PlaceListEntry(id: UUID(), listID: list.id, placeID: thaiFood.id, rank: 2, nameAsListed: thaiFood.name,
        firstSeenOn: now, leftOn: now, createdAt: now, updatedAt: now)
    ]
    let memberships = PlaceListMembershipProjection.make(lists: [list], entries: entries)
    let context = PlaceQueryContext(vocabulary: vocabulary, labelIDs: labelIDs, memberships: memberships, lists: [list])
    func matches(_ query: PlaceQuery, _ place: Place) -> Bool {
      guard case let .resolved(resolved) = query.resolve(in: context) else { return false }
      return resolved.includes(place, context: context)
    }

    #expect(matches(PlaceQuery(), thaiDrink))
    #expect(matches(PlaceQuery(kinds: [.food]), chineseFood))
    #expect(!matches(PlaceQuery(kinds: [.food]), thaiDrink))
    #expect(matches(PlaceQuery(meals: [.lunch]), thaiFood))
    #expect(!matches(PlaceQuery(meals: [.lunch]), chineseFood))
    #expect(matches(PlaceQuery(standings: [.tried]), thaiFood))
    #expect(!matches(PlaceQuery(standings: [.tried]), chineseFood))
    #expect(matches(PlaceQuery(listIDs: [list.id]), chineseFood))
    #expect(!matches(PlaceQuery(listIDs: [list.id]), thaiFood))
    #expect(matches(PlaceQuery(text: "CHINESE"), chineseFood))
    #expect(!matches(PlaceQuery(text: "CHINESE"), thaiFood))
    #expect(matches(PlaceQuery(labelIDs: [chinese.id, thai.id]), chineseFood))
    #expect(matches(PlaceQuery(labelIDs: [chinese.id, thai.id]), thaiFood))
    #expect(matches(PlaceQuery(labelIDs: [williamsburg.id, takeout.id]), thaiFood))
    #expect(!matches(PlaceQuery(labelIDs: [williamsburg.id, takeout.id]), chineseFood))
    #expect(matches(PlaceQuery(kinds: [.food], meals: [.lunch]), thaiFood))
    #expect(!matches(PlaceQuery(kinds: [.food], meals: [.lunch]), chineseFood), "Members combine with AND.")
  }

  @Test func encodingIsStableAndRejectsUnreadableOrNewerValues() throws {
    let first = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let second = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    let left = PlaceQuery(labelIDs: [first, second], kinds: [.food, .drink], meals: [.dinner, .lunch],
      standings: [.tried, .toTry], listIDs: [second, first], text: "Noodles")
    let right = PlaceQuery(labelIDs: [second, first], kinds: [.drink, .food], meals: [.lunch, .dinner],
      standings: [.toTry, .tried], listIDs: [first, second], text: "Noodles")

    #expect(try left.encode() == right.encode())
    #expect(try PlaceQuery.decode(left.encode()) == left)
    #expect(throws: PlaceQueryError.unreadable) { try PlaceQuery.decode("{") }
    #expect(throws: PlaceQueryError.newer) { try PlaceQuery.decode("{\"v\":2,\"labels\":[\"\(first.uuidString)\"]}") }
    #expect(throws: PlaceQueryError.newer) { try PlaceQuery.decode("{\"v\":1,\"kinds\":[\"unknown\"]}") }
    #expect(throws: PlaceQueryError.newer) { try PlaceQuery.decode("{\"v\":1,\"meals\":[\"supper\"]}") }
    #expect(throws: PlaceQueryError.newer) { try PlaceQuery.decode("{\"v\":1,\"standings\":[\"never\"]}") }
  }

  @Test func resolutionMapsSurvivorsAndReportsDeletedValues() {
    let householdID = UUID()
    let now = Date(timeIntervalSince1970: 1)
    let facet = PlaceFacet(id: UUID(), householdID: householdID, name: "Cuisine", position: 0,
      createdAt: now, updatedAt: now)
    let label = PlaceLabel(id: UUID(), householdID: householdID, facetID: facet.id, name: "Chinese",
      createdAt: now, updatedAt: now)
    let duplicate = PlaceLabel(id: UUID(), householdID: householdID, facetID: facet.id, name: "Chinese",
      createdAt: now.addingTimeInterval(1), updatedAt: now)
    let list = PlaceList(id: UUID(), householdID: householdID, title: "Guide", pageURL: "https://example.com/guide",
      importedAt: now, createdAt: now, updatedAt: now)
    let duplicateList = PlaceList(id: UUID(), householdID: householdID, title: "Duplicate Guide",
      pageURL: "https://EXAMPLE.com/guide/?utm_source=test", importedAt: now.addingTimeInterval(1),
      createdAt: now.addingTimeInterval(1), updatedAt: now.addingTimeInterval(1))
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [facet], labels: [label, duplicate], assignments: [])
    let context = PlaceQueryContext(vocabulary: vocabulary, labelIDs: [:], memberships: [:], lists: [list, duplicateList])
    let query = PlaceQuery(labelIDs: [duplicate.id], listIDs: [duplicateList.id])

    guard case let .resolved(resolved) = query.resolve(in: context) else {
      Issue.record("Expected surviving label and list IDs to resolve")
      return
    }
    #expect(resolved.query.labelIDs == [label.id])
    #expect(resolved.query.listIDs == [list.id])
    let missingLabelID = UUID()
    guard case let .broken(missingLabelProblems) = PlaceQuery(labelIDs: [missingLabelID]).resolve(in: context) else {
      Issue.record("Expected a missing label to break the query")
      return
    }
    #expect(missingLabelProblems == [.missingLabel(missingLabelID)])
    let missingListID = UUID()
    guard case let .broken(missingListProblems) = PlaceQuery(listIDs: [missingListID]).resolve(in: context) else {
      Issue.record("Expected a missing list to break the query")
      return
    }
    #expect(missingListProblems == [.missingList(missingListID)])
  }

  private func assignment(_ place: Place, _ label: PlaceLabel, _ now: Date) -> PlaceLabelAssignment {
    PlaceLabelAssignment(id: UUID(), placeID: place.id, labelID: label.id, createdAt: now)
  }

  private func makePlace(householdID: UUID, name: String, kind: PlaceKind, meals: Set<Meal> = [],
    standing: PlaceStanding = .toTry(.normal)) -> Place {
    Place(id: UUID(), householdID: householdID, name: name, latitude: 40.7, longitude: -73.9,
      kind: kind, meals: Meals(meals), standing: standing)
  }
}
