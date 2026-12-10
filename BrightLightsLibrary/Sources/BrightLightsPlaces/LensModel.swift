import BrightLightsSchema
import Dependencies
import Foundation
import Observation

public enum PlaceLensBrowseMode: String, CaseIterable, Identifiable, Sendable {
  case shelves
  case map
  public var id: Self { self }
  public var title: String { rawValue.capitalized }
}

public enum LensCardAnchor: Hashable, Sendable {
  case pin
  case shelf(UUID)
  case remainder
  case base
}

@MainActor
@Observable
public final class LensModel {
  public enum Destination: Identifiable, Equatable {
    case newLens
    case rename(PlaceLens)
    case delete(PlaceLens)
    case card(Place.ID, LensCardAnchor)
    case been(Place)
    case openPlace(Place)
    case query(PlaceQuerySheetModel)
    case error(String)
    public var id: String {
      switch self {
      case .newLens: "new-lens"
      case let .rename(lens): "rename-\(lens.id)"
      case let .delete(lens): "delete-\(lens.id)"
      case let .card(id, anchor): "card-\(id)-\(anchor)"
      case let .been(place): "been-\(place.id)"
      case let .openPlace(place): "place-\(place.id)"
      case let .query(model): "query-\(model.id)"
      case .error: "error"
      }
    }
  }
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  public private(set) var destination: Destination?
  public var isEditing = false
  public var browseMode = PlaceLensBrowseMode.shelves

  public init(isEditing: Bool = false) { self.isEditing = isEditing }
  public func show(_ destination: Destination?) { self.destination = destination }

  public func dismiss(_ destination: Destination) {
    if self.destination == destination { self.destination = nil }
  }

  public func openPlaceAfterCardDismissal(_ place: Place) async {
    self.destination = nil
    await Task.yield()
    self.destination = .openPlace(place)
  }

  public func editButtonTapped() { isEditing = true }
  public func doneButtonTapped() { isEditing = false }
  public func newLensButtonTapped() { destination = .newLens }

  @discardableResult
  public func editBaseButtonTapped(_ lens: PlaceLens, places: [Place], context: PlaceQueryContext) -> Bool {
    guard PlaceQuerySheetModel.isRepairable(lens.baseQuery) else { return false }
    let editor = PlaceQuerySheetModel(target: .base(lens.id), rawQuery: lens.baseQuery, scope: places, context: context)
    destination = .query(editor)
    return true
  }

  @discardableResult
  public func editShelfButtonTapped(_ shelf: PlaceLensShelf, evaluation: PlaceLensEvaluation,
    context: PlaceQueryContext) -> Bool {
    guard PlaceQuerySheetModel.isRepairable(shelf.query) else { return false }
    let scope: [Place] = if case let .places(places) = evaluation.base { places } else { [] }
    let editor = PlaceQuerySheetModel(target: .shelf(shelf.lensID, shelf.id), rawQuery: shelf.query,
      title: shelf.title, scope: scope, context: context)
    destination = .query(editor)
    return true
  }

  @discardableResult
  public func customShelfButtonTapped(_ lens: PlaceLens, evaluation: PlaceLensEvaluation,
    context: PlaceQueryContext) -> Bool {
    guard PlaceQuerySheetModel.isRepairable(lens.baseQuery) else { return false }
    let scope: [Place] = if case let .places(places) = evaluation.base { places } else { [] }
    let editor = PlaceQuerySheetModel(target: .customShelf(lens.id), scope: scope, context: context)
    destination = .query(editor)
    return true
  }

  public func create(householdID: UUID, name: String, query: PlaceQuery) async throws -> PlaceLens {
    let now = dateNow, id = uuid(), encoded = try query.encode()
    let lens = try await database.write { db in
      try PlaceLensOperations.create(id: id, householdID: householdID, name: name, baseQuery: encoded, now: now, in: db)
    }
    destination = nil
    return lens
  }

  public func rename(id: UUID, name: String) async throws {
    let now = dateNow
    try await database.write { db in try PlaceLensOperations.rename(id, name: name, now: now, in: db) }
  }

  public func delete(id: UUID) async throws {
    try await database.write { db in try PlaceLensOperations.delete(id, in: db) }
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

  public func setShowsRemainder(id: UUID, value: Bool) async throws {
    let now = dateNow
    try await database.write { db in try PlaceLensOperations.setShowsRemainder(id, value, now: now, in: db) }
  }

  public func addShelf(lensID: UUID, query: PlaceQuery, title: String? = nil) async throws {
    let now = dateNow, id = uuid(), encoded = try query.encode()
    try await database.write { db in _ = try PlaceLensOperations.addShelf(id: id, lensID: lensID, query: encoded, title: title, now: now, in: db) }
  }

  public func setBaseQuery(id: UUID, query: PlaceQuery) async throws {
    let now = dateNow, encoded = try query.encode()
    try await database.write { db in try PlaceLensOperations.setBaseQuery(id, query: encoded, now: now, in: db) }
  }

  public func setShelfQuery(id: UUID, query: PlaceQuery, title: String) async throws {
    let now = dateNow, encoded = try query.encode()
    try await database.write { db in try PlaceLensOperations.setShelfQuery(id, query: encoded, title: title, now: now, in: db) }
  }

  public func renameShelf(id: UUID, title: String) async throws {
    let now = dateNow
    try await database.write { db in try PlaceLensOperations.renameShelf(id, title: title, now: now, in: db) }
  }

  public func removeShelf(id: UUID) async throws {
    let now = dateNow
    try await database.write { db in try PlaceLensOperations.removeShelf(id, now: now, in: db) }
  }

  public func moveShelf(id: UUID, to offset: Int) async throws {
    let now = dateNow
    try await database.write { db in try PlaceLensOperations.moveShelf(id, to: offset, now: now, in: db) }
  }

  public func reorderShelves(_ ids: [UUID], lensID: UUID) async throws {
    let now = dateNow
    try await database.write { db in try PlaceLensOperations.reorderShelves(ids, lensID: lensID, now: now, in: db) }
  }
}
