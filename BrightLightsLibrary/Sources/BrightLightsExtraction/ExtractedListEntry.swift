import Foundation

/// A publisher's entry, kept in its own words until a person reviews a match.
public struct ExtractedListEntry: Codable, Sendable, Equatable {
  public var rank: Int?
  public var name: String
  public var rating: String?
  public var details: String?
  public var blurb: String?
  public var area: String?
  public var address: String?
  public var imageURL: String?
  public var latitude: Double?
  public var longitude: Double?

  public init(rank: Int? = nil, name: String, rating: String? = nil, details: String? = nil, blurb: String? = nil,
    area: String? = nil, address: String? = nil, imageURL: String? = nil,
    latitude: Double? = nil, longitude: Double? = nil) {
    self.rank = rank
    self.name = name
    let trimmedRating = rating?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.rating = trimmedRating?.isEmpty == false ? trimmedRating : nil
    self.details = details
    self.blurb = blurb
    self.area = area
    self.address = address
    self.imageURL = imageURL
    if let latitude, let longitude, (-90...90).contains(latitude), (-180...180).contains(longitude), latitude != 0 || longitude != 0 {
      self.latitude = latitude
      self.longitude = longitude
    } else {
      self.latitude = nil
      self.longitude = nil
    }
  }
}

public struct ListExtractionResult: Sendable, Equatable {
  public enum Rung: String, Sendable, Codable { case itemList, model }
  public var title: String?
  public var publisher: String?
  public var entries: [ExtractedListEntry]
  public var warnings: [String]
  public var rung: Rung
  public var modelCalls: Int
  public var inputTokens: Int
  public var outputTokens: Int
  public var droppedNamelessCount: Int
  public var repeatedRanks: [Int]
  public var skippedRanks: [Int]
  public var complete: Bool
  public var ratingsFromText: Bool

  public static func rankDescription(_ ranks: [Int]) -> String {
    let sorted = Set(ranks).sorted()
    var ranges: [ClosedRange<Int>] = []
    for rank in sorted {
      if let last = ranges.last, rank == last.upperBound + 1 {
        ranges[ranges.count - 1] = last.lowerBound...rank
      } else { ranges.append(rank...rank) }
    }
    return ranges.map { $0.lowerBound == $0.upperBound ? String($0.lowerBound) : "\($0.lowerBound)–\($0.upperBound)" }
      .joined(separator: ", ")
  }

  public var expectedRankCount: Int { max(entries.count + skippedRanks.count, entries.compactMap(\.rank).max() ?? 0) }

  /// Names the ranks a ranked list lost, for the top of the review: "Ranks 28–32, 34–37 are missing (9 of 100)."
  public var missingRanksWarning: String? {
    skippedRanks.isEmpty ? nil
      : "Ranks \(Self.rankDescription(skippedRanks)) are missing (\(skippedRanks.count) of \(expectedRankCount))."
  }

  public init(title: String? = nil, publisher: String? = nil, entries: [ExtractedListEntry],
    warnings: [String] = [], rung: Rung, modelCalls: Int = 0, inputTokens: Int = 0,
    outputTokens: Int = 0, droppedNamelessCount: Int = 0, repeatedRanks: [Int] = [],
    skippedRanks: [Int] = [], complete: Bool = true, ratingsFromText: Bool = false) {
    self.title = title
    self.publisher = publisher
    self.entries = entries
    self.warnings = warnings
    self.rung = rung
    self.modelCalls = modelCalls
    self.inputTokens = inputTokens
    self.outputTokens = outputTokens
    self.droppedNamelessCount = droppedNamelessCount
    self.repeatedRanks = repeatedRanks
    self.skippedRanks = skippedRanks
    self.complete = complete
    self.ratingsFromText = ratingsFromText
  }
}
