import BrightLightsExtraction
import BrightLightsSchema
import CoreLocation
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

public enum ListSearchStep: String, Codable, Sendable, Equatable {
  case coordinates
  case address
  case area
  case name
}

public struct ListMatchingResult: Sendable, Equatable {
  public var matches: [ListMatch]
  public var foundAt: [ListSearchStep?]
  public var throttleRetries: Int
  public init(matches: [ListMatch], foundAt: [ListSearchStep?] = [], throttleRetries: Int) {
    self.matches = matches
    self.foundAt = foundAt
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

  /// Reuses saved list rows before searching Apple Maps. The injected search receives only rows
  /// that could not be matched to a saved place.
  public func matchReimport(
    _ incoming: [ExtractedListEntry], savedEntries: [PlaceListEntry], places: [Place],
    search: @Sendable ([ExtractedListEntry]) async throws -> ListMatchingResult
  ) async throws -> ListMatchingResult {
    let known = IncomingPlaces.existingEntries(for: incoming, among: savedEntries)
    let placeByID = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var matches = Array<ListMatch?>(repeating: nil, count: incoming.count)
    var foundAt = Array<ListSearchStep?>(repeating: nil, count: incoming.count)
    var unmatched: [(Int, ExtractedListEntry)] = []
    for (index, entry) in incoming.enumerated() {
      if let stored = known[index], let place = placeByID[stored.placeID] {
        matches[index] = .matched(MapPlace(id: place.id, name: place.name, latitude: place.latitude,
          longitude: place.longitude, pointOfInterestCategory: place.kind.rawValue, url: place.websiteURL,
          address: place.address, mapItemIdentifier: place.mapItemIdentifier))
      } else {
        unmatched.append((index, entry))
      }
    }
    guard !unmatched.isEmpty else {
      return ListMatchingResult(matches: matches.map { $0 ?? .notFound }, foundAt: foundAt, throttleRetries: 0)
    }
    let searched = try await search(unmatched.map(\.1))
    for (offset, (index, _)) in unmatched.enumerated() {
      if searched.matches.indices.contains(offset) { matches[index] = searched.matches[offset] }
      if searched.foundAt.indices.contains(offset) { foundAt[index] = searched.foundAt[offset] }
    }
    return ListMatchingResult(matches: matches.map { $0 ?? .notFound }, foundAt: foundAt,
      throttleRetries: searched.throttleRetries)
  }

  public func match(_ entries: [ExtractedListEntry],
    progress: (@Sendable (Int, Int) async -> Void)? = nil
  ) async throws -> ListMatchingResult {
    let defaultScope = MapPlaceSearchScope.biasedRegions([PlaceSearchRegions.newYork])
    var results: [ListMatch] = []
    var foundAt: [ListSearchStep?] = []
    var retries = 0
    var lastSearchDuration: Duration?
    for (index, entry) in entries.enumerated() {
      let queries = Self.queries(for: entry)
      var result: ListMatch = .notFound
      var successfulStep: ListSearchStep?
      for (step, query, scope) in queries {
        var attempt = 0
        var candidates: [MapPlace]?
        while candidates == nil {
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
                searchResult = .success(try await searchClient.searchPointsOfInterest(query, scope ?? defaultScope))
              } catch {
                searchResult = .failure(error)
              }
            }
            candidates = Array(try searchResult.get().prefix(3))
          } catch is CancellationError {
            throw CancellationError()
          } catch {
            guard Self.isThrottled(error), attempt < 2 else {
              if Self.isPlacemarkNotFound(error) {
                candidates = []
                break
              }
              result = .searchFailed
              break
            }
            attempt += 1
            retries += 1
            try await clock.sleep(for: Self.throttleDelay)
            lastSearchDuration = Self.searchInterval
          }
        }
        guard result != .searchFailed, let candidates, !candidates.isEmpty else {
          if result == .searchFailed { break }
          continue
        }
        result = Self.match(candidates, to: entry, coordinatesOnly: step == .coordinates)
        successfulStep = step
        break
      }
      results.append(result)
      foundAt.append(successfulStep)
      await progress?(index + 1, entries.count)
    }
    return ListMatchingResult(matches: results, foundAt: foundAt, throttleRetries: retries)
  }

  private static func queries(for entry: ExtractedListEntry) -> [(ListSearchStep, String, MapPlaceSearchScope?)] {
    let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
    var values: [(ListSearchStep, String, MapPlaceSearchScope?)] = []
    if let latitude = entry.latitude, let longitude = entry.longitude {
      let latitudeDelta = 1_000 / 111_000.0
      let longitudeDelta = 1_000 / max(1, 111_000 * cos(latitude * .pi / 180))
      let viewport = MapPlaceViewport(centerLatitude: latitude, centerLongitude: longitude,
        latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)
      values.append((.coordinates, name, .viewport(viewport)))
    }
    for (step, location) in [(ListSearchStep.address, entry.address), (.area, entry.area)] {
      if let location = location?.trimmingCharacters(in: .whitespacesAndNewlines), !location.isEmpty {
        values.append((step, "\(name), \(location)", nil))
      }
    }
    values.append((.name, name, nil))
    var seen = Set<String>()
    return values.compactMap { step, query, scope in
      let key = "\(step.rawValue)|\(query)"
      guard !query.isEmpty, seen.insert(key).inserted else { return nil }
      return (step, query, scope)
    }
  }

  private static func match(_ candidates: [MapPlace], to entry: ExtractedListEntry, coordinatesOnly: Bool = false) -> ListMatch {
    guard !candidates.isEmpty else { return .notFound }
    if let latitude = entry.latitude, let longitude = entry.longitude {
      let coordinate = CLLocation(latitude: latitude, longitude: longitude)
      let nearby = candidates.compactMap { place -> (MapPlace, CLLocationDistance)? in
        let distance = coordinate.distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude))
        return distance <= 150 ? (place, distance) : nil
      }.sorted { $0.1 < $1.1 }
      let origin = CLLocation(latitude: entry.latitude ?? 0, longitude: entry.longitude ?? 0)
      if let match = nearby.first(where: { place, _ in
        Self.nameMatches(entry.name, place.name) || StreetAddressNormalization.sharesPlaceNameWord(entry.name, place.name)
      })?.0 { return .matched(match) }
      if coordinatesOnly { return .uncertain(candidates.sorted {
        origin.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))
          < origin.distance(from: CLLocation(latitude: $1.latitude, longitude: $1.longitude))
      }) }
    }
    let orderedCandidates: [MapPlace]
    if let latitude = entry.latitude, let longitude = entry.longitude {
      let origin = CLLocation(latitude: latitude, longitude: longitude)
      orderedCandidates = candidates.sorted {
        origin.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))
          < origin.distance(from: CLLocation(latitude: $1.latitude, longitude: $1.longitude))
      }
    } else {
      orderedCandidates = candidates
    }
    guard let best = orderedCandidates.first else { return .notFound }
    if nameMatches(entry.name, best.name) {
      return .matched(best)
    }
    if let address = entry.address,
      let addressMatch = candidates.first(where: {
        StreetAddressNormalization.matches(address, $0.address)
          && StreetAddressNormalization.sharesPlaceNameWord(entry.name, $0.name)
      }) {
      return .matched(addressMatch)
    }
    return .uncertain(orderedCandidates)
  }

  private static func nameMatches(_ expectedName: String, _ foundName: String) -> Bool {
    let expected = PlaceNameNormalization.normalized(expectedName)
    let found = PlaceNameNormalization.normalized(foundName)
    return !found.isEmpty && !expected.isEmpty && (found == expected || found.contains(expected) || expected.contains(found))
  }

  private static func isThrottled(_ error: any Error) -> Bool {
    let error = error as NSError
    return error.domain == MKErrorDomain && error.code == MKError.loadingThrottled.rawValue
  }

  private static func isPlacemarkNotFound(_ error: any Error) -> Bool {
    let error = error as NSError
    return error.domain == MKErrorDomain && error.code == MKError.placemarkNotFound.rawValue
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
