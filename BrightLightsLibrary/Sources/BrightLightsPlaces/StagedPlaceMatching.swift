import BrightLightsExtraction
import BrightLightsSchema
import Dependencies
import Foundation
import MapPlacesKit
import Observation
import SQLiteData

public struct StagedPlaceMatchResult: Equatable, Sendable {
  public var match: IncomingPlaceMatch
  public var foundAt: ListSearchStep?

  public init(match: IncomingPlaceMatch, foundAt: ListSearchStep?) {
    self.match = match; self.foundAt = foundAt
  }
}

public struct StagedPlaceMatchProgress: Equatable, Sendable {
  public var done: Int
  public var total: Int
  public var results: [Int: StagedPlaceMatchResult]

  public init(done: Int, total: Int, results: [Int: StagedPlaceMatchResult]) {
    self.done = done; self.total = total; self.results = results
  }

  /// Rows Jon must settle by hand: uncertain, not found, or failed.
  public var toCheck: Int {
    results.values.count { result in
      switch result.match { case .uncertain, .notFound, .searchFailed: true; default: false }
    }
  }
}

@MainActor
@Observable
public final class StagedPlaceMatching {
  @ObservationIgnored @Dependency(\.stagedPlaceMatchFiles) private var files
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored private var queued: [Job] = []
  @ObservationIgnored private var worker: Task<Void, Never>?
  @ObservationIgnored private var runningURL: URL?
  @ObservationIgnored private var jobs: [URL: Job] = [:]
  @ObservationIgnored private var enqueuing = Set<URL>()
  @ObservationIgnored private var generations: [URL: Int] = [:]
  public private(set) var progress: [URL: StagedPlaceMatchProgress] = [:]

  public init() {}

  public func enqueue(_ contract: BLPlacesContract, fileURL: URL?, stagedAt: Date? = nil,
    savedEntries: [PlaceListEntry] = [], places: [Place] = [], startWorker: Bool = true) async {
    let key = fileURL ?? URL(fileURLWithPath: "chat-paste")
    guard !Task.isCancelled, !isScheduled(key, contract: contract), enqueuing.insert(key).inserted else { return }
    let generation = generations[key, default: 0]
    defer {
      if generations[key, default: 0] == generation { enqueuing.remove(key) }
    }
    var savedEntries = savedEntries
    var places = places
    if let source = contract.source, savedEntries.isEmpty, places.isEmpty,
      let saved = try? await database.read({ db -> ([PlaceListEntry], [Place]) in
      let pagedEntries = try PlaceListEntry.where { $0.pageURL.isNot(nil) }.fetchAll(db)
      guard let list = PlaceListPages.list(for: source.url, lists: try PlaceList.fetchAll(db), entries: pagedEntries)
      else { return ([], []) }
      let entries = try PlaceListEntry.where { $0.listID.eq(list.id) && $0.leftOn.is(nil) }.fetchAll(db)
      let placeIDs = Set(entries.map(\.placeID))
      return (entries, try Place.fetchAll(db).filter { placeIDs.contains($0.id) })
    }) {
      savedEntries = saved.0
      places = saved.1
    }
    guard !Task.isCancelled, generations[key, default: 0] == generation else { return }
    let job = Job(contract: contract, fileURL: fileURL, stagedAt: stagedAt ?? .distantPast,
      savedEntries: savedEntries, places: places)
    let results = await readCache(for: job)
    guard !Task.isCancelled, generations[key, default: 0] == generation,
      !isScheduled(key, contract: contract) else { return }
    jobs[key] = job
    progress[key] = StagedPlaceMatchProgress(done: results.count, total: contract.places.count,
      results: results.mapValues { StagedPlaceMatchResult(match: $0.match, foundAt: $0.foundAt) })
    if contract.source != nil, !savedEntries.isEmpty {
      let known = IncomingPlaces.existingEntries(for: contract.places.map {
        ExtractedListEntry(name: $0.name, area: $0.area, address: $0.address)
      }, among: savedEntries)
      let placesByID = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      for (index, entry) in known where results[index] == nil {
        guard let place = placesByID[entry.placeID] else { continue }
        let mapPlace = MapPlace(id: place.id, name: place.name, latitude: place.latitude, longitude: place.longitude,
          pointOfInterestCategory: place.kind.rawValue, url: place.websiteURL, address: place.address,
          mapItemIdentifier: place.mapItemIdentifier)
        await record(.matched(mapPlace, foundBy: nil), entry: ExtractedListEntry(name: contract.places[index].name,
          area: contract.places[index].area, address: contract.places[index].address), index: index, job: job)
      }
    }
    queued.removeAll { $0.key == key }
    queued.append(job)
    queued.sort { $0.stagedAt > $1.stagedAt }
    if startWorker { startWorkerIfNeeded() }
  }

  public func startQueuedMatching() { startWorkerIfNeeded() }

  public func prioritize(_ fileURL: URL) {
    guard let job = jobs[fileURL] else { return }
    if let runningURL, runningURL != fileURL, let runningJob = jobs[runningURL],
      !queued.contains(where: { $0.key == runningURL }) {
      queued.insert(runningJob, at: 0)
    }
    queued.removeAll { $0.key == fileURL }
    queued.insert(job, at: 0)
    if let runningURL, runningURL != fileURL { worker?.cancel() }
    startWorkerIfNeeded()
  }

  public func cancel(_ fileURL: URL) async {
    generations[fileURL, default: 0] += 1
    enqueuing.remove(fileURL)
    queued.removeAll { $0.key == fileURL }
    jobs[fileURL] = nil
    progress[fileURL] = nil
    if runningURL == fileURL { worker?.cancel() }
    await removeCache(for: fileURL)
  }

  public func maintain(availableFiles: Set<URL>) async {
    let cachedFiles = (try? await files.cachedFiles()) ?? []
    let availableNames = Set(availableFiles.map(\.lastPathComponent))
    for cachedURL in cachedFiles where !availableNames.contains(cachedURL.deletingPathExtension().lastPathComponent) {
      await removeCache(for: cachedURL.deletingPathExtension())
    }
  }

  func waitForMatching(_ fileURL: URL) async {
    while runningURL == fileURL || queued.contains(where: { $0.key == fileURL }) {
      guard let worker else { return }
      await worker.value
    }
  }

  private func isScheduled(_ key: URL, contract: BLPlacesContract) -> Bool {
    guard let job = jobs[key], job.contract == contract else { return false }
    return runningURL == key || queued.contains { $0.key == key }
  }

  private func startWorkerIfNeeded() {
    guard worker == nil else { return }
    worker = Task { [weak self] in await self?.runQueue() }
  }

  private func runQueue() async {
    while !Task.isCancelled, !queued.isEmpty {
      let job = queued.removeFirst()
      runningURL = job.key
      await run(job)
      runningURL = nil
    }
    worker = nil
    if !queued.isEmpty { startWorkerIfNeeded() }
  }

  private func run(_ job: Job) async {
    let current = progress[job.key]?.results ?? [:]
    let missing = job.contract.places.indices.filter { index in
      guard let cached = current[index] else { return true }
      return cached.match == .searchFailed
    }
    guard !missing.isEmpty else { return }
    var entries: [ExtractedListEntry] = []
    var originalIndices: [Int] = []
    for index in missing {
      let place = job.contract.places[index]
      let entry = ExtractedListEntry(name: place.name, area: place.area, address: place.address)
      entries.append(entry)
      originalIndices.append(index)
    }
    let searchEntries = entries
    let searchIndices = originalIndices
    let matcher = ListMatching()
    do {
      _ = try await matcher.match(entries, onResult: { [weak self] index, match, step in
        guard searchIndices.indices.contains(index) else { return }
        await self?.recordSearchResult(match, step: step, index: index,
          entries: searchEntries, originalIndices: searchIndices, job: job)
      })
    } catch is CancellationError {
      return
    } catch {
      return
    }
  }

  private func recordSearchResult(_ match: ListMatch, step: ListSearchStep?, index: Int,
    entries: [ExtractedListEntry], originalIndices: [Int], job: Job) async {
    guard entries.indices.contains(index), originalIndices.indices.contains(index) else { return }
    await record(Self.incomingMatch(match, foundAt: step), entry: entries[index], index: originalIndices[index], job: job)
  }

  private func record(_ match: IncomingPlaceMatch, entry: ExtractedListEntry, index: Int, job: Job) async {
    guard !Task.isCancelled, jobs[job.key]?.contract == job.contract else { return }
    var snapshot = progress[job.key] ?? StagedPlaceMatchProgress(done: 0, total: job.contract.places.count, results: [:])
    snapshot.results[index] = StagedPlaceMatchResult(match: match, foundAt: foundBy(match))
    snapshot.done = snapshot.results.count
    progress[job.key] = snapshot
    if match != .searchFailed, let url = job.fileURL {
      let cache = snapshot.results.filter { $0.value.match != .searchFailed }.map { index, result in CachedResult(index: index,
        entry: Self.entry(for: job.contract.places[index]), match: CachedMatch(result.match), foundAt: result.foundAt) }
      try? await files.write(cache, url)
    }
  }

  private func readCache(for job: Job) async -> [Int: StagedPlaceMatchResult] {
    guard let url = job.fileURL, let values = try? await files.read(url) else { return [:] }
    var output: [Int: StagedPlaceMatchResult] = [:]
    for value in values where job.contract.places.indices.contains(value.index)
      && value.entry == Self.entry(for: job.contract.places[value.index]) {
      guard let match = value.match.value, match != .searchFailed else { continue }
      if case let .matched(place, _) = match {
        output[value.index] = StagedPlaceMatchResult(match: .matched(place, foundBy: value.foundAt), foundAt: value.foundAt)
      } else {
        output[value.index] = StagedPlaceMatchResult(match: match, foundAt: value.foundAt)
      }
    }
    return output
  }

  private func removeCache(for url: URL) async { try? await files.remove(url) }

  private static func entry(for place: BLPlacesContract.Place) -> CachedEntry {
    CachedEntry(name: place.name, area: place.area, address: place.address)
  }

  private static func incomingMatch(_ match: ListMatch, foundAt: ListSearchStep?) -> IncomingPlaceMatch {
    switch match {
    case let .matched(place): .matched(place, foundBy: foundAt)
    case let .uncertain(places): .uncertain(places)
    case .notFound: .notFound
    case .searchFailed: .searchFailed
    }
  }

  private func foundBy(_ match: IncomingPlaceMatch) -> ListSearchStep? {
    if case let .matched(_, foundBy) = match { foundBy } else { nil }
  }

  private struct Job: Sendable {
    var contract: BLPlacesContract
    var fileURL: URL?
    var stagedAt: Date
    var savedEntries: [PlaceListEntry]
    var places: [Place]
    var key: URL { fileURL ?? URL(fileURLWithPath: "chat-paste") }
  }
}

public struct CachedEntry: Codable, Equatable, Sendable {
  public var name: String
  public var area: String?
  public var address: String?
  public init(name: String, area: String?, address: String?) { self.name = name; self.area = area; self.address = address }
}

public struct CachedResult: Codable, Sendable {
  public var index: Int
  public var entry: CachedEntry
  public var match: CachedMatch
  public var foundAt: ListSearchStep?
  public init(index: Int, entry: CachedEntry, match: CachedMatch, foundAt: ListSearchStep?) {
    self.index = index; self.entry = entry; self.match = match; self.foundAt = foundAt
  }
}

public struct CachedMatch: Codable, Sendable {
  public enum Kind: String, Codable, Sendable { case matched, uncertain, notFound }
  public var kind: Kind
  public var places: [CachedPlace]
  public init(kind: Kind, places: [CachedPlace]) { self.kind = kind; self.places = places }
  init(_ match: IncomingPlaceMatch) {
    switch match {
    case let .matched(place, _): kind = .matched; places = [CachedPlace(place)]
    case let .uncertain(candidates): kind = .uncertain; places = candidates.map(CachedPlace.init)
    case .notFound: kind = .notFound; places = []
    case .searching, .searchFailed, .skipped: kind = .notFound; places = []
    }
  }
  var value: IncomingPlaceMatch? {
    switch kind {
    case .matched: places.first.map { .matched($0.value, foundBy: nil) }
    case .uncertain: .uncertain(places.map(\.value))
    case .notFound: .notFound
    }
  }
}

public struct CachedPlace: Codable, Sendable {
  public var id: UUID
  public var name: String
  public var latitude: Double
  public var longitude: Double
  public var regionName: String?
  public var pointOfInterestCategory: String?
  public var url: String?
  public var phone: String?
  public var address: String?
  public var mapItemIdentifier: String?
  public var timeZoneIdentifier: String?
  public init(_ place: MapPlace) {
    id = place.id; name = place.name; latitude = place.latitude; longitude = place.longitude
    regionName = place.regionName; pointOfInterestCategory = place.pointOfInterestCategory
    url = place.url; phone = place.phone; address = place.address
    mapItemIdentifier = place.mapItemIdentifier; timeZoneIdentifier = place.timeZoneIdentifier
  }
  var value: MapPlace {
    MapPlace(id: id, name: name, latitude: latitude, longitude: longitude, regionName: regionName,
      pointOfInterestCategory: pointOfInterestCategory, url: url, phone: phone, address: address,
      mapItemIdentifier: mapItemIdentifier, timeZoneIdentifier: timeZoneIdentifier)
  }
}

public struct StagedPlaceMatchFiles: Sendable {
  public var read: @Sendable (URL) async throws -> [CachedResult]
  public var write: @Sendable ([CachedResult], URL) async throws -> Void
  public var remove: @Sendable (URL) async throws -> Void
  public var cachedFiles: @Sendable () async throws -> [URL]
  public init(read: @escaping @Sendable (URL) async throws -> [CachedResult],
    write: @escaping @Sendable ([CachedResult], URL) async throws -> Void,
    remove: @escaping @Sendable (URL) async throws -> Void,
    cachedFiles: @escaping @Sendable () async throws -> [URL]) {
    self.read = read; self.write = write; self.remove = remove; self.cachedFiles = cachedFiles
  }
}

private enum StagedPlaceMatchFilesKey: DependencyKey {
  static let liveValue = StagedPlaceMatchFiles(
    read: { url in
      let data = try Data(contentsOf: Self.cacheURL(for: url))
      return try JSONDecoder().decode([CachedResult].self, from: data)
    },
    write: { values, url in
      let target = Self.cacheURL(for: url)
      try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(values).write(to: target, options: .atomic)
    },
    remove: { url in try? FileManager.default.removeItem(at: Self.cacheURL(for: url)) },
    cachedFiles: {
      guard let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("ChatPlaceMatches", isDirectory: true) else { return [] }
      return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    }
  )
  static let testValue = StagedPlaceMatchFiles(read: { _ in [] }, write: { _, _ in }, remove: { _ in }, cachedFiles: { [] })
  private static func cacheURL(for stagedURL: URL) -> URL {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
      .appendingPathComponent("ChatPlaceMatches", isDirectory: true)
      .appendingPathComponent(stagedURL.lastPathComponent + ".json")
  }
}

extension DependencyValues {
  public var stagedPlaceMatchFiles: StagedPlaceMatchFiles {
    get { self[StagedPlaceMatchFilesKey.self] }
    set { self[StagedPlaceMatchFilesKey.self] = newValue }
  }
}
