@testable import BrightLightsPlaces
import Clocks
import Dependencies
import Foundation
import MapPlacesKit
import Testing

@Suite
@MainActor
struct StagedPlaceMatchingTests {
  @Test func aNewMatcherUsesMatchingCachedEntriesWithoutSearchingAgain() async throws {
    let fileURL = URL(fileURLWithPath: "/inbox/set.blplaces")
    let contract = try BLPlacesContract.decode(#"{"title":"Chat picks","places":[{"name":"Cafe One","area":"Queens","why":"Try it"},{"name":"Cafe Two","why":"Try it"}]}"#)
    let cache = MatchCache()
    let searches = MatchSearchCounter()
    let files = StagedPlaceMatchFiles(
      read: { url in await cache.read(url) },
      write: { values, url in await cache.write(values, at: url) },
      remove: { url in await cache.remove(url) },
      cachedFiles: { await cache.urls }
    )
    let search = MapPlaceSearchClient(search: { _, _ in [] }, searchPointsOfInterest: { query, _ in
      _ = await searches.record(query)
      return [MapPlace(id: UUID(), name: query, latitude: 40.7, longitude: -73.9)]
    }, complete: { _, _ in [] }, resolve: { _ in nil })

    try await withDependencies {
      $0.mapPlaceSearch = search
      $0.continuousClock = ImmediateClock()
      $0.stagedPlaceMatchFiles = files
    } operation: {
      let first = StagedPlaceMatching()
      await first.enqueue(contract, fileURL: fileURL)
      await first.waitForMatching(fileURL)
      #expect(first.progress[fileURL]?.done == 2)

      let second = StagedPlaceMatching()
      await second.enqueue(contract, fileURL: fileURL)
      #expect(second.progress[fileURL]?.done == 2)
      #expect(await searches.queries.count == 2)

      let changed = try BLPlacesContract.decode(#"{"title":"Chat picks","places":[{"name":"Cafe One","area":"Manhattan","why":"Try it"},{"name":"Cafe Two","why":"Try it"}]}"#)
      let third = StagedPlaceMatching()
      await third.enqueue(changed, fileURL: fileURL)
      await third.waitForMatching(fileURL)
      #expect(third.progress[fileURL]?.done == 2)
      #expect(await searches.queries.count == 3)
    }
  }

  @Test func searchFailuresAreShownButNotCachedAndRetryOnNextEnqueue() async throws {
    let fileURL = URL(fileURLWithPath: "/inbox/retry.blplaces")
    let contract = try BLPlacesContract.decode(#"{"title":"Chat picks","places":[{"name":"Retry Cafe","why":"Try it"},{"name":"Cafe Two","why":"Try it"}]}"#)
    let cache = MatchCache()
    let searches = MatchSearchCounter()
    let files = StagedPlaceMatchFiles(read: { await cache.read($0) },
      write: { await cache.write($0, at: $1) }, remove: { await cache.remove($0) }, cachedFiles: { await cache.urls })
    let search = MapPlaceSearchClient(search: { _, _ in [] }, searchPointsOfInterest: { query, _ in
      let count = await searches.record(query)
      if count == 1 { throw URLError(.notConnectedToInternet) }
      return [MapPlace(id: UUID(), name: query, latitude: 40.7, longitude: -73.9)]
    }, complete: { _, _ in [] }, resolve: { _ in nil })

    await withDependencies {
      $0.mapPlaceSearch = search
      $0.continuousClock = ImmediateClock()
      $0.stagedPlaceMatchFiles = files
    } operation: {
      let first = StagedPlaceMatching()
      await first.enqueue(contract, fileURL: fileURL)
      await first.waitForMatching(fileURL)
      #expect(first.progress[fileURL]?.results[0]?.match == .searchFailed)
      #expect(await cache.read(fileURL).map(\.index) == [1])

      let retry = StagedPlaceMatching()
      await retry.enqueue(contract, fileURL: fileURL)
      await retry.waitForMatching(fileURL)
      #expect(retry.progress[fileURL]?.results[0]?.match != .searchFailed)
      #expect(retry.progress[fileURL]?.done == 2)
      #expect(await searches.queries.count == 3)
    }
  }
}

private actor MatchCache {
  private var values: [URL: [CachedResult]] = [:]
  var urls: [URL] { values.keys.map { $0.appendingPathExtension("json") } }
  func read(_ url: URL) -> [CachedResult] { values[url] ?? [] }
  func write(_ results: [CachedResult], at url: URL) { values[url] = results }
  func remove(_ url: URL) { values[url] = nil }
}

private actor MatchSearchCounter {
  private(set) var queries: [String] = []
  func record(_ query: String) -> Int {
    queries.append(query)
    return queries.count
  }
}
