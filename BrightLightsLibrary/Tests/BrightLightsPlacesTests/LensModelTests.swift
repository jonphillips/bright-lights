import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing

@Suite(.serialized, .dependencies {
  try $0.bootstrapBrightLightsDatabase()
  $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
  $0.uuid = .incrementing
})
@MainActor
struct LensModelTests {
  @Dependency(\.defaultDatabase) private var database

  @Test func lensModelsStartInTheirRouteMode() async throws {
    let household = Household(id: UUID())
    try await database.write { db in try Household.insert { Household.Draft(household) }.execute(db) }
    let browseModel = LensModel()
    #expect(!browseModel.isEditing)

    let model = LensModel(isEditing: true)
    #expect(model.isEditing)
    model.newLensButtonTapped()
    #expect(model.destination == .newLens)

    let lens = try await model.create(householdID: household.id, name: "Dinner", query: PlaceQuery(kinds: [.food]))

    #expect(model.destination == nil)
    #expect(try await database.read { db in try PlaceLens.find(lens.id).fetchOne(db)?.name } == "Dinner")
    model.doneButtonTapped()
    #expect(!model.isEditing)
    model.editButtonTapped()
    #expect(model.isEditing)
  }

  @Test func placeCardDestinationIsScopedToItsShelf() {
    let model = LensModel()
    let placeID = UUID()
    let firstShelfID = UUID()
    let secondShelfID = UUID()

    model.show(.card(placeID, .shelf(firstShelfID)))

    #expect(model.destination == .card(placeID, .shelf(firstShelfID)))
    #expect(model.destination != .card(placeID, .shelf(secondShelfID)))
  }

  @Test func addingSuggestionAndRemovingBrokenShelfUseTheModel() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let noodles = PlaceLabel(id: UUID(), householdID: household.id, name: "Noodles", createdAt: now, updatedAt: now)
    let first = Place(id: UUID(), householdID: household.id, name: "Noodle shop", latitude: 40.7, longitude: -73.9)
    let second = Place(id: UUID(), householdID: household.id, name: "Coffee shop", latitude: 40.7, longitude: -73.9, kind: .coffee)
    let assignment = PlaceLabelAssignment(id: UUID(), placeID: first.id, labelID: noodles.id, createdAt: now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { [first, second].map(Place.Draft.init) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(noodles) }.execute(db)
      try PlaceLabelAssignment.insert { PlaceLabelAssignment.Draft(assignment) }.execute(db)
    }
    let model = LensModel()
    let lens = try await model.create(householdID: household.id, name: "All places", query: PlaceQuery())
    let vocabulary = PlaceVocabulary.make(householdID: household.id, facets: [], labels: [noodles], assignments: [assignment])
    let context = PlaceQueryContext(vocabulary: vocabulary, labelIDs: [first.id: [noodles.id]], memberships: [:])
    let suggestion = try #require(PlaceLensSuggestions.make(basePlaces: [first, second], existingShelves: [], context: context).first)

    try await model.addShelf(lensID: lens.id, query: suggestion.query)
    let inserted = try await database.read { db in try PlaceLensShelf.where { $0.lensID.eq(lens.id) }.fetchAll(db) }
    #expect(inserted.count == 1)
    let evaluation = PlaceLensEvaluation(lens: lens, shelves: inserted, places: [first, second], context: context)
    #expect(evaluation.shelves.first?.state == .places([first]))

    let missingLabelID = UUID()
    try await model.addShelf(lensID: lens.id, query: PlaceQuery(labelIDs: [missingLabelID]))
    let shelves = try await database.read { db in try PlaceLensShelf.where { $0.lensID.eq(lens.id) }.fetchAll(db) }
    let brokenEvaluation = PlaceLensEvaluation(lens: lens, shelves: shelves, places: [first, second], context: context)
    #expect(brokenEvaluation.shelves.last?.state == .broken([.missingLabel(missingLabelID)]))

    try await model.removeShelf(id: try #require(shelves.last?.id))
    #expect(try await database.read { db in try PlaceLensShelf.where { $0.lensID.eq(lens.id) }.fetchAll(db).map(\.id) } == [try #require(inserted.first?.id)])
  }

  @Test func querySheetCountsWithinItsScopeAndUpdatesMatchingCount() {
    let householdID = UUID()
    let food = Place(id: UUID(), householdID: householdID, name: "Dumpling shop", latitude: 40.7, longitude: -73.9, kind: .food)
    let coffee = Place(id: UUID(), householdID: householdID, name: "Coffee shop", latitude: 40.7, longitude: -73.9, kind: .coffee)
    let outsideScope = Place(id: UUID(), householdID: householdID, name: "Park", latitude: 40.7, longitude: -73.9, kind: .park)
    let context = PlaceQueryContext(vocabulary: .empty, labelIDs: [:], memberships: [:])
    let model = PlaceQuerySheetModel(target: .newLens(householdID), scope: [food, coffee], context: context)

    #expect(model.counts.kinds[.food] == 1)
    #expect(model.counts.kinds[.park] == 0)
    model.toggle(.food)
    #expect(model.matchingCount == 1)
    model.setText("coffee")
    #expect(model.matchingCount == 0)
    model.toggle(.food)
    #expect(model.matchingCount == 1)
    #expect(model.counts.kinds[outsideScope.kind, default: 0] == 0)
  }

  @Test func querySheetKeepsAChosenMealVisibleWhenFoodIsUnchosen() {
    let context = PlaceQueryContext(vocabulary: .empty, labelIDs: [:], memberships: [:])
    let model = PlaceQuerySheetModel(target: .newLens(UUID()), scope: [], context: context)

    model.toggle(.drink)
    #expect(!model.showsMeals)
    model.toggle(.drink)
    model.toggle(.food)
    model.toggle(.lunch)
    model.toggle(.food)
    model.toggle(.drink)
    #expect(model.query.meals == [.lunch])
    #expect(model.showsMeals)
    model.toggle(.lunch)
    #expect(!model.showsMeals)
  }

  @Test func querySheetFixRemovesMissingValuesAndRejectsNewerQueries() throws {
    let missingLabelID = UUID()
    let query = try PlaceQuery(labelIDs: [missingLabelID]).encode()
    let context = PlaceQueryContext(vocabulary: .empty, labelIDs: [:], memberships: [:])
    let model = PlaceQuerySheetModel(target: .base(UUID()), rawQuery: query, scope: [], context: context)

    #expect(model.missingProblems == [.missingLabel(missingLabelID)])
    #expect(!model.canSave)
    model.remove(.missingLabel(missingLabelID))
    #expect(model.canSave)
    #expect(PlaceQuerySheetModel.isRepairable("{\"v\":2}" ) == false)
    #expect(PlaceQuerySheetModel.isRepairable("not json"))
  }

  @Test func querySheetSaveUpdatesOneShelfAndCancelLeavesBaseAlone() async throws {
    let household = Household(id: UUID())
    try await database.write { db in try Household.insert { Household.Draft(household) }.execute(db) }
    let model = LensModel()
    let lens = try await model.create(householdID: household.id, name: "All places", query: PlaceQuery())
    try await model.addShelf(lensID: lens.id, query: PlaceQuery(kinds: [.food]))
    let shelf = try #require(await database.read { db in try PlaceLensShelf.where { $0.lensID.eq(lens.id) }.fetchOne(db) })
    let originalBase = lens.baseQuery
    let cancelled = PlaceQuerySheetModel(target: .base(lens.id), rawQuery: originalBase, scope: [],
      context: PlaceQueryContext(vocabulary: .empty, labelIDs: [:], memberships: [:]))
    cancelled.setText("never saved")

    let editor = PlaceQuerySheetModel(target: .shelf(lens.id, shelf.id), rawQuery: shelf.query, title: shelf.title,
      scope: [], context: PlaceQueryContext(vocabulary: .empty, labelIDs: [:], memberships: [:]))
    editor.toggle(.dinner)
    editor.shelfTitle = "Dinner"
    try #expect(await editor.save(using: model) == nil)

    let stored = try #require(await database.read { db in try PlaceLensShelf.find(shelf.id).fetchOne(db) })
    #expect(try PlaceQuery.decode(stored.query).meals == [.dinner])
    #expect(stored.title == "Dinner")
    #expect(try await database.read { db in try PlaceLens.find(lens.id).fetchOne(db)?.baseQuery } == originalBase)
    #expect(try await database.read { db in try PlaceLensShelf.where { $0.lensID.eq(lens.id) }.fetchAll(db).map(\.id) } == [shelf.id])
  }

  @Test func customLensSaveUsesTheDerivedQueryTitle() async throws {
    let household = Household(id: UUID())
    try await database.write { db in try Household.insert { Household.Draft(household) }.execute(db) }
    let context = PlaceQueryContext(vocabulary: .empty, labelIDs: [:], memberships: [:])
    let editor = PlaceQuerySheetModel(target: .newLens(household.id), scope: [], context: context)
    editor.setText("noodles")
    let lens = try #require(await editor.save(using: LensModel()))

    #expect(lens.name == "\"noodles\"")
    #expect(try await database.read { db in try PlaceLens.find(lens.id).fetchOne(db)?.name } == lens.name)
  }
}
