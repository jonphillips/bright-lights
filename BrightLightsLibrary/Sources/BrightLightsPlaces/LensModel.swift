import BrightLightsSchema
import Dependencies
import Foundation
import Observation

@MainActor
@Observable
public final class LensModel {
  public enum Destination: Identifiable, Equatable {
    case rename(PlaceLens)
    case delete(PlaceLens)
    case openPlace(Place)
    case error(String)
    public var id: String {
      switch self { case let .rename(lens): "rename-\(lens.id)"; case let .delete(lens): "delete-\(lens.id)"; case let .openPlace(place): "place-\(place.id)"; case .error: "error" }
    }
  }
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  public private(set) var destination: Destination?

  public init() {}
  public func show(_ destination: Destination?) { self.destination = destination }

  public func create(householdID: UUID, name: String, query: PlaceQuery) async throws -> PlaceLens {
    let now = dateNow, id = uuid(), encoded = try query.encode()
    return try await database.write { db in try PlaceLensOperations.create(id: id, householdID: householdID, name: name, baseQuery: encoded, now: now, in: db) }
  }

  public func rename(id: UUID, name: String) async throws {
    let now = dateNow
    try await database.write { db in try PlaceLensOperations.rename(id, name: name, now: now, in: db) }
  }

  public func delete(id: UUID) async throws {
    try await database.write { db in try PlaceLensOperations.delete(id, in: db) }
  }

  public func setShowsRemainder(id: UUID, value: Bool) async throws {
    let now = dateNow
    try await database.write { db in try PlaceLensOperations.setShowsRemainder(id, value, now: now, in: db) }
  }

  public func addShelf(lensID: UUID, query: PlaceQuery) async throws {
    let now = dateNow, id = uuid(), encoded = try query.encode()
    try await database.write { db in _ = try PlaceLensOperations.addShelf(id: id, lensID: lensID, query: encoded, now: now, in: db) }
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
