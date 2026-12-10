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

  @Test func dismissOnlyClearsTheDestinationThatWasDismissed() {
    let model = LensModel()
    let place = Place(id: UUID(), householdID: UUID(), name: "Cafe", latitude: 40.7, longitude: -73.9)
    let card = LensModel.Destination.card(place.id, .pin)
    model.show(card)

    model.dismiss(.openPlace(place))
    #expect(model.destination == card)

    model.dismiss(card)
    #expect(model.destination == nil)
  }

  @Test func openPlaceAfterCardDismissalEndsOnThePlace() async {
    let model = LensModel()
    let place = Place(id: UUID(), householdID: UUID(), name: "Cafe", latitude: 40.7, longitude: -73.9)
    model.show(.card(place.id, .pin))

    await model.openPlaceAfterCardDismissal(place)

    #expect(model.destination == .openPlace(place))
  }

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

  @Test func lensModelBuildsBaseAndShelfEditorsWithTheirOwnScopes() throws {
    let householdID = UUID()
    let food = Place(id: UUID(), householdID: householdID, name: "Dumpling shop", latitude: 40.7, longitude: -73.9, kind: .food)
    let park = Place(id: UUID(), householdID: householdID, name: "Neighborhood park", latitude: 40.7, longitude: -73.9, kind: .park)
    let context = PlaceQueryContext(vocabulary: .empty, labelIDs: [:], memberships: [:])
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let lens = PlaceLens(id: UUID(), householdID: householdID, name: "Food", baseQuery: try PlaceQuery(kinds: [.food]).encode(),
      position: 0, createdAt: now, updatedAt: now)
    let shelf = PlaceLensShelf(id: UUID(), lensID: lens.id, query: try PlaceQuery().encode(), position: 0,
      createdAt: now, updatedAt: now)
    let evaluation = PlaceLensEvaluation(lens: lens, shelves: [shelf], places: [food, park], context: context)
    let model = LensModel()

    #expect(model.editShelfButtonTapped(shelf, evaluation: evaluation, context: context))
    let shelfEditor: PlaceQuerySheetModel
    if case let .query(editor) = model.destination { shelfEditor = editor }
    else { Issue.record("Expected the shelf editor destination"); return }
    #expect(shelfEditor.scope == [food])
    #expect(shelfEditor.counts.kinds[.park, default: 0] == 0)

    #expect(model.editBaseButtonTapped(lens, places: [food, park], context: context))
    let baseEditor: PlaceQuerySheetModel
    if case let .query(editor) = model.destination { baseEditor = editor }
    else { Issue.record("Expected the base editor destination"); return }
    #expect(baseEditor.scope == [food, park])
    #expect(baseEditor.counts.kinds[.park, default: 0] == 1)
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

  @Test func unreadableShelfOpensWithAnEmptyQueryAndRepairNote() {
    let context = PlaceQueryContext(vocabulary: .empty, labelIDs: [:], memberships: [:])
    let editor = PlaceQuerySheetModel(target: .shelf(UUID(), UUID()), rawQuery: "not json", scope: [], context: context)

    #expect(editor.query == PlaceQuery())
    #expect(editor.note == "This shelf couldn't be read. Choose its places again.")
    #expect(editor.canSave)
  }

  @Test func newerQueryCannotOpenOrSaveAndLeavesItsStoredValueAlone() async throws {
    let household = Household(id: UUID())
    try await database.write { db in try Household.insert { Household.Draft(household) }.execute(db) }
    let lensModel = LensModel()
    let lens = try await lensModel.create(householdID: household.id, name: "Future", query: PlaceQuery())
    let newerQuery = "{\"v\":2}"
    try await database.write { db in
      try PlaceLensOperations.setBaseQuery(lens.id, query: newerQuery, now: Date(timeIntervalSince1970: 1_800_000_001), in: db)
    }
    let newerLens = try #require(await database.read { db in try PlaceLens.find(lens.id).fetchOne(db) })
    let context = PlaceQueryContext(vocabulary: .empty, labelIDs: [:], memberships: [:])
    #expect(!lensModel.editBaseButtonTapped(newerLens, places: [], context: context))
    let editor = PlaceQuerySheetModel(target: .base(lens.id), rawQuery: newerQuery, scope: [], context: context)

    #expect(!editor.canSave)
    #expect(editor.note == "Made by a newer Bright Lights. Update to edit it.")
    #expect(try await editor.save(using: lensModel) == nil)
    #expect(try await database.read { db in try PlaceLens.find(lens.id).fetchOne(db)?.baseQuery } == newerQuery)
  }

  @Test func fixingDeletedLabelMakesItsShelfEvaluate() async throws {
    let household = Household(id: UUID())
    let place = Place(id: UUID(), householdID: household.id, name: "Noodle shop", latitude: 40.7, longitude: -73.9)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let lensModel = LensModel()
    let lens = try await lensModel.create(householdID: household.id, name: "Noodles", query: PlaceQuery())
    let deletedLabelID = UUID()
    try await lensModel.addShelf(lensID: lens.id, query: PlaceQuery(labelIDs: [deletedLabelID]))
    let shelf = try #require(await database.read { db in try PlaceLensShelf.where { $0.lensID.eq(lens.id) }.fetchOne(db) })
    let context = PlaceQueryContext(vocabulary: .empty, labelIDs: [:], memberships: [:])
    let initialEvaluation = PlaceLensEvaluation(lens: lens, shelves: [shelf], places: [place], context: context)
    #expect(initialEvaluation.shelves.first?.state == .broken([.missingLabel(deletedLabelID)]))

    let editor = PlaceQuerySheetModel(target: .shelf(lens.id, shelf.id), rawQuery: shelf.query,
      title: shelf.title, scope: [place], context: context)
    editor.remove(.missingLabel(deletedLabelID))
    try #expect(await editor.save(using: lensModel) == nil)

    let repairedShelf = try #require(await database.read { db in try PlaceLensShelf.find(shelf.id).fetchOne(db) })
    let repairedEvaluation = PlaceLensEvaluation(lens: lens, shelves: [repairedShelf], places: [place], context: context)
    #expect(repairedEvaluation.shelves.first?.state == .places([place]))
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
