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
  @ObservationIgnored @Dependency(\.labelSuggestionGatherer) private var gatherer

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
      let context = try await database.read { db in try PlaceLabelSuggestionOperations.context(placeID: placeID, in: db) }
      guard let context else { return }
      suggestionsByPlace[placeID] = await gatherer.gather(context,
        onLocalSuggestions: { [weak self] suggestions in self?.suggestionsByPlace[placeID] = suggestions },
        onModelRequest: { [weak self] in self?.suggestingPlaceIDs.insert(placeID) })
      suggestingPlaceIDs.remove(placeID)
    } catch { suggestingPlaceIDs.remove(placeID) }
  }

  public func accept(_ suggestion: LabelSuggestion, placeID: UUID, authorID: UUID?) async {
    do {
      let now = dateNow, generatedID = uuid()
      try await database.write { db in
        try PlaceLabelSuggestionOperations.accept(suggestion, placeID: placeID, authorID: authorID,
          now: now, id: { generatedID }, in: db)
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
  @ObservationIgnored @Dependency(\.labelSuggestionGatherer) private var gatherer
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  public private(set) var places: [Place] = []
  public private(set) var index = 0
  public private(set) var suggestions: [LabelSuggestion] = []
  public private(set) var errorMessage: String?
  public func clearError() { errorMessage = nil }
  public private(set) var vocabulary = PlaceVocabulary.empty
  public private(set) var nextPlace: Place?
  private struct PrefetchResult: Sendable {
    var placeID: UUID
    var suggestions: [LabelSuggestion]
    var vocabulary: PlaceVocabulary
    var errorMessage: String?
  }
  private var prefetchedID: UUID?
  private var prefetchTask: Task<PrefetchResult, Never>?
  public private(set) var isFinished = false
  public private(set) var isLoading = false
  public var place: Place? { places.indices.contains(index) ? places[index] : nil }
  public init(householdID: UUID) { self.householdID = householdID }
  private let householdID: UUID

  public func start() async {
    do {
      places = try await database.read { db in
        PlaceLabelSuggestionOperations.unlabeledPlaces(try Place.fetchAll(db),
          assignments: try PlaceLabelAssignment.fetchAll(db), householdID: self.householdID)
      }
      index = 0
      await loadCurrent()
    } catch { isFinished = true; errorMessage = error.localizedDescription }
  }

  public func loadCurrent() async {
    guard let place else { isFinished = true; return }
    isLoading = true
    defer { isLoading = false }
    if prefetchedID == place.id, let task = prefetchTask {
      let result = await task.value
      if prefetchedID == place.id {
        prefetchTask = nil
        prefetchedID = nil
      }
      apply(result)
      schedulePrefetch()
      return
    }
    let result = await makePrefetch(place)
    apply(result)
    schedulePrefetch()
  }

  public func next() async {
    index += 1
    if index >= places.count { isFinished = true; suggestions = []; return }
    suggestions = []
    await loadCurrent()
  }

  private func schedulePrefetch() {
    guard places.indices.contains(index + 1), prefetchedID == nil, prefetchTask == nil else { return }
    let candidate = places[index + 1]
    prefetchedID = candidate.id
    prefetchTask = Task { await makePrefetch(candidate) }
  }

  private func makePrefetch(_ place: Place) async -> PrefetchResult {
    do {
      let context = try await database.read { db in try PlaceLabelSuggestionOperations.context(placeID: place.id, in: db) }
      guard let context else { return PrefetchResult(placeID: place.id, suggestions: [], vocabulary: .empty, errorMessage: nil) }
      let suggestions = await gatherer.gather(context)
      return PrefetchResult(placeID: place.id, suggestions: suggestions, vocabulary: context.input.vocabulary, errorMessage: nil)
    } catch {
      return PrefetchResult(placeID: place.id, suggestions: [], vocabulary: .empty, errorMessage: error.localizedDescription)
    }
  }

  private func apply(_ result: PrefetchResult) {
    guard result.placeID == place?.id else { return }
    suggestions = result.suggestions
    vocabulary = result.vocabulary
    errorMessage = result.errorMessage
  }

  public func accept(_ suggestion: LabelSuggestion, authorID: UUID?) async {
    guard let place else { return }
    do {
      let now = dateNow, generatedID = uuid()
      try await database.write { db in
        try PlaceLabelSuggestionOperations.accept(suggestion, placeID: place.id, authorID: authorID,
          now: now, id: { generatedID }, in: db)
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
