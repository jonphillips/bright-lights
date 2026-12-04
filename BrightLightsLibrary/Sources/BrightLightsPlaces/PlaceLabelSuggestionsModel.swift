import BrightLightsSchema
import Dependencies
import Foundation
import LLMClientKit
import Observation
import SQLiteData

@MainActor
@Observable
public final class PlaceLabelSuggestionsModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  @ObservationIgnored @Dependency(\.labelSuggester) private var suggester
  @ObservationIgnored @Dependency(\.apiKeyStore) private var apiKeyStore

  private(set) var suggestionsByPlace: [UUID: [LabelSuggestion]] = [:]
  private(set) var suggestingPlaceIDs = Set<UUID>()
  public private(set) var errorMessage: String?
  public func clearError() { errorMessage = nil }
  private var attempted = Set<UUID>()
  public init() {}
  public func suggestions(for placeID: UUID) -> [LabelSuggestion] { suggestionsByPlace[placeID, default: []] }
  public func isSuggesting(placeID: UUID) -> Bool { suggestingPlaceIDs.contains(placeID) }

  public func load(placeID: UUID) async {
    guard attempted.insert(placeID).inserted else { return }
    do {
      let loaded = try await database.read { db -> (LabelSuggester.Input, Set<UUID>)? in
        guard let place = try Place.find(placeID).fetchOne(db) else { return nil }
        let vocabulary = try PlaceVocabulary.read(householdID: place.householdID, in: db)
        let assignments = try PlaceLabelAssignment.where { $0.placeID.eq(placeID) }.fetchAll(db)
        let assigned = Set(assignments.compactMap { vocabulary.survivorIDs[$0.labelID] })
        let entries = try PlaceListEntry.where { $0.placeID.eq(placeID) && $0.leftOn.is(nil) }.fetchAll(db)
        let neighborhood = NYCNeighborhoods.name(at: place.latitude, longitude: place.longitude)
        return (LabelSuggester.Input(place: place, entries: entries, neighborhood: neighborhood, vocabulary: vocabulary), assigned)
      }
      guard let (input, assigned) = loaded else { return }
      let local = LabelSuggestions.matchListWords(input.entries, vocabulary: input.vocabulary)
      let hasNeighborhood = assigned.contains { id in
        input.vocabulary.facets.first(where: { $0.seedKey == .neighborhood })?.labels.contains(where: { $0.id == id }) == true
      }
      let map = hasNeighborhood ? [] : (LabelSuggestions.neighborhood(name: input.neighborhood, vocabulary: input.vocabulary).map { [$0] } ?? [])
      let hasFrontier = FrontierResolver().resolve(isConfigured: { apiKeyStore.key($0) != nil }) != nil
      suggestionsByPlace[placeID] = LabelSuggestions.combine(map: map, list: local, model: [], assigned: assigned, vocabulary: input.vocabulary)
      if assigned.isEmpty && hasFrontier { suggestingPlaceIDs.insert(placeID) }
      let model = assigned.isEmpty && hasFrontier ? await suggester(input) : []
      suggestingPlaceIDs.remove(placeID)
      if !model.isEmpty {
        suggestionsByPlace[placeID] = LabelSuggestions.combine(map: map, list: local, model: model, assigned: assigned, vocabulary: input.vocabulary)
      }
    } catch { suggestingPlaceIDs.remove(placeID); errorMessage = error.localizedDescription }
  }

  public func accept(_ suggestion: LabelSuggestion, placeID: UUID, authorID: UUID?) async {
    do {
      let now = dateNow, generatedID = uuid()
      try await database.write { db in
        let labelID: UUID
        switch suggestion.value {
        case let .existing(id): labelID = id
        case let .new(name, _):
          guard let place = try Place.find(placeID).fetchOne(db) else { return }
          labelID = try PlaceLabelOperations.createLabel(name: name, facetID: suggestion.facetID,
            householdID: place.householdID, now: now, id: { generatedID }, in: db).id
        }
        if let facetID = suggestion.facetID,
          try PlaceFacet.find(facetID).fetchOne(db)?.seedKey == .neighborhood {
          try PlaceLabelOperations.assign(labelID: labelID, to: placeID, replacingFacet: facetID,
            authorID: authorID, now: now, in: db)
        } else {
          try PlaceLabelOperations.assign(labelID: labelID, to: placeID, authorID: authorID, now: now, in: db)
        }
      }
      suggestionsByPlace[placeID, default: []].removeAll { $0.id == suggestion.id }
      errorMessage = nil
    } catch { errorMessage = error.localizedDescription }
  }

  public func acceptExisting(placeID: UUID, authorID: UUID?) async {
    for suggestion in suggestions(for: placeID) {
      if case .existing = suggestion.value { await accept(suggestion, placeID: placeID, authorID: authorID) }
    }
  }
}

@MainActor
@Observable
public final class LabelingPassModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.labelSuggester) private var suggester
  @ObservationIgnored @Dependency(\.apiKeyStore) private var apiKeyStore
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  public private(set) var places: [Place] = []
  public private(set) var index = 0
  public private(set) var suggestions: [LabelSuggestion] = []
  public private(set) var errorMessage: String?
  public func clearError() { errorMessage = nil }
  public private(set) var vocabulary = PlaceVocabulary.empty
  public private(set) var nextPlace: Place?
  private var prefetchedID: UUID?
  private var prefetchedSuggestions: [LabelSuggestion] = []
  private var prefetchTask: Task<Void, Never>?
  public private(set) var isFinished = false
  public private(set) var isLoading = false
  public var place: Place? { places.indices.contains(index) ? places[index] : nil }
  public init(householdID: UUID) { self.householdID = householdID }
  private let householdID: UUID

  public func start() async {
    do {
      places = try await database.read { db in
        let assignments = try PlaceLabelAssignment.fetchAll(db)
        let assigned = Set(assignments.map(\.placeID))
        return try Place.where { $0.householdID.eq(self.householdID) }
          .fetchAll(db)
          .filter { !assigned.contains($0.id) && $0.standing != .notForUs }
          .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
      }
      index = 0
      await loadCurrent()
    } catch { isFinished = true; errorMessage = error.localizedDescription }
  }

  public func loadCurrent() async {
    guard let place else { isFinished = true; return }
    isLoading = true
    defer { isLoading = false }
    do {
      if prefetchedID == place.id {
        suggestions = prefetchedSuggestions
        prefetchedID = nil
        prefetchedSuggestions = []
        schedulePrefetch()
        return
      }
      let loaded = try await database.read { db -> (LabelSuggester.Input, Set<UUID>) in
        let vocabulary = try PlaceVocabulary.read(householdID: place.householdID, in: db)
        let entries = try PlaceListEntry.where { $0.placeID.eq(place.id) && $0.leftOn.is(nil) }.fetchAll(db)
        let assigned = Set((try PlaceLabelAssignment.where { $0.placeID.eq(place.id) }.fetchAll(db)).map(\.labelID))
        let neighborhood = NYCNeighborhoods.name(at: place.latitude, longitude: place.longitude)
        return (LabelSuggester.Input(place: place, entries: entries, neighborhood: neighborhood, vocabulary: vocabulary), assigned)
      }
      let (input, assigned) = loaded
      vocabulary = input.vocabulary
      let local = LabelSuggestions.matchListWords(input.entries, vocabulary: input.vocabulary)
      let hasNeighborhood = assigned.contains { id in
        input.vocabulary.facets.first(where: { $0.seedKey == .neighborhood })?.labels.contains(where: { $0.id == id }) == true
      }
      let map = hasNeighborhood ? [] : (LabelSuggestions.neighborhood(name: input.neighborhood, vocabulary: input.vocabulary).map { [$0] } ?? [])
      let hasFrontier = FrontierResolver().resolve(isConfigured: { apiKeyStore.key($0) != nil }) != nil
      suggestions = LabelSuggestions.combine(map: map, list: local, model: [], assigned: assigned, vocabulary: input.vocabulary)
      let model = assigned.isEmpty && hasFrontier ? await suggester(input) : []
      if !model.isEmpty {
        suggestions = LabelSuggestions.combine(map: map, list: local, model: model, assigned: assigned, vocabulary: input.vocabulary)
      }
      schedulePrefetch()
    } catch { suggestions = []; errorMessage = error.localizedDescription }
  }

  public func next() async {
    index += 1
    if index >= places.count { isFinished = true; suggestions = []; return }
    suggestions = []
    prefetchTask?.cancel()
    await loadCurrent()
  }

  private func schedulePrefetch() {
    guard places.indices.contains(index + 1), prefetchedID == nil, prefetchTask == nil else { return }
    let candidate = places[index + 1]
    prefetchTask = Task { [weak self] in
      await self?.prefetch(candidate)
    }
  }

  private func prefetch(_ place: Place) async {
    defer { prefetchTask = nil }
    do {
      let loaded = try await database.read { db -> (LabelSuggester.Input, Set<UUID>) in
        let vocabulary = try PlaceVocabulary.read(householdID: place.householdID, in: db)
        let entries = try PlaceListEntry.where { $0.placeID.eq(place.id) && $0.leftOn.is(nil) }.fetchAll(db)
        let assigned = Set((try PlaceLabelAssignment.where { $0.placeID.eq(place.id) }.fetchAll(db)).map(\.labelID))
        let neighborhood = NYCNeighborhoods.name(at: place.latitude, longitude: place.longitude)
        return (LabelSuggester.Input(place: place, entries: entries, neighborhood: neighborhood, vocabulary: vocabulary), assigned)
      }
      guard !Task.isCancelled else { return }
      let (input, assigned) = loaded
      let list = LabelSuggestions.matchListWords(input.entries, vocabulary: input.vocabulary)
      let hasNeighborhood = assigned.contains { id in
        input.vocabulary.facets.first(where: { $0.seedKey == .neighborhood })?.labels.contains(where: { $0.id == id }) == true
      }
      let map = hasNeighborhood ? [] : (LabelSuggestions.neighborhood(name: input.neighborhood, vocabulary: input.vocabulary).map { [$0] } ?? [])
      let hasFrontier = FrontierResolver().resolve(isConfigured: { apiKeyStore.key($0) != nil }) != nil
      let model = assigned.isEmpty && hasFrontier ? await suggester(input) : []
      guard !Task.isCancelled else { return }
      prefetchedID = place.id
      prefetchedSuggestions = LabelSuggestions.combine(map: map, list: list, model: model, assigned: assigned, vocabulary: input.vocabulary)
      vocabulary = input.vocabulary
    } catch { errorMessage = error.localizedDescription }
  }

  public func accept(_ suggestion: LabelSuggestion, authorID: UUID?) async {
    guard let place else { return }
    do {
      let now = dateNow, generatedID = uuid()
      try await database.write { db in
        let labelID: UUID
        switch suggestion.value {
        case let .existing(id): labelID = id
        case let .new(name, _):
          labelID = try PlaceLabelOperations.createLabel(name: name, facetID: suggestion.facetID,
            householdID: place.householdID, now: now, id: { generatedID }, in: db).id
        }
        if let facetID = suggestion.facetID, try PlaceFacet.find(facetID).fetchOne(db)?.seedKey == .neighborhood {
          try PlaceLabelOperations.assign(labelID: labelID, to: place.id, replacingFacet: facetID,
            authorID: authorID, now: now, in: db)
        } else {
          try PlaceLabelOperations.assign(labelID: labelID, to: place.id, authorID: authorID, now: now, in: db)
        }
      }
      suggestions.removeAll { $0.id == suggestion.id }
    } catch { errorMessage = error.localizedDescription }
  }

  public func acceptExisting(authorID: UUID?) async {
    for suggestion in suggestions {
      if case .existing = suggestion.value { await accept(suggestion, authorID: authorID) }
    }
  }
}
