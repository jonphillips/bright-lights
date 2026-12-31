import BrightLightsSchema
import Foundation

public enum ArtistPlaysFileError: Error, Equatable, Sendable {
  case missing
  case unreadable
  case invalid
  case newerVersion(Int)
}

public struct ArtistPlaysFile: Codable, Equatable, Sendable {
  public struct Artist: Codable, Equatable, Sendable {
    public var names: [String]
    public var plays: Int
    public var selectionsYears: [Int]
    public var replayYears: [Int]

    public init(names: [String], plays: Int, selectionsYears: [Int], replayYears: [Int]) {
      self.names = names; self.plays = plays
      self.selectionsYears = selectionsYears; self.replayYears = replayYears
    }
  }

  public var version: Int
  public var generatedAt: Date
  public var artists: [Artist]

  public init(version: Int = 1, generatedAt: Date, artists: [Artist]) {
    self.version = version; self.generatedAt = generatedAt; self.artists = artists
  }

  private enum CodingKeys: String, CodingKey { case version, generatedAt, artists }
  private struct Header: Decodable { var version: Int }

  public static func decode(_ data: Data) throws(ArtistPlaysFileError) -> Self {
    do {
      let decoder = JSONDecoder()
      let version = try decoder.decode(Header.self, from: data).version
      if version > 1 { throw ArtistPlaysFileError.newerVersion(version) }
      guard version == 1 else { throw ArtistPlaysFileError.invalid }
      let file = try decoder.decode(Self.self, from: data)
      guard file.artists.allSatisfy({ artist in
        artist.names.first?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
      }) else { throw ArtistPlaysFileError.invalid }
      return file
    } catch let error as ArtistPlaysFileError {
      throw error
    } catch {
      throw .invalid
    }
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    version = try container.decode(Int.self, forKey: .version)
    let timestamp = try container.decode(String.self, forKey: .generatedAt)
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var date = formatter.date(from: timestamp)
    if date == nil {
      formatter.formatOptions = [.withInternetDateTime]
      date = formatter.date(from: timestamp)
    }
    guard let date else {
      throw DecodingError.dataCorruptedError(forKey: .generatedAt, in: container, debugDescription: "Invalid timestamp")
    }
    generatedAt = date
    artists = try container.decode([Artist].self, forKey: .artists)
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    try container.encode(version, forKey: .version)
    try container.encode(formatter.string(from: generatedAt), forKey: .generatedAt)
    try container.encode(artists, forKey: .artists)
  }
}

public enum ArtistPlaysMatch {
  public typealias Artist = ArtistPlayOperations.Match

  public static func key(_ name: String) -> String {
    let normalized = TasteCounts.normalized(name)
    return normalized.hasPrefix("the ") ? String(normalized.dropFirst(4)) : normalized
  }

  public static func matches(
    file: ArtistPlaysFile, listings: [Listing], now: Date, calendar: Calendar
  ) -> [Artist] {
    var calendar = calendar
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let today = calendar.startOfDay(for: now)
    var artists: [String: ArtistPlaysFile.Artist] = [:]
    for artist in file.artists {
      for name in artist.names {
        let key = key(name)
        guard !key.isEmpty else { continue }
        if let existing = artists[key],
          existing.plays > artist.plays
            || (existing.plays == artist.plays && (existing.names.first ?? "") <= (artist.names.first ?? "")) {
          continue
        }
        artists[key] = artist
      }
    }

    var matched: [String: Artist] = [:]
    for listing in listings where (listing.closesAt ?? listing.startsAt) >= today {
      for candidate in candidates(for: listing) {
        guard let artist = artists[candidate.key],
          !candidate.requiresStrongEvidence || artist.plays >= 25
            || !artist.selectionsYears.isEmpty || !artist.replayYears.isEmpty else { continue }
        matched[candidate.key] = Artist(
          key: candidate.key, name: artist.names[0], plays: artist.plays,
          selectionsYear: artist.selectionsYears.max(), replayYear: artist.replayYears.max()
        )
      }
    }
    return matched.values.sorted { $0.key < $1.key }
  }

  public static func matches(
    _ listing: Listing, artistKeys: Set<String>, titleArtistKeys: Set<String>
  ) -> Bool {
    candidates(for: listing).contains { candidate in
      artistKeys.contains(candidate.key)
        && (!candidate.requiresStrongEvidence || titleArtistKeys.contains(candidate.key))
    }
  }

  public static func titleArtistKeys(in plays: [ArtistPlay]) -> Set<String> {
    Set(plays.filter { $0.plays >= 25 || $0.selectionsYear != nil || $0.replayYear != nil }.map(\.artistKey))
  }

  fileprivate struct Candidate {
    var key: String
    var requiresStrongEvidence: Bool
  }

  fileprivate static func candidates(for listing: Listing) -> [Candidate] {
    let performers = TasteCounts.performerNames(listing.performers).map(key).filter { !$0.isEmpty }
    if !performers.isEmpty {
      return performers.map { Candidate(key: $0, requiresStrongEvidence: false) }
    }
    let separators = [" with ", " w/ ", " + ", " / ", ", "]
    let parts = separators.reduce(listing.title) {
      $0.replacingOccurrences(of: $1, with: "|", options: .caseInsensitive)
    }.components(separatedBy: "|")
    return ([listing.title] + parts).map(key).filter { !$0.isEmpty }.map {
      Candidate(key: $0, requiresStrongEvidence: !$0.contains(" "))
    }
  }
}

public struct ArtistPlaysLookup: Sendable {
  private let playsByKey: [String: [ArtistPlay]]
  public let artistKeys: Set<String>
  public let titleArtistKeys: Set<String>

  public init(plays: [ArtistPlay], householdID: UUID?) {
    let householdPlays = plays.filter { $0.householdID == householdID }
    playsByKey = Dictionary(grouping: householdPlays, by: \.artistKey)
    artistKeys = Set(householdPlays.map(\.artistKey))
    titleArtistKeys = ArtistPlaysMatch.titleArtistKeys(in: householdPlays)
  }

  public func line(for listing: Listing) -> String? {
    let matches = ArtistPlaysMatch.candidates(for: listing).flatMap { candidate in
      (playsByKey[candidate.key] ?? []).filter {
        !candidate.requiresStrongEvidence || $0.plays >= 25 || $0.selectionsYear != nil || $0.replayYear != nil
      }
    }
    guard let play = matches.sorted(by: {
      if $0.plays != $1.plays { return $0.plays > $1.plays }
      return $0.artistKey < $1.artistKey
    }).first else { return nil }
    var line = "Jon played \(play.plays)× · \(play.name)"
    if let year = play.selectionsYear {
      line += " · Selections \(year)"
    } else if let year = play.replayYear {
      line += " · Replay \(year)"
    }
    return line
  }
}
