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

  @Test func listWordsMatchOnlyExistingCuisineAndNeighborhoodLabels() {
    let householdID = UUID(), now = Date(timeIntervalSince1970: 1)
    let cuisine = PlaceFacet(id: UUID(), householdID: householdID, name: "Cuisine", seedKey: .cuisine,
      position: 0, createdAt: now, updatedAt: now)
    let neighborhood = PlaceFacet(id: UUID(), householdID: householdID, name: "Neighborhood", seedKey: .neighborhood,
      position: 1, createdAt: now, updatedAt: now)
    let labels = [
      PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Sichuan", createdAt: now, updatedAt: now),
      PlaceLabel(id: UUID(), householdID: householdID, facetID: neighborhood.id, name: "Williamsburg", createdAt: now, updatedAt: now)
    ]
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [cuisine, neighborhood], labels: labels, assignments: [])
    let entry = PlaceListEntry(id: UUID(), listID: UUID(), placeID: UUID(), rank: 1, nameAsListed: "Sample",
      detailsAsListed: "Sichuan, Noodles · $ · Williamsburg", firstSeenOn: now, createdAt: now, updatedAt: now)

    let suggestions = LabelSuggestions.matchListWords([entry], vocabulary: vocabulary)

    #expect(suggestions.compactMap { if case let .existing(id) = $0.value { id } else { nil } } == labels.map(\.id))
  }

  @Test func combiningKeepsMapFirstDropsAssignedAndCollapsesDuplicates() {
    let householdID = UUID(), now = Date(timeIntervalSince1970: 1)
    let facet = PlaceFacet(id: UUID(), householdID: householdID, name: "Neighborhood", seedKey: .neighborhood,
      position: 0, createdAt: now, updatedAt: now)
    let label = PlaceLabel(id: UUID(), householdID: householdID, facetID: facet.id, name: "Williamsburg", createdAt: now, updatedAt: now)
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [facet], labels: [label], assignments: [])
    let map = LabelSuggestion(facetID: facet.id, value: .existing(label.id), source: .map)
    let model = LabelSuggestion(facetID: facet.id, value: .new(name: "Williamsburg", closest: nil), source: .model)

    #expect(LabelSuggestions.combine(map: [map], list: [], model: [model], assigned: [], vocabulary: vocabulary) == [map])
    #expect(LabelSuggestions.combine(map: [map], list: [], model: [], assigned: [label.id], vocabulary: vocabulary).isEmpty)
  }

  @Test func nycNeighborhoodLookupUsesBundledResidentialAreas() {
    #expect(NYCNeighborhoods.name(at: 40.718, longitude: -73.956) == "Williamsburg")
    #expect(NYCNeighborhoods.name(at: 40.7812, longitude: -73.9665) == nil)
    #expect(NYCNeighborhoods.name(at: 40.7359, longitude: -74.1724) == nil)
    #expect(NYCNeighborhoods.name(at: 40.688, longitude: -73.943) == "Bedford-Stuyvesant")
    #expect(NYCNeighborhoods.resourceByteCount < 1_000_000)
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
