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
struct LabelModelsTests {
  @Dependency(\.defaultDatabase) private var database

  @Test func pickerSearchAndCreateVisibilityUseNormalizedVocabulary() {
    let householdID = UUID()
    let now = Date(timeIntervalSince1970: 1)
    let facet = PlaceFacet(id: UUID(), householdID: householdID, name: "Cuisine", position: 0, createdAt: now, updatedAt: now)
    let label = PlaceLabel(id: UUID(), householdID: householdID, facetID: facet.id, name: "Sichuan", createdAt: now, updatedAt: now)
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [facet], labels: [label], assignments: [])
    let model = LabelPickerModel(placeID: UUID(), householdID: householdID)
    model.searchText = "  SICH "
    #expect(model.labels(in: vocabulary, facetID: facet.id).map(\.id) == [label.id])
    #expect(model.shouldOfferCreate(in: vocabulary, scopeFacetID: nil))
    model.searchText = "sichuan"
    #expect(!model.shouldOfferCreate(in: vocabulary, scopeFacetID: facet.id))
    #expect(!model.shouldOfferCreate(in: vocabulary, scopeFacetID: nil))
    model.searchText = " noodles! "
    #expect(model.shouldOfferCreate(in: vocabulary, scopeFacetID: nil))
    #expect(!model.shouldOfferCreate(in: vocabulary, scopeFacetID: UUID()))
  }

  @Test func labelRenameConflictRoutesToMergeOffer() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 10)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let facet = try PlaceLabelOperations.createFacet(name: "Cuisine", householdID: household.id, now: now, id: UUID(), in: db)
      _ = try PlaceLabelOperations.createLabel(name: "Sichuan", facetID: facet.id, householdID: household.id, now: now, id: UUID.init, in: db)
      _ = try PlaceLabelOperations.createLabel(name: "Noodles", facetID: facet.id, householdID: household.id, now: now, id: UUID.init, in: db)
    }
    let labels = try await database.read { db in try PlaceLabel.fetchAll(db) }
    let source = try #require(labels.first(where: { $0.name == "Noodles" }))
    let target = try #require(labels.first(where: { $0.name == "Sichuan" }))
    let model = LabelsSettingsModel(householdID: household.id)

    await model.renameLabel(source.id, to: " sichuan ")

    #expect(model.destination == .nameTaken(source: source.id, target: target.id))
    #expect(model.errorMessage == nil)
    await model.mergeLabel(source.id, into: target.id)
    #expect(try await database.read { db in try PlaceLabel.find(source.id).fetchOne(db) } == nil)
  }
}
