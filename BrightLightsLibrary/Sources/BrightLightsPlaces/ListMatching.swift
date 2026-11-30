import Dependencies
import BrightLightsExtraction
import Foundation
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
    func candidate(_ place: MapPlace) -> Candidate {
      Candidate(name: place.name, address: place.address ?? place.regionName)
    }
    return switch self {
    case let .matched(place): [candidate(place)]
    case let .uncertain(places): places.map(candidate)
    case .notFound: []
    case .searchFailed: []
    }
  }
}

/// Matches printed list names against Apple Maps. Fidelity is review-dependent: ambiguous candidates
/// remain visible so the review surface can expose the interpretation before anything is saved.
public struct ListMatching: Sendable {
  // M5 S2 caps Apple Maps lookups at four in flight at once.
  private static let maxConcurrentSearches = 4
  @Dependency(\.mapPlaceSearch) private var searchClient

  public init() {}

  public func match(_ entries: [ExtractedListEntry]) async throws -> [ListMatch] {
    let scope = MapPlaceSearchScope.biasedRegions([PlaceSearchRegions.newYork])
    var results = Array<ListMatch?>(repeating: nil, count: entries.count)
    try await withThrowingTaskGroup(of: (Int, ListMatch).self) { group in
      var next = 0
      func add(_ index: Int) {
        let entry = entries[index]
        let query = [entry.name, entry.area].compactMap { $0 }.joined(separator: ", ")
        group.addTask {
          do {
            let candidates = Array(try await searchClient.search(query, scope).prefix(3))
            guard let best = candidates.first else { return (index, .notFound) }
            let expected = PlaceNameNormalization.normalized(entry.name)
            let found = PlaceNameNormalization.normalized(best.name)
            let isMatch = !found.isEmpty && !expected.isEmpty
              && (found == expected || found.contains(expected) || expected.contains(found))
            return (index, isMatch ? .matched(best) : .uncertain(candidates))
          } catch is CancellationError {
            throw CancellationError()
          } catch {
            return (index, .searchFailed)
          }
        }
      }
      while next < min(Self.maxConcurrentSearches, entries.count) { add(next); next += 1 }
      while let (index, result) = try await group.next() {
        results[index] = result
        if next < entries.count { add(next); next += 1 }
      }
    }
    return results.map { $0 ?? .notFound }
  }

}
