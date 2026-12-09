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

  @Test func newLensCreatesInEditModeAndDoneLeavesIt() async throws {
    let household = Household(id: UUID())
    try await database.write { db in try Household.insert { Household.Draft(household) }.execute(db) }
    let model = LensModel()
    model.newLensButtonTapped()
    #expect(model.destination == .newLens)

    let lens = try await model.create(householdID: household.id, name: "Dinner", query: PlaceQuery(kinds: [.food]))

    #expect(model.isEditing)
    #expect(model.destination == nil)
    #expect(try await database.read { db in try PlaceLens.find(lens.id).fetchOne(db)?.name } == "Dinner")
    model.doneButtonTapped()
    #expect(!model.isEditing)
    model.editButtonTapped()
    #expect(model.isEditing)
  }

  @Test func addingSuggestionAndRemovingBrokenShelfUseTheModel() async throws {
    let household = Household(id: UUID())
    try await database.write { db in try Household.insert { Household.Draft(household) }.execute(db) }
    let model = LensModel()
    let lens = try await model.create(householdID: household.id, name: "Food", query: PlaceQuery(kinds: [.food]))
    let missingLabelID = UUID()
    let suggestedQuery = PlaceQuery(labelIDs: [missingLabelID])

    try await model.addShelf(lensID: lens.id, query: suggestedQuery)
    let inserted = try await database.read { db in try PlaceLensShelf.where { $0.lensID.eq(lens.id) }.fetchAll(db) }
    #expect(inserted.count == 1)
    let context = PlaceQueryContext(vocabulary: .empty, labelIDs: [:], memberships: [:])
    let evaluation = PlaceLensEvaluation(lens: lens, shelves: inserted, places: [], context: context)
    #expect(evaluation.shelves.first?.state == .broken([.missingLabel(missingLabelID)]))

    try await model.removeShelf(id: try #require(inserted.first?.id))
    #expect(try await database.read { db in try PlaceLensShelf.where { $0.lensID.eq(lens.id) }.fetchAll(db).isEmpty })
  }
}
