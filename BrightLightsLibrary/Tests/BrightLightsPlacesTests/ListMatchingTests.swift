import BrightLightsExtraction
@testable import BrightLightsPlaces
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
      search: { _, _ in [] },
      searchPointsOfInterest: { query, scope in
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
    let reported = SearchResultRecorder()
    let results = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = ImmediateClock()
    } operation: {
      try await ListMatching().match(entries, onResult: { index, match, step in
        await reported.append(index, match, step)
      })
    }
    if case let .matched(place) = results.matches[0] { #expect(place.name == "Cafe Etoile") }
    else { Issue.record("Expected normalized exact match") }
    if case let .matched(place) = results.matches[1] { #expect(place.name == "Tiny Shoppe") }
    else { Issue.record("Expected contained match") }
    if case let .uncertain(candidates) = results.matches[2] { #expect(candidates == [mismatch]) }
    else { Issue.record("Expected uncertain match") }
    #expect(results.matches[3] == .searchFailed)
    #expect(results.matches[4] == .notFound)
    #expect(results.foundAt == [.area, .name, .name, nil, nil])
    let reportedValues = await reported.values
    #expect(reportedValues.map(\.0) == Array(entries.indices))
    #expect(reportedValues.map(\.1) == results.matches)
    #expect(reportedValues.map(\.2) == results.foundAt)
    expectNoDifference(results.matches.map(\.outcome), ["Matched", "Matched", "Uncertain", "Search failed", "Not found"])
  }

  @Test("coordinates search first and match nearby name-word candidates")
  func coordinateSearch() async throws {
    let origin = CLLocation(latitude: 40.7, longitude: -73.95)
    let nearbyCoordinate = CLLocationCoordinate2D(latitude: 40.7008, longitude: -73.95)
    let nearby = MapPlace(id: UUID(), name: "Greenpoint Fish Market", latitude: nearbyCoordinate.latitude,
      longitude: nearbyCoordinate.longitude)
    let distant = MapPlace(id: UUID(), name: "Other Cafe", latitude: 40.704, longitude: -73.95)
    let distantSharedWord = MapPlace(id: UUID(), name: "Far Bakery", latitude: 40.704, longitude: -73.95)
    let distantExactName = MapPlace(id: UUID(), name: "Near Cafe", latitude: 40.7035, longitude: -73.95)
    let scopes = SearchScopes()
    let client = MapPlaceSearchClient(
      search: { _, _ in [] },
      searchPointsOfInterest: { query, scope in
        await scopes.append(scope)
        if case .viewport = scope {
          if query == "Fish & Lobster Co." { return [nearby, distant] }
          if query == "Far Cafe" { return [distantSharedWord] }
          if query == "Near Cafe" { return [distant, distantExactName] }
        }
        return []
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let result = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = ImmediateClock()
    } operation: {
      try await ListMatching().match([
        ExtractedListEntry(name: "Fish & Lobster Co.", address: "12 Example St",
          latitude: origin.coordinate.latitude, longitude: origin.coordinate.longitude),
        ExtractedListEntry(name: "Far Cafe", latitude: origin.coordinate.latitude, longitude: origin.coordinate.longitude),
        ExtractedListEntry(name: "Near Cafe", latitude: origin.coordinate.latitude, longitude: origin.coordinate.longitude)
      ])
    }
    #expect(result.foundAt == [.coordinates, .coordinates, .coordinates])
    #expect(result.matches[0] == .matched(nearby))
    // 440 m away and sharing only a word: not matched by distance.
    #expect(result.matches[1] == .uncertain([distantSharedWord]))
    // Past 150 m an exact name still matches by the name rule once candidates are ordered nearest first.
    #expect(result.matches[2] == .matched(distantExactName))
    let recordedScopes = await scopes.values
    #expect(recordedScopes.count == 3)
    if case .viewport = recordedScopes[0] {} else { Issue.record("Expected a coordinate viewport first") }
  }

  @Test("placemark-not-found widens each query, while another error stops immediately")
  func placemarkNotFoundWidens() async throws {
    let queries = SearchQueries()
    let calls = SearchCallCounter()
    let client = MapPlaceSearchClient(
      search: { _, _ in [] },
      searchPointsOfInterest: { query, _ in
        await queries.append(query)
        let call = await calls.next()
        if call < 4 { throw NSError(domain: MKErrorDomain, code: Int(MKError.placemarkNotFound.rawValue)) }
        throw URLError(.notConnectedToInternet)
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let results = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = ImmediateClock()
    } operation: {
      try await ListMatching().match([
        ExtractedListEntry(name: "Little Bakery at Big Cafe", area: "Queens", address: "12 Example Street"),
        ExtractedListEntry(name: "Unavailable", area: "Queens", address: "1 Example Street")
      ])
    }
    #expect(results.matches == [.notFound, .searchFailed])
    #expect(await calls.count == 4)
    let values = await queries.values
    expectNoDifference(values, [
      "Little Bakery at Big Cafe, 12 Example Street",
      "Little Bakery at Big Cafe, Queens",
      "Little Bakery at Big Cafe",
      "Unavailable, 1 Example Street"
    ])
  }

  @Test("widens from address to area, then stops on the first candidates")
  func queryLadderStopsOnCandidates() async throws {
    let queries = SearchQueries()
    let cafe = MapPlace(id: UUID(), name: "Cafe Two", latitude: 40.7, longitude: -73.9)
    let client = MapPlaceSearchClient(
      search: { _, _ in [] },
      searchPointsOfInterest: { query, _ in
        await queries.append(query)
        return query == "Cafe Two, Queens" ? [cafe] : []
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let result = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = ImmediateClock()
    } operation: {
      try await ListMatching().match([
        ExtractedListEntry(name: "Cafe Two", area: "Queens", address: "1 Example Street"),
        ExtractedListEntry(name: "Cafe Three")
      ])
    }
    #expect(result.matches[0] == .matched(cafe))
    #expect(result.foundAt == [.area, nil])
    let values = await queries.values
    expectNoDifference(values, [
      "Cafe Two, 1 Example Street", "Cafe Two, Queens", "Cafe Three"
    ])
  }

  @Test("paces fallback queries one and a half seconds apart")
  func fallbackQueryPacing() async throws {
    let clock = ImmediateClock<Duration>()
    let start = clock.now
    let starts = SearchStartTimes()
    let client = MapPlaceSearchClient(
      search: { _, _ in [] },
      searchPointsOfInterest: { _, _ in
        await starts.record(start.duration(to: clock.now))
        return []
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let result = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = clock
    } operation: {
      try await ListMatching().match([
        ExtractedListEntry(name: "Sample Cafe", area: "Queens", address: "1 Example Street")
      ])
    }
    #expect(result.matches == [.notFound])
    #expect(await starts.starts == [.zero, .seconds(1.5), .seconds(3)])
  }

  @Test("finds an entry by name when its printed address search has no result")
  func inventedNameFoundAfterAddressMiss() async throws {
    let cafe = MapPlace(
      id: UUID(), name: "Big Cafe Grill", latitude: 40.7, longitude: -73.9,
      address: "12 Example Street, Queens, NY"
    )
    let queries = SearchQueries()
    let client = MapPlaceSearchClient(
      search: { _, _ in [] },
      searchPointsOfInterest: { query, _ in
        await queries.append(query)
        return query == "Little Bakery at Big Cafe" ? [cafe] : []
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let result = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = ImmediateClock()
    } operation: {
      try await ListMatching().match([
        ExtractedListEntry(name: "Little Bakery at Big Cafe", area: "Queens", address: "12 Example Street")
      ])
    }
    #expect(result.matches == [.matched(cafe)])
    #expect(result.foundAt == [.name])
    let values = await queries.values
    expectNoDifference(values, [
      "Little Bakery at Big Cafe, 12 Example Street", "Little Bakery at Big Cafe, Queens",
      "Little Bakery at Big Cafe"
    ])
  }

  @Test("a failed search is reported without discarding the other matches")
  func oneSearchFailureKeepsOtherResults() async throws {
    let unavailableCalls = SearchCallCounter()
    let cafe = MapPlace(id: UUID(), name: "Sample Cafe", latitude: 40.7, longitude: -73.9)
    let maybe = MapPlace(id: UUID(), name: "Nearby Place", latitude: 40.7, longitude: -73.9)
    let client = MapPlaceSearchClient(
      search: { _, _ in [] },
      searchPointsOfInterest: { query, _ in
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
      search: { _, _ in [] },
      searchPointsOfInterest: { _, _ in throw CancellationError() },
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

  @Test("reports completed rows before cancellation")
  func reportsResultsBeforeCancellation() async throws {
    let calls = SearchCallCounter()
    let reported = SearchResultRecorder()
    let client = MapPlaceSearchClient(search: { _, _ in [] }, searchPointsOfInterest: { query, _ in
      let call = await calls.next()
      if call == 4 { throw CancellationError() }
      return [MapPlace(id: UUID(), name: query, latitude: 40.7, longitude: -73.9)]
    }, complete: { _, _ in [] }, resolve: { _ in nil })
    await #expect(throws: CancellationError.self) {
      try await withDependencies {
        $0.mapPlaceSearch = client
        $0.continuousClock = ImmediateClock()
      } operation: {
        try await ListMatching().match((1...5).map { ExtractedListEntry(name: "Place \($0)") },
          onResult: { index, match, step in await reported.append(index, match, step) })
      }
    }
    #expect(await reported.values.map(\.0) == [0, 1, 2])
  }

  @Test("uses the printed address before the area and normalizes ampersands")
  func addressQueryAndAmpersand() async throws {
    let place = MapPlace(id: UUID(), name: "A&A Bake & Doubles Shop", latitude: 40.7, longitude: -73.9)
    let client = MapPlaceSearchClient(
      search: { _, _ in [] },
      searchPointsOfInterest: { query, _ in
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

  @Test("uses the POI search and never the broader place search")
  func searchesPointsOfInterest() async throws {
    let cafe = MapPlace(id: UUID(), name: "Sample Cafe", latitude: 40.7, longitude: -73.9)
    let client = MapPlaceSearchClient(
      search: { _, _ in
        Issue.record("List matching should use points-of-interest search")
        return []
      },
      searchPointsOfInterest: { query, scope in
        #expect(query == "Sample Cafe")
        #expect(scope == .biasedRegions([PlaceSearchRegions.newYork]))
        return [cafe]
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )

    let result = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = ImmediateClock()
    } operation: {
      try await ListMatching().match([ExtractedListEntry(name: "Sample Cafe")])
    }

    #expect(result.matches == [.matched(cafe)])
  }

  @Test("the printed address settles a near-miss only for the same street and a shared name word")
  func printedAddressSettlesNearMisses() async throws {
    let rightStreet = MapPlace(
      id: UUID(), name: "Big Cafe Grill", latitude: 40.7, longitude: -73.9,
      address: "12 Example Ave, Queens, NY"
    )
    let wrongHouse = MapPlace(
      id: UUID(), name: "Big Cafe Grill", latitude: 40.7, longitude: -73.9,
      address: "14 Example Avenue, Queens, NY"
    )
    let unrelatedName = MapPlace(
      id: UUID(), name: "Other Place", latitude: 40.7, longitude: -73.9,
      address: "12 Example Avenue, Queens, NY"
    )
    let ordinalStreet = MapPlace(
      id: UUID(), name: "Big Cafe Pizza", latitude: 40.7, longitude: -73.9,
      address: "37 Rd"
    )
    let client = MapPlaceSearchClient(
      search: { _, _ in [] },
      searchPointsOfInterest: { query, _ in
        switch query {
        case "Little Bakery at Big Cafe, 12 Example Avenue": [rightStreet, wrongHouse, unrelatedName]
        case "Little Bakery at Big Cafe, 14 Example Avenue": [rightStreet]
        case "Little Bakery at Sample Bar, 12 Example Avenue": [unrelatedName]
        case "Little Bakery at Big Cafe, 37th Road": [ordinalStreet]
        default: []
        }
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )

    let result = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = ImmediateClock()
    } operation: {
      try await ListMatching().match([
        ExtractedListEntry(name: "Little Bakery at Big Cafe", address: "12 Example Avenue"),
        ExtractedListEntry(name: "Little Bakery at Big Cafe", address: "14 Example Avenue"),
        ExtractedListEntry(name: "Little Bakery at Sample Bar", address: "12 Example Avenue"),
        ExtractedListEntry(name: "Little Bakery at Big Cafe", address: "37th Road"),
      ])
    }

    #expect(result.matches[0] == .matched(rightStreet))
    #expect(result.matches[1] == .uncertain([rightStreet]))
    #expect(result.matches[2] == .uncertain([unrelatedName]))
    #expect(result.matches[3] == .matched(ordinalStreet))
  }

  @Test("street addresses compare house number, directions, suffixes and ordinals")
  func streetAddressComparison() {
    #expect(StreetAddressNormalization.matches(
      "205 East Example Street", "205 E Example St, New York, NY 10002, United States"
    ))
    #expect(StreetAddressNormalization.matches("73-01 37th Road, Jackson Heights", "73-01 37th Rd, Queens, NY"))
    #expect(StreetAddressNormalization.matches("12 Example Ave Ste 3", "12 Example Avenue, Queens, NY"))
    #expect(!StreetAddressNormalization.matches("123 Avenue A", "123 Avenue B, New York, NY"))
    #expect(!StreetAddressNormalization.matches("Example Avenue", "Example Ave, Queens, NY"))
  }

  @Test("retries a throttled MapKit search after thirty seconds")
  func throttledSearchRetries() async throws {
    let clock = ImmediateClock<Duration>()
    let start = clock.now
    let starts = SearchStartTimes()
    let place = MapPlace(id: UUID(), name: "Sample Cafe", latitude: 40.7, longitude: -73.9)
    let client = MapPlaceSearchClient(
      search: { _, _ in [] },
      searchPointsOfInterest: { _, _ in
        await starts.record(start.duration(to: clock.now))
        if await starts.count == 1 {
          throw NSError(domain: MKErrorDomain, code: Int(MKError.loadingThrottled.rawValue))
        }
        return [place]
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let result = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = clock
    } operation: {
      try await ListMatching().match([ExtractedListEntry(name: "Sample Cafe")])
    }
    #expect(result.matches.first?.outcome == "Matched")
    #expect(result.throttleRetries == 1)
    #expect(await starts.starts == [.zero, .seconds(30)])
  }

  @Test("two throttled retries end as search failed")
  func repeatedThrottlingFailsAfterTwoRetries() async throws {
    let clock = ImmediateClock<Duration>()
    let start = clock.now
    let starts = SearchStartTimes()
    let client = MapPlaceSearchClient(
      search: { _, _ in [] },
      searchPointsOfInterest: { _, _ in
        await starts.record(start.duration(to: clock.now))
        throw NSError(domain: MKErrorDomain, code: Int(MKError.loadingThrottled.rawValue))
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let result = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = clock
    } operation: {
      try await ListMatching().match([ExtractedListEntry(name: "Sample Cafe")])
    }
    #expect(result.matches == [.searchFailed])
    #expect(result.throttleRetries == 2)
    #expect(await starts.starts == [.zero, .seconds(30), .seconds(60)])
  }

  @Test("falls back from address to area and then name")
  func queryFallbacks() async throws {
    let queries = SearchQueries()
    let client = MapPlaceSearchClient(
      search: { _, _ in [] },
      searchPointsOfInterest: { query, _ in await queries.append(query); return [] },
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
    expectNoDifference(values, [
      "Cafe A, 1 Example Street", "Cafe A, Queens", "Cafe A",
      "Cafe B, Brooklyn", "Cafe B", "Cafe C"
    ])
  }

  @Test("starts five one-second searches one and a half seconds apart")
  func spacesSearchesStartToStart() async throws {
    let clock = ImmediateClock<Duration>()
    let start = clock.now
    let starts = SearchStartTimes()
    let client = MapPlaceSearchClient(
      search: { _, _ in [] },
      searchPointsOfInterest: { _, _ in
        await starts.record(start.duration(to: clock.now))
        try await clock.sleep(for: .seconds(1))
        return []
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let result = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = clock
    } operation: {
      try await ListMatching().match((1...5).map { ExtractedListEntry(name: "Sample \($0)") })
    }
    #expect(result.matches.count == 5)
    #expect(await starts.count == 5)
    #expect(await starts.starts == [.zero, .seconds(1.5), .seconds(3), .seconds(4.5), .seconds(6)])
  }

  @Test("starts the next search immediately when the previous one took over the interval")
  func slowSearchesDoNotWaitAgain() async throws {
    let clock = ImmediateClock<Duration>()
    let start = clock.now
    let starts = SearchStartTimes()
    let client = MapPlaceSearchClient(
      search: { _, _ in [] },
      searchPointsOfInterest: { _, _ in
        await starts.record(start.duration(to: clock.now))
        try await clock.sleep(for: .seconds(2))
        return []
      },
      complete: { _, _ in [] },
      resolve: { _ in nil }
    )
    let result = try await withDependencies {
      $0.mapPlaceSearch = client
      $0.continuousClock = clock
    } operation: {
      try await ListMatching().match((1...3).map { ExtractedListEntry(name: "Sample \($0)") })
    }
    #expect(result.matches.count == 3)
    #expect(await starts.starts == [.zero, .seconds(2), .seconds(4)])
  }
}

private actor SearchResultRecorder {
  private(set) var values: [(Int, ListMatch, ListSearchStep?)] = []
  func append(_ index: Int, _ match: ListMatch, _ step: ListSearchStep?) { values.append((index, match, step)) }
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

private actor SearchScopes {
  private(set) var values: [MapPlaceSearchScope] = []
  func append(_ scope: MapPlaceSearchScope) { values.append(scope) }
}
