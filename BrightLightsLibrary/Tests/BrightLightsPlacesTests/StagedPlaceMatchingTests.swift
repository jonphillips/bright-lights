@testable import BrightLightsPlaces
import Clocks
import Dependencies
import BrightLightsSchema
import Foundation
import MapPlacesKit
import Testing

@Suite
@MainActor
struct StagedPlaceMatchingTests {
  @Test func startsNewestSetFirstAndOpeningAnOlderSetMovesItAhead() async throws {
    let newerURL = URL(fileURLWithPath: "/inbox/newer.blplaces")
    let olderURL = URL(fileURLWithPath: "/inbox/older.blplaces")
    let newer = try contract("Newer Cafe")
    let older = try contract("Older Cafe")
    let cache = MatchCache()
    let search = ControlledSearch()
    try await withDependencies {
      $0.mapPlaceSearch = search.client
      $0.continuousClock = ImmediateClock()
      $0.stagedPlaceMatchFiles = cache.client
    } operation: {
      let matching = StagedPlaceMatching()
      await matching.enqueue(older, fileURL: olderURL, stagedAt: Date(timeIntervalSince1970: 10), startWorker: false)
      await matching.enqueue(newer, fileURL: newerURL, stagedAt: Date(timeIntervalSince1970: 20), startWorker: false)
      matching.startQueuedMatching()
      await matching.waitForMatching(newerURL)
      await matching.waitForMatching(olderURL)
      #expect(await search.queries == ["Newer Cafe", "Older Cafe"])
      #expect(matching.progress[newerURL]?.done == 1)
      #expect(matching.progress[olderURL]?.done == 1)
      #expect(matching.progress[newerURL]?.results[0]?.match != matching.progress[olderURL]?.results[0]?.match)

      let blockerURL = URL(fileURLWithPath: "/inbox/current.blplaces")
      let current = try contract("Current Cafe")
      let matchingWithBlocker = StagedPlaceMatching()
      let blockedSearch = ControlledSearch(blocking: ["Current Cafe"])
      let blockerCache = MatchCache()
      await withDependencies {
        $0.mapPlaceSearch = blockedSearch.client
        $0.continuousClock = ImmediateClock()
        $0.stagedPlaceMatchFiles = blockerCache.client
      } operation: {
        await matchingWithBlocker.enqueue(current, fileURL: blockerURL)
        await blockedSearch.waitForQuery("Current Cafe")
        await matchingWithBlocker.enqueue(newer, fileURL: newerURL, stagedAt: Date(timeIntervalSince1970: 20), startWorker: false)
        await matchingWithBlocker.enqueue(older, fileURL: olderURL, stagedAt: Date(timeIntervalSince1970: 10), startWorker: false)
        matchingWithBlocker.prioritize(olderURL)
        await blockedSearch.release("Current Cafe")
        await matchingWithBlocker.waitForMatching(olderURL)
        let queryOrder = await blockedSearch.queries
        #expect(queryOrder.first == "Current Cafe")
        #expect(queryOrder.dropFirst().first == "Older Cafe", "Observed query order: \(queryOrder)")
      }
    }
  }

  @Test func aRepeatedEnqueueDoesNotResetResultsWhileTheNextSearchIsRunning() async throws {
    let fileURL = URL(fileURLWithPath: "/inbox/running.blplaces")
    let contract = try BLPlacesContract.decode(#"{"title":"Chat picks","places":[{"name":"Cafe One","why":"Try it"},{"name":"Cafe Two","why":"Try it"}]}"#)
    let cache = MatchCache()
    let search = ControlledSearch(blocking: ["Cafe Two"])
    await withDependencies {
      $0.mapPlaceSearch = search.client
      $0.continuousClock = ImmediateClock()
      $0.stagedPlaceMatchFiles = cache.client
    } operation: {
      let matching = StagedPlaceMatching()
      await matching.enqueue(contract, fileURL: fileURL)
      await search.waitForQuery("Cafe Two")
      #expect(matching.progress[fileURL]?.done == 1)
      await matching.enqueue(contract, fileURL: fileURL)
      #expect(matching.progress[fileURL]?.done == 1)
      await search.release("Cafe Two")
      await matching.waitForMatching(fileURL)
      #expect(matching.progress[fileURL]?.done == 2)
      #expect(await search.queries == ["Cafe One", "Cafe Two"])
    }
  }

  @Test func claimingCancelsTheRunningSearchAndRemovesItsCache() async throws {
    let fileURL = URL(fileURLWithPath: "/inbox/claimed.blplaces")
    let contract = try BLPlacesContract.decode(#"{"title":"Chat picks","places":[{"name":"Cafe One","why":"Try it"},{"name":"Cafe Two","why":"Try it"}]}"#)
    let cache = MatchCache()
    let search = ControlledSearch(blocking: ["Cafe Two"])
    await withDependencies {
      $0.mapPlaceSearch = search.client
      $0.continuousClock = ImmediateClock()
      $0.stagedPlaceMatchFiles = cache.client
    } operation: {
      let matching = StagedPlaceMatching()
      await matching.enqueue(contract, fileURL: fileURL)
      await search.waitForQuery("Cafe Two")
      #expect(await cache.read(fileURL).map(\.index) == [0])
      await matching.cancel(fileURL)
      await search.release("Cafe Two")
      await matching.waitForMatching(fileURL)
      #expect(matching.progress[fileURL] == nil)
      #expect(await cache.read(fileURL).isEmpty)
      #expect(await search.queries == ["Cafe One", "Cafe Two"])
    }
  }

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
      #expect(second.progress[fileURL]?.results == first.progress[fileURL]?.results)
      #expect(await searches.queries.count == 2)

      let changed = try BLPlacesContract.decode(#"{"title":"Chat picks","places":[{"name":"Cafe One","area":"Manhattan","why":"Try it"},{"name":"Cafe Two","why":"Try it"}]}"#)
      let third = StagedPlaceMatching()
      await third.enqueue(changed, fileURL: fileURL)
      await third.waitForMatching(fileURL)
      #expect(third.progress[fileURL]?.done == 2)
      #expect(await searches.queries.count == 3)
    }
  }

  @Test func maintainDeletesCacheForAStagedFileThatVanished() async throws {
    let fileURL = URL(fileURLWithPath: "/inbox/gone.blplaces")
    let cache = MatchCache()
    let search = ControlledSearch()
    let files = cache.client
    let cafeContract = try contract("Cafe")
    await withDependencies {
      $0.mapPlaceSearch = search.client
      $0.continuousClock = ImmediateClock()
      $0.stagedPlaceMatchFiles = files
    } operation: {
      let matching = StagedPlaceMatching()
      await matching.enqueue(cafeContract, fileURL: fileURL)
      await matching.waitForMatching(fileURL)
      #expect(await cache.read(fileURL).count == 1)
      await matching.maintain(availableFiles: [])
      #expect(await cache.read(fileURL).isEmpty)
    }
  }

  @Test func restagedCrowdPlacesReuseCurrentListEntriesWithoutSearching() async throws {
    let fileURL = URL(fileURLWithPath: "/inbox/crowd.blplaces")
    let contract = try BLPlacesContract.decode(#"{"title":"FoodNYC","source":{"url":"https://www.reddit.com/r/foodnyc/comments/abc/thread","publisher":"r/FoodNYC","coverage":"whole"},"places":[{"name":"Saved Cafe","why":"Try it","mentions":1},{"name":"New Cafe","why":"Try it","mentions":1}]}"#)
    let householdID = UUID()
    let savedPlace = Place(id: UUID(), householdID: householdID, name: "Saved Cafe", latitude: 40.7,
      longitude: -73.9, address: "Saved address")
    let entry = PlaceListEntry(id: UUID(), listID: UUID(), placeID: savedPlace.id, rank: 1,
      nameAsListed: "Saved Cafe", firstSeenOn: .now, createdAt: .now, updatedAt: .now)
    let cache = MatchCache()
    let search = ControlledSearch()
    await withDependencies {
      $0.mapPlaceSearch = search.client
      $0.continuousClock = ImmediateClock()
      $0.stagedPlaceMatchFiles = cache.client
    } operation: {
      let matching = StagedPlaceMatching()
      await matching.enqueue(contract, fileURL: fileURL, savedEntries: [entry], places: [savedPlace])
      #expect(matching.progress[fileURL]?.results[0]?.match == .matched(
        MapPlace(id: savedPlace.id, name: savedPlace.name, latitude: savedPlace.latitude,
          longitude: savedPlace.longitude, pointOfInterestCategory: savedPlace.kind.rawValue,
          address: savedPlace.address, mapItemIdentifier: savedPlace.mapItemIdentifier), foundBy: nil))
      await matching.waitForMatching(fileURL)
      #expect(await search.queries == ["New Cafe"])
      #expect(matching.progress[fileURL]?.results[0]?.match == .matched(
        MapPlace(id: savedPlace.id, name: savedPlace.name, latitude: savedPlace.latitude,
          longitude: savedPlace.longitude, pointOfInterestCategory: savedPlace.kind.rawValue,
          address: savedPlace.address, mapItemIdentifier: savedPlace.mapItemIdentifier), foundBy: nil))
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

  private func contract(_ name: String) throws -> BLPlacesContract {
    try BLPlacesContract.decode(#"{"title":"Chat picks","places":[{"name":"\#(name)","why":"Try it"}]}"#)
  }
}

private actor MatchCache {
  private var values: [URL: [CachedResult]] = [:]
  var urls: [URL] { values.keys.map { $0.appendingPathExtension("json") } }
  func read(_ url: URL) -> [CachedResult] { values[url] ?? [] }
  func write(_ results: [CachedResult], at url: URL) { values[url] = results }
  func remove(_ url: URL) { values[url] = nil }
  nonisolated var client: StagedPlaceMatchFiles {
    StagedPlaceMatchFiles(read: { await self.read($0) }, write: { await self.write($0, at: $1) },
      remove: { await self.remove($0) }, cachedFiles: { await self.urls })
  }
}

private actor MatchSearchCounter {
  private(set) var queries: [String] = []
  func record(_ query: String) -> Int {
    queries.append(query)
    return queries.count
  }
}

actor ControlledSearch {
  private let blockedQueries: Set<String>
  private var blocked: [String: CheckedContinuation<[MapPlace], any Error>] = [:]
  private var released: [String: [MapPlace]] = [:]
  private var queryWaiters: [String: CheckedContinuation<Void, Never>] = [:]
  private(set) var queries: [String] = []

  init(blocking: Set<String> = []) { blockedQueries = blocking }

  nonisolated var client: MapPlaceSearchClient {
    MapPlaceSearchClient(search: { _, _ in [] }, searchPointsOfInterest: { query, _ in
      try await self.search(query)
    }, complete: { _, _ in [] }, resolve: { _ in nil })
  }

  func search(_ query: String) async throws -> [MapPlace] {
    queries.append(query)
    queryWaiters.removeValue(forKey: query)?.resume()
    if let released = released[query] { return released }
    if blockedQueries.contains(query) {
      return try await withCheckedThrowingContinuation { blocked[query] = $0 }
    }
    return [place(named: query)]
  }

  func waitForQuery(_ query: String) async {
    guard !queries.contains(query) else { return }
    await withCheckedContinuation { queryWaiters[query] = $0 }
  }

  func release(_ query: String) {
    let results = [place(named: query)]
    released[query] = results
    blocked.removeValue(forKey: query)?.resume(returning: results)
  }

  private func place(named name: String) -> MapPlace {
    MapPlace(id: UUID(), name: name, latitude: 40.7, longitude: -73.9)
  }
}
