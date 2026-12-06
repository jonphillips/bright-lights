import BrightLightsSchema
import Dependencies
import Foundation
import Observation
import SQLiteData

@MainActor
@Observable
public final class LabelPickerModel {
  public enum Mode: Equatable, Sendable { case place(UUID); case choosing }
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.uuid) private var uuid

  public var searchText = ""
  public private(set) var errorMessage: String?
  public func clearError() { errorMessage = nil }
  public let mode: Mode
  public private(set) var chosenIDs: Set<UUID>
  private let householdID: UUID

  public init(placeID: UUID, householdID: UUID) {
    self.mode = .place(placeID); self.householdID = householdID; self.chosenIDs = []
  }

  public init(householdID: UUID, chosenIDs: Set<UUID>) {
    self.mode = .choosing; self.householdID = householdID; self.chosenIDs = chosenIDs
  }

  public var normalizedSearch: String { PlaceLabel.normalized(searchText) }

  public func matches(_ label: PlaceVocabulary.Label) -> Bool {
    normalizedSearch.isEmpty || PlaceLabel.normalized(label.name).contains(normalizedSearch)
  }

  public func labels(in vocabulary: PlaceVocabulary, facetID: UUID?) -> [PlaceVocabulary.Label] {
    if let facetID { return vocabulary.facets.first(where: { $0.id == facetID })?.labels.filter(matches) ?? [] }
    return vocabulary.looseLabels.filter(matches)
  }

  public func shouldOfferCreate(in vocabulary: PlaceVocabulary, scopeFacetID: UUID?) -> Bool {
    guard !normalizedSearch.isEmpty else { return false }
    func hasExactMatch(_ labels: [PlaceVocabulary.Label]) -> Bool {
      labels.contains { PlaceLabel.normalized($0.name) == normalizedSearch }
    }
    if let scopeFacetID {
      guard let facet = vocabulary.facets.first(where: { $0.id == scopeFacetID }) else { return false }
      return !hasExactMatch(facet.labels)
    }
    return !hasExactMatch(vocabulary.looseLabels)
      && !vocabulary.facets.contains(where: { hasExactMatch($0.labels) })
  }

  public func neighborhoodFacetID(in vocabulary: PlaceVocabulary) -> UUID? {
    vocabulary.facets.first(where: { $0.seedKey == .neighborhood })?.id
  }

  public func toggle(_ labelID: UUID, facetID: UUID?, vocabulary: PlaceVocabulary,
    authorID: UUID?, isAssigned: Bool) async {
    if case .choosing = mode {
      if chosenIDs.contains(labelID) {
        chosenIDs.remove(labelID)
      } else {
        if facetID == neighborhoodFacetID(in: vocabulary), let facetID {
          let neighborhoodIDs = vocabulary.facets.first(where: { $0.id == facetID })?.labels.map(\.id) ?? []
          chosenIDs.subtract(neighborhoodIDs)
        }
        chosenIDs.insert(labelID)
      }
      return
    }
    guard case let .place(placeID) = mode else { return }
    do {
      let now = dateNow
      let neighborhoodID = neighborhoodFacetID(in: vocabulary)
      try await database.write { db in
        if isAssigned {
          try PlaceLabelOperations.unassign(labelID: labelID, from: placeID, in: db)
        } else if facetID == neighborhoodID, let facetID {
          try PlaceLabelOperations.assign(labelID: labelID, to: placeID, replacingFacet: facetID,
            authorID: authorID, now: now, in: db)
        } else {
          try PlaceLabelOperations.assign(labelID: labelID, to: placeID, authorID: authorID, now: now, in: db)
        }
      }
      errorMessage = nil
    } catch { errorMessage = error.localizedDescription }
  }

  public func create(name: String, facetID: UUID?, vocabulary: PlaceVocabulary, authorID: UUID?) async -> UUID? {
    do {
      let householdID = householdID
      let now = dateNow, generatedID = uuid()
      let neighborhoodID = neighborhoodFacetID(in: vocabulary)
      let mode = mode
      let labelID = try await database.write { db -> UUID in
        let label = try PlaceLabelOperations.createLabel(name: name, facetID: facetID,
          householdID: householdID, now: now, id: { generatedID }, in: db)
        if case let .place(placeID) = mode {
          if facetID == neighborhoodID, let facetID {
            try PlaceLabelOperations.assign(labelID: label.id, to: placeID, replacingFacet: facetID,
              authorID: authorID, now: now, in: db)
          } else {
            try PlaceLabelOperations.assign(labelID: label.id, to: placeID, authorID: authorID, now: now, in: db)
          }
        }
        return label.id
      }
      if case .choosing = mode {
        if facetID == neighborhoodID, let facetID {
          let neighborhoodIDs = vocabulary.facets.first(where: { $0.id == facetID })?.labels.map(\.id) ?? []
          chosenIDs.subtract(neighborhoodIDs)
        }
        chosenIDs.insert(labelID)
      }
      errorMessage = nil
      return labelID
    } catch {
      errorMessage = error.localizedDescription
      return nil
    }
  }
}
