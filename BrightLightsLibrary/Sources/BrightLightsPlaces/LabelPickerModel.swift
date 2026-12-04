import BrightLightsSchema
import Foundation
import Observation
import SQLiteData

@MainActor
@Observable
public final class LabelPickerModel {
  public var searchText = ""
  public private(set) var errorMessage: String?
  private let database: any DatabaseWriter
  private let placeID: UUID
  private let householdID: UUID
  private let authorID: UUID?
  private let now: @Sendable () -> Date
  private let makeID: @Sendable () -> UUID

  public init(database: any DatabaseWriter, placeID: UUID, householdID: UUID, authorID: UUID?,
    now: @escaping @Sendable () -> Date, makeID: @escaping @Sendable () -> UUID) {
    self.database = database; self.placeID = placeID; self.householdID = householdID
    self.authorID = authorID; self.now = now; self.makeID = makeID
  }

  public func toggle(_ labelID: UUID, facetID: UUID?, neighborhoodFacetID: UUID?, isAssigned: Bool) async {
    do {
      let now = now(), authorID = authorID, placeID = placeID
      try await database.write { db in
        if isAssigned { try PlaceLabelOperations.unassign(labelID: labelID, from: placeID, in: db) }
        else if facetID == neighborhoodFacetID, let facetID {
          try PlaceLabelOperations.assign(labelID: labelID, to: placeID, replacingFacet: facetID,
            authorID: authorID, now: now, in: db)
        } else {
          try PlaceLabelOperations.assign(labelID: labelID, to: placeID, authorID: authorID, now: now, in: db)
        }
      }
      errorMessage = nil
    } catch { errorMessage = error.localizedDescription }
  }

  public func create(name: String, facetID: UUID?) async -> UUID? {
    do {
      let householdID = householdID, placeID = placeID, authorID = authorID
      let now = now(), makeID = makeID
      let labelID = try await database.write { db -> UUID in
        let label = try PlaceLabelOperations.createLabel(name: name, facetID: facetID,
          householdID: householdID, now: now, id: makeID, in: db)
        let facets = try PlaceFacet.where { $0.householdID.eq(householdID) }.fetchAll(db)
        let neighborhoodID = facets.first(where: { $0.seedKey == .neighborhood })?.id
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
