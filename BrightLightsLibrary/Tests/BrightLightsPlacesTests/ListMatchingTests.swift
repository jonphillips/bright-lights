import BrightLightsExtraction
import BrightLightsPlaces
import CustomDump
import Clocks
import Dependencies
import DependenciesTestSupport
import Foundation
import MapPlacesKit
import MapKit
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
    let results = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = ImmediateClock()
    } operation: {
      try await ListMatching().match(entries)
    }
    if case let .matched(place) = results.matches[0] { #expect(place.name == "Cafe Etoile") }
    else { Issue.record("Expected normalized exact match") }
    if case let .matched(place) = results.matches[1] { #expect(place.name == "Tiny Shoppe") }
    else { Issue.record("Expected contained match") }
    if case let .uncertain(candidates) = results.matches[2] { #expect(candidates == [mismatch]) }
    else { Issue.record("Expected uncertain match") }
    #expect(results.matches[3] == .searchFailed)
    #expect(results.matches[4] == .notFound)
    expectNoDifference(results.matches.map(\.outcome), ["Matched", "Matched", "Uncertain", "Search failed", "Not found"])
  }

  @Test("a failed search is reported without discarding the other matches")
  func oneSearchFailureKeepsOtherResults() async throws {
    let unavailableCalls = SearchCallCounter()
    let cafe = MapPlace(id: UUID(), name: "Sample Cafe", latitude: 40.7, longitude: -73.9)
    let maybe = MapPlace(id: UUID(), name: "Nearby Place", latitude: 40.7, longitude: -73.9)
    let client = MapPlaceSearchClient(
      search: { query, _ in
        switch query {
        case "Sample Cafe": [cafe]
        case "Possible Cafe": [maybe]
        case "Unavailable":
          _ = await unavailableCalls.next()
          throw URLError(.notConnectedToInternet)
        default: []
        }
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let entries = ["Sample Cafe", "Possible Cafe", "Missing Cafe", "Unavailable"].map {
      ExtractedListEntry(name: $0)
    }
    let results = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = ImmediateClock()
    } operation: {
      try await ListMatching().match(entries)
    }
    expectNoDifference(results.matches.map(\.outcome), ["Matched", "Uncertain", "Not found", "Search failed"])
    #expect(await unavailableCalls.count == 1)
  }

  @Test("cancellation propagates through a failed MapKit search")
  func cancellationPropagates() async throws {
    let client = MapPlaceSearchClient(
      search: { _, _ in throw CancellationError() },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    await #expect(throws: CancellationError.self) {
      try await withDependencies {
        $0.mapPlaceSearch = client
        $0.continuousClock = ImmediateClock()
      } operation: {
        try await ListMatching().match([ExtractedListEntry(name: "Cancelled")])
      }
    }
  }

  @Test("uses the printed address before the area and normalizes ampersands")
  func addressQueryAndAmpersand() async throws {
    let place = MapPlace(id: UUID(), name: "A&A Bake & Doubles Shop", latitude: 40.7, longitude: -73.9)
    let client = MapPlaceSearchClient(
      search: { query, _ in
        #expect(query == "A&A Bake and Doubles, 12-34 Example Street")
        return [place]
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let result = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = ImmediateClock()
    } operation: {
      try await ListMatching().match([ExtractedListEntry(
        name: "A&A Bake and Doubles", area: "Queens", address: "12-34 Example Street"
      )])
    }
    #expect(result.matches.first?.outcome == "Matched")
    #expect(PlaceNameNormalization.normalized("A&A Bake & Doubles Shop").contains(
      PlaceNameNormalization.normalized("A&A Bake and Doubles")
    ))
  }

  @Test("retries a throttled MapKit search after thirty seconds")
  func throttledSearchRetries() async throws {
    let clock = TestClock<Duration>()
    let calls = SearchCallCounter()
    let place = MapPlace(id: UUID(), name: "Sample Cafe", latitude: 40.7, longitude: -73.9)
    let client = MapPlaceSearchClient(
      search: { _, _ in
        let call = await calls.next()
        if call == 1 { throw NSError(domain: MKErrorDomain, code: Int(MKError.loadingThrottled.rawValue)) }
        return [place]
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let task = Task {
      try await withDependencies {
        $0.mapPlaceSearch = client
        $0.continuousClock = clock
      } operation: {
        try await ListMatching().match([ExtractedListEntry(name: "Sample Cafe")])
      }
    }
    while await calls.count < 1 { await Task.yield() }
    for _ in 0..<10 { await Task.yield() }
    await clock.advance(by: .seconds(29))
    #expect(await calls.count == 1)
    await clock.advance(by: .seconds(1))
    while await calls.count < 2 { await Task.yield() }
    let result = try await task.value
    #expect(result.matches.first?.outcome == "Matched")
    #expect(result.throttleRetries == 1)
    #expect(await calls.count == 2)
  }

  @Test("two throttled retries end as search failed")
  func repeatedThrottlingFailsAfterTwoRetries() async throws {
    let clock = TestClock<Duration>()
    let calls = SearchCallCounter()
    let client = MapPlaceSearchClient(
      search: { _, _ in
        _ = await calls.next()
        throw NSError(domain: MKErrorDomain, code: Int(MKError.loadingThrottled.rawValue))
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let task = Task {
      try await withDependencies {
        $0.mapPlaceSearch = client
        $0.continuousClock = clock
      } operation: {
        try await ListMatching().match([ExtractedListEntry(name: "Sample Cafe")])
      }
    }
    while await calls.count < 1 { await Task.yield() }
    for retry in 1...2 {
      for _ in 0..<10 { await Task.yield() }
      await clock.advance(by: .seconds(29))
      #expect(await calls.count == retry)
      await clock.advance(by: .seconds(1))
      while await calls.count < retry + 1 { await Task.yield() }
    }
    let result = try await task.value
    #expect(result.matches == [.searchFailed])
    #expect(result.throttleRetries == 2)
    #expect(await calls.count == 3)
  }

  @Test("falls back from address to area and then name")
  func queryFallbacks() async throws {
    let queries = SearchQueries()
    let client = MapPlaceSearchClient(
      search: { query, _ in await queries.append(query); return [] },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    _ = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = ImmediateClock()
    } operation: {
      try await ListMatching().match([
        ExtractedListEntry(name: "Cafe A", area: "Queens", address: "1 Example Street"),
        ExtractedListEntry(name: "Cafe B", area: "Brooklyn"),
        ExtractedListEntry(name: "Cafe C")
      ])
    }
    let values = await queries.values
    expectNoDifference(values, ["Cafe A, 1 Example Street", "Cafe B, Brooklyn", "Cafe C"])
  }

  @Test("starts five searches one and a half seconds apart")
  func spacesSearches() async throws {
    let clock = TestClock<Duration>()
    let start = clock.now
    let starts = SearchStartTimes()
    let client = MapPlaceSearchClient(
      search: { _, _ in
        await starts.record(start.duration(to: clock.now))
        return []
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let task = Task {
      try await withDependencies {
        $0.mapPlaceSearch = client
        $0.continuousClock = clock
      } operation: {
        try await ListMatching().match((1...5).map { ExtractedListEntry(name: "Sample \($0)") })
      }
    }
    for expectedCount in 1...5 {
      while await starts.count < expectedCount { await Task.yield() }
      if expectedCount < 5 {
        for _ in 0..<10 { await Task.yield() }
        await clock.advance(by: .seconds(1.5))
      }
    }
    let result = try await task.value
    #expect(result.matches.count == 5)
    #expect(await starts.count == 5)
    #expect(await starts.starts == [.zero, .seconds(1.5), .seconds(3), .seconds(4.5), .seconds(6)])
  }
}

private actor SearchCallCounter {
  private(set) var count = 0
  func next() -> Int { count += 1; return count }
}

private actor SearchStartTimes {
  private(set) var count = 0
  private(set) var starts: [Duration] = []
  func record(_ elapsed: Duration) { starts.append(elapsed); count += 1 }
}

private actor SearchQueries {
  private(set) var values: [String] = []
  func append(_ query: String) { values.append(query) }
}
