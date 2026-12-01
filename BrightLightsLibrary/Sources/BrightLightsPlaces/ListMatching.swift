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
    for (index, entry) in entries.enumerated() {
      if index > 0 { try await clock.sleep(for: Self.searchInterval) }
      let query = [entry.name, entry.address ?? entry.area].compactMap { $0 }.joined(separator: ", ")
      var attempt = 0
      let result: ListMatch
      while true {
        try Task.checkCancellation()
        do {
          let candidates = Array(try await searchClient.search(query, scope).prefix(3))
          guard let best = candidates.first else { result = .notFound; break }
          let expected = PlaceNameNormalization.normalized(entry.name)
          let found = PlaceNameNormalization.normalized(best.name)
          let isMatch = !found.isEmpty && !expected.isEmpty
            && (found == expected || found.contains(expected) || expected.contains(found))
          result = isMatch ? .matched(best) : .uncertain(candidates)
          break
        } catch is CancellationError {
          throw CancellationError()
        } catch {
          guard Self.isThrottled(error), attempt < 2 else { result = .searchFailed; break }
          attempt += 1
          retries += 1
          try await clock.sleep(for: Self.throttleDelay)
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
