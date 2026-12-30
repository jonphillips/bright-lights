import Foundation
import SQLiteData

public enum ReactionKind: String, QueryBindable, CaseIterable, Sendable {
  case kept
  case interested
  case booked
  case went
  case pass
  case cleared

  public var isPicked: Bool { self == .kept || self == .interested || self == .booked || self == .went }
  public var isHidden: Bool { self == .pass || self == .cleared }
  public var title: String { rawValue.capitalized }
}

@Table
public struct Reaction: Identifiable, Equatable, Sendable {
  public let id: UUID
  public var listingID: Listing.ID
  public var kind: ReactionKind
  public var note: String?
  public var authorID: UUID?
  public var updatedAt: Date
  public var attendsAt: Date?

  public init(id: UUID, listingID: UUID, kind: ReactionKind, note: String? = nil,
    authorID: UUID? = nil, updatedAt: Date = .now, attendsAt: Date? = nil) {
    self.id = id; self.listingID = listingID; self.kind = kind; self.note = note
    self.authorID = authorID; self.updatedAt = updatedAt; self.attendsAt = attendsAt
  }
}

public extension Reaction {
  static func attributedTitle(kind: ReactionKind, authorName: String?, isCurrentPerson: Bool) -> String {
    guard !isCurrentPerson, let authorName, !authorName.isEmpty else { return kind.title }
    return "\(kind.title) · \(authorName)"
  }

  /// Reactions are household state: edits replace the one row for a listing.
  /// Converges any offline duplicates before writing the replacement.
  static func upsertForListing(_ reaction: Reaction, suggestion: TasteSuggestion? = nil, preserveNight: Bool = true, in db: Database) throws {
    let matches = try Reaction.where { $0.listingID.eq(reaction.listingID) }.fetchAll(db)
    let existing = matches.sorted { lhs, rhs in
      if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
      return lhs.id.uuidString < rhs.id.uuidString
    }
    let listing = try Listing.find(reaction.listingID).fetchOne(db)
    let night: Date?
    if listing?.closesAt != nil && (reaction.kind == .booked || reaction.kind == .went) {
      let previous = existing.last
      night = reaction.attendsAt ?? ((preserveNight && (previous?.kind == .booked || previous?.kind == .went)) ? previous?.attendsAt : nil)
    } else {
      night = nil
    }
    var replacement = reaction
    replacement.attendsAt = night
    if let survivor = existing.first {
      for duplicate in existing.dropFirst() {
        try Reaction.find(duplicate.id).delete().execute(db)
      }
      replacement = Reaction(
        id: survivor.id, listingID: reaction.listingID, kind: reaction.kind,
        note: reaction.note, authorID: reaction.authorID, updatedAt: reaction.updatedAt, attendsAt: night
      )
      try Reaction.upsert { Reaction.Draft(replacement) }.execute(db)
    } else {
      try Reaction.insert { Reaction.Draft(replacement) }.execute(db)
    }
    try TasteRecord.upsertForReaction(replacement, suggestion: suggestion, in: db)
  }

  @discardableResult
  static func screen(
    kept: Set<Listing.ID>, cleared: Set<Listing.ID>, suggestions: [Listing.ID: TasteSuggestion] = [:],
    authorID: UUID?, now: Date, in db: Database
  ) throws -> Int {
    var writes = 0
    for (ids, kind) in [(kept, ReactionKind.kept), (cleared, .cleared)] {
      for listingID in ids.sorted(by: { $0.uuidString < $1.uuidString }) {
        guard try Reaction.where({ $0.listingID.eq(listingID) }).fetchOne(db) == nil,
          let listing = try Listing.find(listingID).fetchOne(db),
          let source = try Source.find(listing.sourceID).fetchOne(db) else { continue }
        let tasteRecordID = TasteRecord.id(
          householdID: source.householdID, sourceRegistryID: source.registryID, stableKey: listing.stableKey
        )
        guard try TasteRecord.find(tasteRecordID).fetchOne(db) == nil else { continue }
        let reaction = Reaction(id: UUID(), listingID: listingID, kind: kind, authorID: authorID, updatedAt: now)
        try upsertForListing(reaction, suggestion: suggestions[listingID], in: db)
        writes += 1
      }
    }
    return writes
  }
}

public extension Listing {
  /// A reading of the selected performance; the source listing remains a run.
  func asAttending(_ reaction: Reaction?) -> Listing {
    guard closesAt != nil, let reaction, reaction.kind == .booked || reaction.kind == .went,
      let night = reaction.attendsAt else { return self }
    var listing = self
    listing.startsAt = night
    listing.closesAt = nil
    return listing
  }
}
