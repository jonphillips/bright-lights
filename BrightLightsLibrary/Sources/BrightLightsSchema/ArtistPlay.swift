import Foundation
import SQLiteData

@Table
public struct ArtistPlay: Identifiable, Equatable, Sendable {
  public let id: UUID
  public var householdID: UUID
  public var artistKey: String
  public var name: String
  public var plays: Int
  public var selectionsYear: Int?
  public var replayYear: Int?
  public var updatedAt: Date

  public init(
    id: UUID, householdID: UUID, artistKey: String, name: String, plays: Int,
    selectionsYear: Int?, replayYear: Int?, updatedAt: Date
  ) {
    self.id = id; self.householdID = householdID; self.artistKey = artistKey; self.name = name
    self.plays = plays; self.selectionsYear = selectionsYear; self.replayYear = replayYear
    self.updatedAt = updatedAt
  }
}

public extension ArtistPlay {
  static var canonical: Where<ArtistPlay> {
    ArtistPlay.where { row in
      !ArtistPlay.as(EarlierArtistPlay.self).where { candidate in
        candidate.householdID.eq(row.householdID)
          && candidate.artistKey.eq(row.artistKey)
          && candidate.id.lt(row.id)
      }.exists()
    }
  }
}

private enum EarlierArtistPlay: AliasName {}

public enum ArtistPlayOperations {
  public struct Match: Equatable, Sendable {
    public var key: String
    public var name: String
    public var plays: Int
    public var selectionsYear: Int?
    public var replayYear: Int?

    public init(key: String, name: String, plays: Int, selectionsYear: Int?, replayYear: Int?) {
      self.key = key; self.name = name; self.plays = plays
      self.selectionsYear = selectionsYear; self.replayYear = replayYear
    }
  }

  public struct Changes: Equatable, Sendable {
    public var inserted = 0
    public var updated = 0
    public var deleted = 0
  }

  public static func apply(
    _ matches: [Match], householdID: UUID, now: Date, makeID: () -> UUID, in db: Database
  ) throws -> Changes {
    let rows = try ArtistPlay.where { $0.householdID.eq(householdID) }.fetchAll(db)
      .sorted { $0.id.uuidString < $1.id.uuidString }
    var remaining = Dictionary(grouping: rows, by: \.artistKey)
    var changes = Changes()
    for match in matches {
      let existing = remaining.removeValue(forKey: match.key) ?? []
      if let row = existing.first {
        if row.name != match.name || row.plays != match.plays
          || row.selectionsYear != match.selectionsYear || row.replayYear != match.replayYear {
          try ArtistPlay.find(row.id).update {
            $0.name = #bind(match.name); $0.plays = #bind(match.plays)
            $0.selectionsYear = #bind(match.selectionsYear); $0.replayYear = #bind(match.replayYear)
            $0.updatedAt = #bind(now)
          }.execute(db)
          changes.updated += 1
        }
        for duplicate in existing.dropFirst() {
          try ArtistPlay.find(duplicate.id).delete().execute(db)
          changes.deleted += 1
        }
      } else {
        let row = ArtistPlay(
          id: makeID(), householdID: householdID, artistKey: match.key, name: match.name,
          plays: match.plays, selectionsYear: match.selectionsYear, replayYear: match.replayYear, updatedAt: now
        )
        try ArtistPlay.insert { ArtistPlay.Draft(row) }.execute(db)
        changes.inserted += 1
      }
    }
    for row in remaining.values.flatMap({ $0 }) {
      try ArtistPlay.find(row.id).delete().execute(db)
      changes.deleted += 1
    }
    return changes
  }
}
