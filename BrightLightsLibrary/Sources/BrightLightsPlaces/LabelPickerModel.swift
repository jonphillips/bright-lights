import BrightLightsSchema
import Dependencies
import Foundation
import Observation
import SQLiteData

@MainActor
@Observable
public final class LabelPickerModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.uuid) private var uuid

  public var searchText = ""
  public private(set) var errorMessage: String?
  public func clearError() { errorMessage = nil }
  private let placeID: UUID
  private let householdID: UUID

  public init(placeID: UUID, householdID: UUID) {
    self.placeID = placeID; self.householdID = householdID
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
    do {
      let now = dateNow
      let placeID = placeID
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
      let householdID = householdID, placeID = placeID
      let now = dateNow, generatedID = uuid()
      let neighborhoodID = neighborhoodFacetID(in: vocabulary)
      let labelID = try await database.write { db -> UUID in
        let label = try PlaceLabelOperations.createLabel(name: name, facetID: facetID,
          householdID: householdID, now: now, id: { generatedID }, in: db)
        if facetID == neighborhoodID, let facetID {
          try PlaceLabelOperations.assign(labelID: label.id, to: placeID, replacingFacet: facetID,
            authorID: authorID, now: now, in: db)
        } else {
          try PlaceLabelOperations.assign(labelID: label.id, to: placeID, authorID: authorID, now: now, in: db)
        }
        return label.id
      }
      errorMessage = nil
      return labelID
    } catch {
      errorMessage = error.localizedDescription
      return nil
    }
  }
}
