import BrightLightsSchema
import Dependencies
import Foundation
import Observation

@MainActor
@Observable
public final class ListsModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.uuid) private var uuid

  public init() {}

  public func rename(listID: UUID, title: String, publisher: String?) async throws {
    let now = dateNow
    try await database.write { db in
      try PlaceListOperations.rename(listID, title: title, publisher: publisher, now: now, in: db)
    }
  }

  public func delete(listID: UUID) async throws {
    try await database.write { db in try PlaceListOperations.delete(listID, in: db) }
  }

  public func markBeen(placeID: UUID, verdict: Verdict?, visitDay: Date? = nil, meal: Meal? = nil,
    authorID: UUID?) async throws {
    let now = dateNow
    let visitID = uuid()
    try await database.write { db in
      guard let place = try Place.find(placeID).fetchOne(db) else { return }
      guard case .toTry = place.standing else { return }
      if let visitDay {
        try PlaceOperations.logVisit(PlaceVisit(id: visitID, placeID: placeID, day: visitDay,
          meal: meal, authorID: authorID, createdAt: now), verdict: verdict, in: db)
      } else {
        try PlaceOperations.setStanding(.tried(verdict), authorID: authorID, now: now, for: placeID, in: db)
      }
    }
  }
}
