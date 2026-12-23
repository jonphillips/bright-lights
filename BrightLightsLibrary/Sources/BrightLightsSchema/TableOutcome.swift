import CryptoKit
import Foundation
import SQLiteData

public enum TableOutcomeKind: String, QueryBindable, Sendable {
  case booked
  case skipped
}

@Table
public struct TableOutcome: Identifiable, Equatable, Sendable {
  public let id: UUID
  public var stayID: Stay.ID
  public var placeID: Place.ID
  public var outcome: TableOutcomeKind
  public var authorID: UUID?
  public var createdAt: Date
  public var updatedAt: Date

  public init(id: UUID, stayID: UUID, placeID: UUID, outcome: TableOutcomeKind,
    authorID: UUID? = nil, createdAt: Date, updatedAt: Date) {
    self.id = id; self.stayID = stayID; self.placeID = placeID; self.outcome = outcome
    self.authorID = authorID; self.createdAt = createdAt; self.updatedAt = updatedAt
  }

  public static func id(stayID: UUID, placeID: UUID) -> UUID {
    let input = "\(stayID.uuidString)|\(placeID.uuidString)|tableOutcome"
    var bytes = Array(SHA256.hash(data: Data(input.utf8)).prefix(16))
    bytes[6] = (bytes[6] & 0x0f) | 0x80
    bytes[8] = (bytes[8] & 0x3f) | 0x80
    return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
      bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
  }
}

public enum TableOperations {
  public static func setTrying(_ trying: Bool, placeID: UUID, now: Date, in db: Database) throws {
    guard var place = try Place.find(placeID).fetchOne(db) else { return }
    let since = trying ? (place.triesForTableSince ?? now) : nil
    guard since != place.triesForTableSince else { return }
    place.triesForTableSince = since
    place.updatedAt = now
    try Place.upsert { Place.Draft(place) }.execute(db)
  }

  public static func gotIt(placeID: UUID, stayID: UUID, day: Date, meal: Meal?, authorID: UUID? = nil,
    now: Date = .now, in db: Database) throws {
    guard let stay = try Stay.find(stayID).fetchOne(db), let place = try Place.find(placeID).fetchOne(db),
      place.householdID == stay.householdID else { return }
    // Before the pin, which deletes a skipped row: this one is updated in place.
    try write(.booked, placeID: placeID, stayID: stayID, authorID: authorID, now: now, in: db)
    try StayPlanOperations.pin(placeID: placeID, to: stayID, day: day, meal: meal, authorID: authorID, now: now, in: db)
  }

  public static func skip(placeID: UUID, stayID: UUID, authorID: UUID? = nil,
    now: Date = .now, in db: Database) throws {
    guard let stay = try Stay.find(stayID).fetchOne(db), let place = try Place.find(placeID).fetchOne(db),
      place.householdID == stay.householdID else { return }
    try StayPlanItem.find(StayPlanItem.id(stayID: stayID, placeID: placeID)).delete().execute(db)
    try write(.skipped, placeID: placeID, stayID: stayID, authorID: authorID, now: now, in: db)
  }

  public static func clearOutcome(placeID: UUID, stayID: UUID, in db: Database) throws {
    try TableOutcome.find(TableOutcome.id(stayID: stayID, placeID: placeID)).delete().execute(db)
  }

  private static func write(_ kind: TableOutcomeKind, placeID: UUID, stayID: UUID, authorID: UUID?,
    now: Date, in db: Database) throws {
    let id = TableOutcome.id(stayID: stayID, placeID: placeID)
    let row = TableOutcome(id: id, stayID: stayID, placeID: placeID, outcome: kind, authorID: authorID,
      createdAt: try TableOutcome.find(id).fetchOne(db)?.createdAt ?? now, updatedAt: now)
    try TableOutcome.upsert { TableOutcome.Draft(row) }.execute(db)
  }
}
