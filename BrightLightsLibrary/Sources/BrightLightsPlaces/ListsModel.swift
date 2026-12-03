import BrightLightsSchema
import Dependencies
import Foundation
import Observation

@MainActor
@Observable
public final class ListsModel {
  public enum PlaceCardAnchor: Sendable, Equatable {
    case pin
    case row
  }

  public enum Destination: Identifiable, Equatable {
    case rename(PlaceList)
    case delete(PlaceList)
    case been(Place)
    case card(Place.ID, PlaceCardAnchor)
    case openPlace(Place)
    case error(String)
    public var id: String {
      switch self {
      case let .rename(list): "rename-\(list.id)"
      case let .delete(list): "delete-\(list.id)"
      case let .been(place): "been-\(place.id)"
      case let .card(id, anchor): "card-\(id)-\(anchor)"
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

  public func rename(listID: UUID, title: String, publisher: String?, shortName: String?) async throws {
    let now = dateNow
    try await database.write { db in
      try PlaceListOperations.rename(listID, title: title, publisher: publisher, shortName: shortName, now: now, in: db)
    }
  }

  public func delete(listID: UUID) async throws {
    try await database.write { db in try PlaceListOperations.delete(listID, in: db) }
  }

  public func markBeen(placeID: UUID, authorID: UUID?) async throws {
    let now = dateNow
    try await database.write { db in
      guard let place = try Place.find(placeID).fetchOne(db) else { return }
      guard case .toTry = place.standing else { return }
      try PlaceOperations.setStanding(.tried(nil), authorID: authorID, now: now, for: placeID, in: db)
    }
  }

  public func recordBeen(placeID: UUID, verdict: Verdict?, visitDay: Date? = nil, meal: Meal? = nil,
    authorID: UUID?) async throws {
    let now = dateNow
    let visitID = uuid()
    try await database.write { db in
      if let visitDay {
        try PlaceOperations.logVisit(PlaceVisit(id: visitID, placeID: placeID, day: visitDay,
          meal: meal, authorID: authorID, createdAt: now), in: db)
      }
      guard let verdict, let place = try Place.find(placeID).fetchOne(db), place.standing == .tried(nil) else { return }
      try PlaceOperations.setStanding(.tried(verdict), authorID: authorID, now: now, for: placeID, in: db)
    }
  }
}
