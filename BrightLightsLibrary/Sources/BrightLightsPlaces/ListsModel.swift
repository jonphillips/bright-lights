import BrightLightsSchema
import Dependencies
import Foundation
import Observation

@MainActor
@Observable
public final class ListsModel {
  public enum Destination: Identifiable, Equatable {
    case mergePlace(Place)
    case editEntry(PlaceListEntry)
    case rename(PlaceList)
    case delete(PlaceList)
    case labelPlaces(PlaceList)
    case been(Place)
    case dossier(Place.ID)
    case openPlace(Place)
    case error(String)
    public var id: String {
      switch self {
      case let .mergePlace(place): "merge-\(place.id)"
      case let .editEntry(entry): "rating-\(entry.id)"
      case let .rename(list): "rename-\(list.id)"
      case let .delete(list): "delete-\(list.id)"
      case let .labelPlaces(list): "labels-\(list.id)"
      case let .been(place): "been-\(place.id)"
      case let .dossier(id): "dossier-\(id)"
      case let .openPlace(place): "place-\(place.id)"
      case .error: "error"
      }
    }
  }
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  public private(set) var destination: Destination?

  public init() {}
  public func show(_ destination: Destination?) { self.destination = destination }

  public func dismiss(_ destination: Destination) {
    if self.destination == destination { self.destination = nil }
  }

  public func rename(listID: UUID, title: String, publisher: String?, shortName: String?) async throws {
    let now = dateNow
    try await database.write { db in
      try PlaceListOperations.rename(listID, title: title, publisher: publisher, shortName: shortName, now: now, in: db)
    }
  }

  public func editEntry(entryID: UUID, fields: PlaceListEntryFields) async {
    let now = dateNow
    do {
      try await database.write { db in try PlaceListOperations.editEntry(entryID, fields: fields, now: now, in: db) }
      if case let .editEntry(entry) = destination, entry.id == entryID { destination = nil }
    } catch { destination = .error(error.localizedDescription) }
  }

  public func addEntry(_ fields: PlaceListEntryFields, placeID: UUID, listID: UUID) async throws {
    let now = dateNow
    try await database.write { db in try PlaceListOperations.addEntry(fields, placeID: placeID, listID: listID, now: now, in: db) }
  }

  public func delete(listID: UUID) async throws {
    try await database.write { db in try PlaceListOperations.delete(listID, in: db) }
  }

  public func applyBulkLabels(listID: UUID, householdID: UUID, labeling: PlaceListLabeling,
    neighborhoodName: @Sendable (Double, Double) -> String?, authorID: UUID?) async throws -> PlaceListLabeling.Summary {
    let now = dateNow, generatedID = uuid
    return try await database.write { db in
      let entries = try PlaceListEntry.where { $0.listID.eq(listID) }.fetchAll(db).filter { $0.leftOn == nil }
      let placeIDs = Set(entries.map(\.placeID))
      let places = try Place.fetchAll(db).filter { placeIDs.contains($0.id) && $0.householdID == householdID }
      return try PlaceLabelOperations.applyBulk(labeling, to: places, householdID: householdID,
        neighborhoodName: neighborhoodName, authorID: authorID, now: now, ids: { generatedID() }, in: db)
    }
  }

  public func markBeen(placeID: UUID, authorID: UUID?) async throws {
    let now = dateNow
    try await database.write { db in try PlaceOperations.markBeen(placeID: placeID, authorID: authorID, now: now, in: db) }
  }

  public func recordBeen(placeID: UUID, verdict: Verdict?, visitDay: Date? = nil, meal: Meal? = nil,
    authorID: UUID?) async throws {
    let now = dateNow, visitID = uuid()
    try await database.write { db in
      let visit = visitDay.map { PlaceVisit(id: visitID, placeID: placeID, day: $0, meal: meal, authorID: authorID, createdAt: now) }
      try PlaceOperations.recordBeen(placeID: placeID, verdict: verdict, visit: visit, authorID: authorID, now: now, in: db)
    }
  }
}
