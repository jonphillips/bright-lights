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
}
