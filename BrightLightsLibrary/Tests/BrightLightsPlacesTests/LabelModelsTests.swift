import BrightLightsPlaces
import BrightLightsSchema
import BrightLightsExtraction
import Dependencies
import DependenciesTestSupport
import Foundation
import LLMClientKit
import SQLiteData
import MapPlacesKit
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

  @Test func pickerChoosingModeEditsOnlyItsSetAndKeepsOneNeighborhood() async throws {
    let household = Household(id: UUID()), now = Date(timeIntervalSince1970: 1)
    let neighborhood = PlaceFacet(id: UUID(), householdID: household.id, name: "Neighborhood", seedKey: .neighborhood,
      position: 0, createdAt: now, updatedAt: now)
    let cuisine = PlaceFacet(id: UUID(), householdID: household.id, name: "Cuisine", seedKey: .cuisine,
      position: 1, createdAt: now, updatedAt: now)
    let williamsburg = PlaceLabel(id: UUID(), householdID: household.id, facetID: neighborhood.id,
      name: "Williamsburg", createdAt: now, updatedAt: now)
    let greenpoint = PlaceLabel(id: UUID(), householdID: household.id, facetID: neighborhood.id,
      name: "Greenpoint", createdAt: now, updatedAt: now)
    let cheap = PlaceLabel(id: UUID(), householdID: household.id, name: "cheap eats", createdAt: now, updatedAt: now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceFacet.insert { PlaceFacet.Draft(neighborhood); PlaceFacet.Draft(cuisine) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(williamsburg); PlaceLabel.Draft(greenpoint); PlaceLabel.Draft(cheap) }.execute(db)
    }
    let vocabulary = PlaceVocabulary.make(householdID: household.id,
      facets: [neighborhood, cuisine], labels: [williamsburg, greenpoint, cheap], assignments: [])
    let model = LabelPickerModel(householdID: household.id, chosenIDs: [williamsburg.id, cheap.id])

    await model.toggle(greenpoint.id, facetID: neighborhood.id, vocabulary: vocabulary, authorID: nil, isAssigned: false)
    await model.toggle(cheap.id, facetID: nil, vocabulary: vocabulary, authorID: nil, isAssigned: true)
    model.searchText = "new loose"
    let createdID = try #require(await model.create(name: model.searchText, facetID: nil,
      vocabulary: vocabulary, authorID: nil))

    #expect(model.chosenIDs == [greenpoint.id, createdID])
    let persisted = try await database.read { db in
      (try PlaceLabelAssignment.fetchAll(db), try PlaceLabel.find(createdID).fetchOne(db))
    }
    #expect(persisted.0.isEmpty)
    #expect(persisted.1?.name == "new loose")
  }

  @Test func importPreviewDeduplicatesRowsForTheSameMapPlaceAndReusesNeighborhoodLookup() {
    let mapPlace = MapPlace(id: UUID(), name: "Same Cafe", latitude: 40.718, longitude: -73.956,
      mapItemIdentifier: "same-map-place")
    let extraction = ListExtractionResult(entries: [
      ExtractedListEntry(rank: 1, name: "Same Cafe"),
      ExtractedListEntry(rank: 2, name: "Same Cafe, second listing")
    ], rung: .itemList)
    let matching = ListMatchingResult(matches: [.matched(mapPlace), .matched(mapPlace)], throttleRetries: 0)
    let model = ListImportModel(extraction: extraction, matching: matching, pageURL: "https://example.com/list")

    #expect(model.placesForLabelPreview(householdID: UUID()).count == 1)
    #expect(model.neighborhoodName(for: model.incoming.rows[0].id) == "Williamsburg")
    #expect(model.neighborhoodName(at: mapPlace.latitude, longitude: mapPlace.longitude) == "Williamsburg")
    // A saved place's stored point needn't be any row's match; the preview still names it.
    #expect(model.neighborhoodName(at: 40.7295, longitude: -73.9545) == "Greenpoint")
  }

  @Test func listWordsMatchOnlyExistingCuisineAndNeighborhoodLabels() {
    let householdID = UUID(), now = Date(timeIntervalSince1970: 1)
    let cuisine = PlaceFacet(id: UUID(), householdID: householdID, name: "Cuisine", seedKey: .cuisine,
      position: 0, createdAt: now, updatedAt: now)
    let neighborhood = PlaceFacet(id: UUID(), householdID: householdID, name: "Neighborhood", seedKey: .neighborhood,
      position: 1, createdAt: now, updatedAt: now)
    let labels = [
      PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Sichuan", createdAt: now, updatedAt: now),
      PlaceLabel(id: UUID(), householdID: householdID, facetID: neighborhood.id, name: "Williamsburg", createdAt: now, updatedAt: now),
      PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Cantonese", createdAt: now, updatedAt: now)
    ]
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [cuisine, neighborhood], labels: labels, assignments: [])
    let entry = PlaceListEntry(id: UUID(), listID: UUID(), placeID: UUID(), rank: 1, nameAsListed: "Sample",
      detailsAsListed: "Sichuan, Noodles · $ · Williamsburg", firstSeenOn: now, createdAt: now, updatedAt: now)
    let crowdEntry = PlaceListEntry(id: UUID(), listID: UUID(), placeID: UUID(), rank: nil,
      nameAsListed: "Crowd Sample", detailsAsListed: "Soup 4+ · Cantonese", firstSeenOn: now,
      createdAt: now, updatedAt: now, mentions: 6)

    let suggestions = LabelSuggestions.matchListWords([entry, crowdEntry], vocabulary: vocabulary)

    // An uncounted dish named "Cantonese" matches an existing label; a crowd entry's dishes are never suggested.
    #expect(suggestions.compactMap { if case let .existing(id) = $0.value { id } else { nil } } == labels.prefix(2).map(\.id))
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

  @Test func labelSuggesterUsesVocabularyAndParsesFacetAndLooseLabels() async throws {
    let householdID = UUID(), now = Date(timeIntervalSince1970: 1)
    let cuisine = PlaceFacet(id: UUID(), householdID: householdID, name: "Cuisine", seedKey: .cuisine,
      position: 0, createdAt: now, updatedAt: now)
    let creme = PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Crème Brûlée",
      createdAt: now, updatedAt: now)
    let sichuan = PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Sichuan",
      createdAt: now, updatedAt: now)
    let takeout = PlaceLabel(id: UUID(), householdID: householdID, name: "takeout", createdAt: now, updatedAt: now)
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [cuisine], labels: [creme, sichuan, takeout], assignments: [])
    let entry = PlaceListEntry(id: UUID(), listID: UUID(), placeID: UUID(), rank: 1, nameAsListed: "Sample",
      detailsAsListed: "Sichuan noodles", blurb: String(repeating: "a", count: 650), firstSeenOn: now, createdAt: now, updatedAt: now)
    let place = Place(id: UUID(), householdID: householdID, name: "Sample Dumpling House", latitude: 40.7,
      longitude: -74.1, address: "123 Sample Street", kind: .food, meals: Meals([.dinner]), note: "Try the soup")
    let recorder = ModelRequestRecorder()
    let response = #"{"labels":[{"facet":"cUiSiNe","name":"CREME BRULEE"},{"facet":"Cuisine","name":"Sichua"},{"facet":"Cuisine","name":"No Relation"},{"facet":"invented","name":"Dropped"},{"facet":"","name":"TAKEOUT"},{"facet":"","name":"dumplings"}]}"#

    let suggestions = await withDependencies {
      $0.labelSuggester = LabelSuggester.liveValue
      $0.modelClient = StubModelClient { request in
        await recorder.record(request)
        return ModelResponse(text: response)
      }
    } operation: {
      @Dependency(\.labelSuggester) var suggester
      return await suggester(.init(place: place, entries: [entry], neighborhood: "Williamsburg", vocabulary: vocabulary))
    }

    let request = try #require(await recorder.firstRequest())
    #expect(request.tier == .frontierPreferred)
    #expect(request.system?.contains("at most six") == true)
    #expect(request.messages.first?.text.contains("Sample Dumpling House") == true)
    #expect(request.messages.first?.text.contains("Try the soup") == true)
    #expect(request.messages.first?.text.contains("Sichuan noodles") == true)
    #expect(request.messages.first?.text.contains(String(repeating: "a", count: 601)) == false)
    if case let .jsonSchema(name, _, _) = request.responseFormat { #expect(name == "place_labels") }
    else { Issue.record("Expected place_labels JSON schema") }
    #expect(suggestions.count == 5)
    #expect(suggestions.contains { $0.value == .existing(creme.id) })
    #expect(suggestions.contains { $0.value == .existing(takeout.id) })
    #expect(suggestions.contains { if case let .new(name, closest) = $0.value { name == "Sichua" && closest == sichuan.id } else { false } })
    #expect(suggestions.contains { if case let .new(name, closest) = $0.value { name == "No Relation" && closest == nil } else { false } })
    #expect(suggestions.contains { if case let .new(name, _) = $0.value { name == "dumplings" } else { false } })
  }

  @Test func malformedModelJSONProducesNoSuggestions() async {
    let householdID = UUID()
    let vocabulary = PlaceVocabulary.empty
    let place = Place(id: UUID(), householdID: householdID, name: "Sample", latitude: 40.7, longitude: -74.1)
    let suggestions = await withDependencies {
      $0.labelSuggester = LabelSuggester.liveValue
      $0.modelClient = StubModelClient.constant("not JSON")
    } operation: {
      @Dependency(\.labelSuggester) var suggester
      return await suggester(.init(place: place, entries: [], neighborhood: nil, vocabulary: vocabulary))
    }
    #expect(suggestions.isEmpty)
  }

  @Test func gathererSkipsTheModelWithoutAFrontierKey() async {
    let householdID = UUID(), now = Date(timeIntervalSince1970: 1)
    let neighborhood = PlaceFacet(id: UUID(), householdID: householdID, name: "Neighborhood", seedKey: .neighborhood,
      position: 0, createdAt: now, updatedAt: now)
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [neighborhood], labels: [], assignments: [])
    let place = Place(id: UUID(), householdID: householdID, name: "Sample", latitude: 40.718, longitude: -73.956)
    let calls = AsyncCounter()

    let suggestions = await withDependencies {
      $0.apiKeyStore = APIKeyStore(read: { _ in nil }, write: { _, _ in })
      $0.labelSuggester = LabelSuggester { _ in await calls.increment(); return [] }
    } operation: {
      await LabelSuggestionGatherer().gather(.init(input: .init(place: place, entries: [],
        neighborhood: "Williamsburg", vocabulary: vocabulary), assigned: []))
    }

    #expect(suggestions.count == 1)
    #expect(await calls.value == 0)
  }

  @Test func detailSuggestionsRunOnceAndAcceptExistingBeforeNew() async throws {
    let household = Household(id: UUID())
    let place = Place(id: UUID(), householdID: household.id, name: "Sample Dumpling House", latitude: 40.7, longitude: -74.1)
    let second = Place(id: UUID(), householdID: household.id, name: "Second Place", latitude: 40.7, longitude: -74.1)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let cuisine = PlaceFacet(id: PlaceFacet.seededID(householdID: household.id, seed: .cuisine), householdID: household.id,
      name: "Cuisine", seedKey: .cuisine, position: 0, createdAt: now, updatedAt: now)
    let existing = PlaceLabel(id: PlaceLabel.id(householdID: household.id, facetID: cuisine.id,
      normalizedName: PlaceLabel.normalized("Sichuan")), householdID: household.id, facetID: cuisine.id,
      name: "Sichuan", createdAt: now, updatedAt: now)
    let list = PlaceList(id: UUID(), householdID: household.id, title: "Sample list", pageURL: "https://example.test/list",
      importedAt: now, createdAt: now, updatedAt: now)
    let entry = PlaceListEntry(id: UUID(), listID: list.id, placeID: place.id, rank: 1, nameAsListed: place.name,
      detailsAsListed: "Sichuan", firstSeenOn: now, createdAt: now, updatedAt: now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      try Place.insert { Place.Draft(second) }.execute(db)
      try PlaceFacet.insert { PlaceFacet.Draft(cuisine) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(existing) }.execute(db)
      try PlaceList.insert { PlaceList.Draft(list) }.execute(db)
      try PlaceListEntry.insert { PlaceListEntry.Draft(entry) }.execute(db)
      try PlaceLabelOperations.assign(labelID: existing.id, to: second.id, authorID: nil, now: now, in: db)
    }
    let calls = AsyncCounter()

    let result = await withDependencies {
      $0.apiKeyStore = APIKeyStore(read: { _ in "configured" }, write: { _, _ in })
      $0.labelSuggester = LabelSuggester { _ in
        await calls.increment()
        return [LabelSuggestion(facetID: cuisine.id, value: .new(name: "Soup Dumplings", closest: nil), source: .model)]
      }
    } operation: {
      let model = PlaceLabelSuggestionsModel()
      await model.load(placeID: place.id)
      await model.load(placeID: place.id)
      let initial = model.suggestions(for: place.id)
      await model.acceptExisting(placeID: place.id, authorID: nil)
      if let newSuggestion = initial.first(where: { if case .new = $0.value { true } else { false } }) {
        await model.accept(newSuggestion, placeID: place.id, authorID: nil)
      }
      await model.load(placeID: second.id)
      return model.suggestions(for: place.id)
    }

    #expect(await calls.value == 1)
    #expect(result.isEmpty)
    let saved = try await database.read { db in
      let assignments = try PlaceLabelAssignment.where { $0.placeID.eq(place.id) }.fetchAll(db)
      return try assignments.compactMap { try PlaceLabel.find($0.labelID).fetchOne(db)?.name }.sorted()
    }
    #expect(saved == ["Sichuan", "Soup Dumplings"])
  }

  @Test func neighborhoodAcceptanceReplacesThePreviousFacetLabel() async throws {
    let household = Household(id: UUID()), now = Date(timeIntervalSince1970: 1_800_000_000)
    let place = Place(id: UUID(), householdID: household.id, name: "Sample", latitude: 40.718, longitude: -73.956)
    let facet = PlaceFacet(id: PlaceFacet.seededID(householdID: household.id, seed: .neighborhood),
      householdID: household.id, name: "Neighborhood", seedKey: .neighborhood, position: 0, createdAt: now, updatedAt: now)
    let old = PlaceLabel(id: PlaceLabel.id(householdID: household.id, facetID: facet.id,
      normalizedName: PlaceLabel.normalized("Greenpoint")), householdID: household.id, facetID: facet.id,
      name: "Greenpoint", createdAt: now, updatedAt: now)
    let new = PlaceLabel(id: PlaceLabel.id(householdID: household.id, facetID: facet.id,
      normalizedName: PlaceLabel.normalized("Williamsburg")), householdID: household.id, facetID: facet.id,
      name: "Williamsburg", createdAt: now, updatedAt: now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      try PlaceFacet.insert { PlaceFacet.Draft(facet) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(old) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(new) }.execute(db)
      try PlaceLabelOperations.assign(labelID: old.id, to: place.id, authorID: nil, now: now, in: db)
    }

    await PlaceLabelSuggestionsModel().accept(
      LabelSuggestion(facetID: facet.id, value: .existing(new.id), source: .map), placeID: place.id, authorID: nil)

    let assignedNames = try await database.read { db in
      let assignments = try PlaceLabelAssignment.where { $0.placeID.eq(place.id) }.fetchAll(db)
      return try assignments.compactMap { try PlaceLabel.find($0.labelID).fetchOne(db)?.name }
    }
    #expect(assignedNames == ["Williamsburg"])
  }

  @Test func labelingPassUsesCoverageOrderingAndReusesOnePlacePrefetch() async throws {
    let household = Household(id: UUID()), now = Date(timeIntervalSince1970: 1_800_000_000)
    let alpha = Place(id: UUID(), householdID: household.id, name: "Alpha", latitude: 40.7, longitude: -74.1)
    let zulu = Place(id: UUID(), householdID: household.id, name: "Zulu", latitude: 40.7, longitude: -74.1)
    let notForUs = Place(id: UUID(), householdID: household.id, name: "Not For Us", latitude: 40.7, longitude: -74.1,
      standing: .notForUs)
    let assigned = Place(id: UUID(), householdID: household.id, name: "Assigned", latitude: 40.7, longitude: -74.1)
    let facet = PlaceFacet(id: PlaceFacet.seededID(householdID: household.id, seed: .cuisine), householdID: household.id,
      name: "Cuisine", seedKey: .cuisine, position: 0, createdAt: now, updatedAt: now)
    let label = PlaceLabel(id: PlaceLabel.id(householdID: household.id, facetID: facet.id,
      normalizedName: PlaceLabel.normalized("Sichuan")), householdID: household.id, facetID: facet.id,
      name: "Sichuan", createdAt: now, updatedAt: now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      for place in [alpha, zulu, notForUs, assigned] { try Place.insert { Place.Draft(place) }.execute(db) }
      try PlaceFacet.insert { PlaceFacet.Draft(facet) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(label) }.execute(db)
      try PlaceLabelOperations.assign(labelID: label.id, to: assigned.id, authorID: nil, now: now, in: db)
    }
    let calls = PlaceCallGate(heldPlaceName: "Zulu")

    let result = await withDependencies {
      $0.apiKeyStore = APIKeyStore(read: { _ in "configured" }, write: { _, _ in })
      $0.labelSuggester = LabelSuggester { input in
        await calls.recordAndWait(input.place.name)
        return []
      }
    } operation: { @MainActor in
      let model = LabelingPassModel(householdID: household.id)
      await model.start()
      await calls.waitForHeldCall()
      let advance = Task { await model.next() }
      while model.index == 0 { await Task.yield() }
      await calls.release()
      await advance.value
      return (model.places.map(\.name), model.place?.name, model.isFinished)
    }

    #expect(result.0 == ["Alpha", "Zulu"])
    #expect(result.1 == "Zulu")
    #expect(!result.2)
    #expect(await calls.count(for: "Alpha") == 1)
    #expect(await calls.count(for: "Zulu") == 1)
    let places = try await database.read { db in try Place.fetchAll(db) }
    let assignments = try await database.read { db in try PlaceLabelAssignment.fetchAll(db) }
    #expect(PlaceLabelSuggestionOperations.unlabeledPlaces(places, assignments: assignments, householdID: household.id).count == 2)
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

  @Test func namePromptNamesEachDestinationAndAction() {
    let facetID = UUID()
    #expect(LabelsSettingsModel.namePrompt(for: .createFacet) == .init(title: "New facet", buttonTitle: "Add"))
    #expect(LabelsSettingsModel.namePrompt(for: .renameFacet(facetID)) == .init(title: "Rename facet", buttonTitle: "Rename"))
    #expect(LabelsSettingsModel.namePrompt(for: .createLabel(facetID: facetID), facetName: "Cuisine")
      == .init(title: "New label in Cuisine", buttonTitle: "Add"))
    #expect(LabelsSettingsModel.namePrompt(for: .createLabel(facetID: nil))
      == .init(title: "New loose label", buttonTitle: "Add"))
    #expect(LabelsSettingsModel.namePrompt(for: .renameLabel(facetID)) == .init(title: "Rename label", buttonTitle: "Rename"))
    #expect(LabelsSettingsModel.namePrompt(for: .createLabel(facetID: facetID)) == nil)
    #expect(LabelsSettingsModel.namePrompt(for: .deleteLabel(facetID)) == nil)
  }
}

private actor ModelRequestRecorder {
  private var requests: [ModelRequest] = []
  func record(_ request: ModelRequest) { requests.append(request) }
  func firstRequest() -> ModelRequest? { requests.first }
}

private actor AsyncCounter {
  private(set) var value = 0
  func increment() { value += 1 }
}

private actor PlaceCallGate {
  private let heldPlaceName: String
  private var calls: [String: Int] = [:]
  private var heldCallCount = 0
  private var startedContinuation: CheckedContinuation<Void, Never>?
  private var releaseContinuations: [CheckedContinuation<Void, Never>] = []
  private var released = false

  init(heldPlaceName: String) { self.heldPlaceName = heldPlaceName }

  func recordAndWait(_ placeName: String) async {
    calls[placeName, default: 0] += 1
    guard placeName == heldPlaceName else { return }
    heldCallCount += 1
    startedContinuation?.resume()
    startedContinuation = nil
    guard !released else { return }
    await withCheckedContinuation { releaseContinuations.append($0) }
  }

  func waitForHeldCall() async {
    guard heldCallCount == 0 else { return }
    await withCheckedContinuation { startedContinuation = $0 }
  }

  func release() {
    released = true
    releaseContinuations.forEach { $0.resume() }
    releaseContinuations = []
  }

  func count(for placeName: String) -> Int { calls[placeName, default: 0] }
}
