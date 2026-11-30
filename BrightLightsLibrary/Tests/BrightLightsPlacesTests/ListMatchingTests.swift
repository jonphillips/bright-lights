import BrightLightsExtraction
import BrightLightsPlaces
import CustomDump
import Dependencies
import DependenciesTestSupport
import Foundation
import MapPlacesKit
import Testing

@Suite struct ListMatchingTests {
  @Test("matches normalized names, leaves near misses uncertain, and reports missing places")
  func matching() async throws {
    let region = MapPlace(id: UUID(), name: "Cafe Etoile", latitude: 40.7, longitude: -73.9, address: "Queens, NY")
    let contained = MapPlace(id: UUID(), name: "Tiny Shoppe", latitude: 40.7, longitude: -73.9)
    let mismatch = MapPlace(id: UUID(), name: "Different Restaurant", latitude: 40.7, longitude: -73.9)
    let client = MapPlaceSearchClient(
      search: { query, scope in
        guard scope == .biasedRegions([PlaceSearchRegions.newYork]) else {
          Issue.record("Expected the shared New York bias")
          return []
        }
        return switch query {
        case "The Café Étoile, Queens": [region]
        case "Tiny Shop": [contained]
        case "Made-up Name": [mismatch]
        case "Fails": throw URLError(.notConnectedToInternet)
        default: []
        }
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let entries = ["The Café Étoile", "Tiny Shop", "Made-up Name", "Fails", "No Results"].map {
      ExtractedListEntry(name: $0, area: $0 == "The Café Étoile" ? "Queens" : nil)
    }
    let results = try await withDependencies { $0.mapPlaceSearch = client } operation: {
      try await ListMatching().match(entries)
    }
    if case let .matched(place) = results[0] { #expect(place.name == "Cafe Etoile") }
    else { Issue.record("Expected normalized exact match") }
    if case let .matched(place) = results[1] { #expect(place.name == "Tiny Shoppe") }
    else { Issue.record("Expected contained match") }
    if case let .uncertain(candidates) = results[2] { #expect(candidates == [mismatch]) }
    else { Issue.record("Expected uncertain match") }
    #expect(results[3] == .searchFailed)
    #expect(results[4] == .notFound)
    expectNoDifference(results.map(\.outcome), ["Matched", "Matched", "Uncertain", "Search failed", "Not found"])
  }

  @Test("a failed search is reported without discarding the other matches")
  func oneSearchFailureKeepsOtherResults() async throws {
    let cafe = MapPlace(id: UUID(), name: "Sample Cafe", latitude: 40.7, longitude: -73.9)
    let maybe = MapPlace(id: UUID(), name: "Nearby Place", latitude: 40.7, longitude: -73.9)
    let client = MapPlaceSearchClient(
      search: { query, _ in
        switch query {
        case "Sample Cafe": [cafe]
        case "Possible Cafe": [maybe]
        case "Unavailable": throw URLError(.notConnectedToInternet)
        default: []
        }
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let entries = ["Sample Cafe", "Possible Cafe", "Missing Cafe", "Unavailable"].map {
      ExtractedListEntry(name: $0)
    }
    let results = try await withDependencies { $0.mapPlaceSearch = client } operation: {
      try await ListMatching().match(entries)
    }
    expectNoDifference(results.map(\.outcome), ["Matched", "Uncertain", "Not found", "Search failed"])
  }

  @Test("cancellation propagates through a failed MapKit search")
  func cancellationPropagates() async throws {
    let client = MapPlaceSearchClient(
      search: { _, _ in throw CancellationError() },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    await #expect(throws: CancellationError.self) {
      try await withDependencies { $0.mapPlaceSearch = client } operation: {
        try await ListMatching().match([ExtractedListEntry(name: "Cancelled")])
      }
    }
  }
}
