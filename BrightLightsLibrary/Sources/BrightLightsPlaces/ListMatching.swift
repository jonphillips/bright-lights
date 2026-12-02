import BrightLightsExtraction
import Dependencies
import Foundation
import MapKit
import MapPlacesKit

public enum ListMatch: Sendable, Equatable {
  case matched(MapPlace)
  case uncertain([MapPlace])
  case notFound
  case searchFailed

  public struct Candidate: Sendable, Equatable {
    public var name: String
    public var address: String?
  }

  public var outcome: String {
    switch self {
    case .matched: "Matched"
    case .uncertain: "Uncertain"
    case .notFound: "Not found"
    case .searchFailed: "Search failed"
    }
  }

  public var candidates: [Candidate] {
    func candidate(_ place: MapPlace) -> Candidate { Candidate(name: place.name, address: place.address ?? place.regionName) }
    return switch self {
    case let .matched(place): [candidate(place)]
    case let .uncertain(places): places.map(candidate)
    case .notFound, .searchFailed: []
    }
  }
}

public struct ListMatchingResult: Sendable, Equatable {
  public var matches: [ListMatch]
  public var throttleRetries: Int
  public init(matches: [ListMatch], throttleRetries: Int) {
    self.matches = matches
    self.throttleRetries = throttleRetries
  }
}

/// Matches printed list names against Apple Maps, preserving ambiguous candidates for review.
public struct ListMatching: Sendable {
  private static let searchInterval = Duration.seconds(1.5)
  private static let throttleDelay = Duration.seconds(30)
  @Dependency(\.mapPlaceSearch) private var searchClient
  @Dependency(\.continuousClock) private var clock

  public init() {}

  public func match(_ entries: [ExtractedListEntry],
    progress: (@Sendable (Int, Int) async -> Void)? = nil
  ) async throws -> ListMatchingResult {
    let scope = MapPlaceSearchScope.biasedRegions([PlaceSearchRegions.newYork])
    var results: [ListMatch] = []
    var retries = 0
    var lastSearchDuration: Duration?
    for (index, entry) in entries.enumerated() {
      let query = [entry.name, entry.address ?? entry.area].compactMap { $0 }.joined(separator: ", ")
      var attempt = 0
      let result: ListMatch
      while true {
        try Task.checkCancellation()
        if let lastSearchDuration {
          let remaining = Self.searchInterval - lastSearchDuration
          if remaining > .zero { try await clock.sleep(for: remaining) }
        }
        try Task.checkCancellation()
        do {
          var searchResult: Result<[MapPlace], any Error> = .success([])
          lastSearchDuration = await clock.measure {
            do {
              searchResult = .success(try await searchClient.searchPointsOfInterest(query, scope))
            } catch {
              searchResult = .failure(error)
            }
          }
          let candidates = Array(try searchResult.get().prefix(3))
          guard let best = candidates.first else { result = .notFound; break }
          let expected = PlaceNameNormalization.normalized(entry.name)
          let found = PlaceNameNormalization.normalized(best.name)
          let isMatch = !found.isEmpty && !expected.isEmpty
            && (found == expected || found.contains(expected) || expected.contains(found))
          if isMatch {
            result = .matched(best)
          } else if let address = entry.address,
            let addressMatch = candidates.first(where: {
              StreetAddressNormalization.matches(address, $0.address)
                && StreetAddressNormalization.sharesPlaceNameWord(entry.name, $0.name)
            }) {
            result = .matched(addressMatch)
          } else {
            result = .uncertain(candidates)
          }
          break
        } catch is CancellationError {
          throw CancellationError()
        } catch {
          guard Self.isThrottled(error), attempt < 2 else { result = .searchFailed; break }
          attempt += 1
          retries += 1
          try await clock.sleep(for: Self.throttleDelay)
          lastSearchDuration = Self.searchInterval
        }
      }
      results.append(result)
      await progress?(index + 1, entries.count)
    }
    return ListMatchingResult(matches: results, throttleRetries: retries)
  }

  private static func isThrottled(_ error: any Error) -> Bool {
    let error = error as NSError
    return error.domain == MKErrorDomain && error.code == MKError.loadingThrottled.rawValue
  }
}

enum StreetAddressNormalization {
  private static let streetSuffixes: [String: String] = [
    "street": "st", "st": "st",
    "avenue": "ave", "ave": "ave",
    "road": "rd", "rd": "rd",
    "boulevard": "blvd", "blvd": "blvd",
    "drive": "dr", "dr": "dr",
    "lane": "ln", "ln": "ln",
    "court": "ct", "ct": "ct",
    "place": "pl", "pl": "pl",
    "parkway": "pkwy", "pkwy": "pkwy",
    "highway": "hwy", "hwy": "hwy",
    "terrace": "ter", "ter": "ter",
    "trail": "trl", "trl": "trl",
    "circle": "cir", "cir": "cir",
    "square": "sq", "sq": "sq",
  ]
  private static let directions: [String: String] = [
    "east": "e", "west": "w", "north": "n", "south": "s",
  ]

  static func matches(_ printedAddress: String, _ candidateAddress: String?) -> Bool {
    guard let candidateAddress,
      let printed = streetKey(printedAddress),
      let candidate = streetKey(candidateAddress)
    else { return false }
    return printed == candidate
  }

  static func sharesPlaceNameWord(_ printedName: String, _ candidateName: String) -> Bool {
    let printedWords = placeNameWords(printedName)
    let candidateWords = placeNameWords(candidateName)
    return !printedWords.isDisjoint(with: candidateWords)
  }

  private static func streetKey(_ address: String) -> [String]? {
    let street = address.split(separator: ",", maxSplits: 1).first.map(String.init) ?? address
    let folded = street.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    var tokens = folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    // A street address starts with its house number; without one there's nothing to settle on.
    guard let first = tokens.first, first.first?.isNumber == true else { return nil }
    tokens = tokens.map { token in
      let unordinal = token.replacingOccurrences(of: #"^(\d+)(?:st|nd|rd|th)$"#, with: "$1", options: .regularExpression)
      return directions[unordinal] ?? unordinal
    }
    // Cut what follows the street's suffix ("Ste 3"), but only once a street name precedes it:
    // in "123 Avenue A", "Avenue" is the name, and "A" must stay.
    if let suffixIndex = tokens.indices.dropFirst(2).first(where: { streetSuffixes[tokens[$0]] != nil }) {
      tokens = Array(tokens[...suffixIndex])
    }
    return tokens.map { streetSuffixes[$0] ?? $0 }
  }

  private static func placeNameWords(_ name: String) -> Set<String> {
    let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    return Set(folded.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 3 })
  }
}
