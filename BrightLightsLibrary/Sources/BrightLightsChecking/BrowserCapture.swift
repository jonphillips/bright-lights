import BrightLightsExtraction
import BrightLightsSchema
import CryptoKit
import Dependencies
import Foundation
import LLMClientKit
import OSLog
import SQLiteData

public struct BrowserCaptureReport: Sendable, Equatable {
  public var sourceID: UUID
  public var sourceName: String
  public var listings: [ExtractedListing]
  public var rowsWritten: Int
  public var newListings: Int
  public var warnings: [String]
  public var rung: ExtractionRung?
  public var modelCalls: Int
  public var skippedCovered: Int
  public var skippedCoveredVenueNames: [String]
  public var readByMac: Bool

  public init(sourceID: UUID, sourceName: String, listings: [ExtractedListing], rowsWritten: Int, newListings: Int,
    warnings: [String], rung: ExtractionRung?, modelCalls: Int, skippedCovered: Int = 0,
    skippedCoveredVenueNames: [String] = [], readByMac: Bool = false) {
    self.sourceID = sourceID; self.sourceName = sourceName; self.listings = listings; self.rowsWritten = rowsWritten
    self.newListings = newListings; self.warnings = warnings; self.rung = rung; self.modelCalls = modelCalls
    self.skippedCovered = skippedCovered
    self.skippedCoveredVenueNames = skippedCoveredVenueNames
    self.readByMac = readByMac
  }
}

public enum BrowserCaptureError: Error, LocalizedError, Sendable {
  case noModelKey

  public var errorDescription: String? {
    switch self {
    case .noModelKey: "No model key — add one in Settings"
    }
  }
}

/// Session-scoped capture pipeline shared by passive and explicit browser captures.
public actor BrowserCapture {
  @Dependency(\.apiKeyStore) private var apiKeyStore
  private var cache: [String: BrowserCaptureReport] = [:]
  private var inFlight: [String: Task<BrowserCaptureReport, Error>] = [:]
  private(set) var coalescedRequests = 0

  public init() {}

  public func capture(
    source: Source, pageURL: URL, html: String, in database: any DatabaseWriter, now: Date = .now,
    refreshCompleted: Bool = false
  ) async throws -> BrowserCaptureReport {
    let document: PageDocument = Self.isFeedURL(pageURL, source: source) ? .json(html) : .html(html)
    let hash = ExtractionEngine.pageHash(for: document)
    let cacheKey = "\(source.id.uuidString)|\(pageURL.absoluteString)|\(hash)"
    if !refreshCompleted, var cached = cache[cacheKey] {
      cached.rowsWritten = 0
      cached.newListings = 0
      return cached
    }
    if let task = inFlight[cacheKey] {
      coalescedRequests += 1
      var report = try await task.value
      report.rowsWritten = 0
      report.newListings = 0
      return report
    }
    let task = Task {
      try await self.performCapture(source: source, pageURL: pageURL, document: document,
        in: database, now: now)
    }
    inFlight[cacheKey] = task
    defer { inFlight[cacheKey] = nil }
    let report = try await task.value
    cache[cacheKey] = report
    return report
  }

  private func performCapture(source: Source, pageURL: URL, document: PageDocument,
    in database: any DatabaseWriter, now: Date
  ) async throws -> BrowserCaptureReport {
    let engine = ExtractionEngine()
    let descriptor = source.extractionDescriptor
    let needsModel = !engine.hasDeterministicRung(document, sourceURL: pageURL, source: descriptor)
    guard !needsModel || apiKeyStore.key(.anthropic) != nil || apiKeyStore.key(.openai) != nil else {
      throw BrowserCaptureError.noModelKey
    }
    let result = try await engine.extract(document, sourceURL: pageURL, source: descriptor, now: now)
    try Task.checkCancellation()
    if let report = Self.macReadReport(source: source, result: result) {
      return report
    }
    let extracted = Dictionary(result.listings.map { ($0.stableKey, $0) }, uniquingKeysWith: { first, _ in first })
      .values.sorted { $0.stableKey < $1.stableKey }
    let (unique, skippedCoveredVenueNames) = try await filterCoveredListings(extracted, source: source, in: database)
    let skippedCovered = extracted.count - unique.count
    let wasKnown = try await database.read { db in
      Set(try Listing.where { $0.sourceID.eq(source.id) }.fetchAll(db).map(\.stableKey))
    }
    let newCount = unique.filter { !wasKnown.contains($0.stableKey) }.count
    try Task.checkCancellation()
    let listingPage = SourcePageMatcher.isListingPage(pageURL, for: source)
    let writes = try await database.write { db in
      let counts = try Listing.reconcile(unique, sourceID: source.id, capturedBy: .browser,
        complete: false, now: now, makeID: UUID.init, in: db)
      if listingPage && !unique.isEmpty {
        let note = (["Captured in the browser"] + result.warnings).joined(separator: "; ")
        try Source.find(source.id).update {
          $0.lastCheckedAt = #bind(now)
          $0.lastCheckOutcome = #bind(SourceCheckOutcome.succeeded)
          $0.lastListingCount = #bind(unique.count)
          $0.consecutiveFailures = #bind(0)
          $0.lastCheckNote = #bind(String(note.prefix(Source.checkNoteCharacterLimit)))
        }.execute(db)
      } else if source.needsManualLook && !unique.isEmpty {
        // A browser capture on a subpage covers the immediate failure without pretending
        // that Jon checked the source's whole listing page.
        try Source.find(source.id).update {
          $0.consecutiveFailures = #bind(0)
          $0.lastCheckNote = #bind("Covered by a browser capture")
        }.execute(db)
      }
      return counts.written
    }
    let rung = unique.compactMap { ExtractionRung(rawValue: $0.rung.rawValue) }
      .max { $0.rawValue < $1.rawValue }
    let report = BrowserCaptureReport(sourceID: source.id, sourceName: source.name, listings: unique,
      rowsWritten: writes, newListings: newCount, warnings: result.warnings,
      rung: rung, modelCalls: needsModel ? 1 : 0, skippedCovered: skippedCovered,
      skippedCoveredVenueNames: skippedCoveredVenueNames)
    Logger(subsystem: "com.jonphillips.BrightLights", category: "BrowserCapture")
      .info("source=\(source.id.uuidString, privacy: .public) page=\(pageURL.absoluteString, privacy: .private) listings=\(unique.count, privacy: .public) new=\(newCount, privacy: .public) rung=\(rung?.rawValue ?? "none", privacy: .public) modelCalls=\(report.modelCalls, privacy: .public)")
    return report
  }

  // Intentionally lossy: the Mac follows these links, so browser capture writes no calendar rows.
  private static func macReadReport(source: Source, result: ExtractionResult) -> BrowserCaptureReport? {
    guard !result.eventPages.isEmpty && result.listings.isEmpty else { return nil }
    return BrowserCaptureReport(sourceID: source.id, sourceName: source.name, listings: [],
      rowsWritten: 0, newListings: 0, warnings: result.warnings, rung: nil, modelCalls: 0, readByMac: true)
  }

  private static func isFeedURL(_ pageURL: URL, source: Source) -> Bool {
    guard let feedURL = source.feedURL.flatMap(URL.init(string:)),
      var pageComponents = URLComponents(url: pageURL, resolvingAgainstBaseURL: false),
      var feedComponents = URLComponents(url: feedURL, resolvingAgainstBaseURL: false) else { return false }
    pageComponents.fragment = nil
    feedComponents.fragment = nil
    return pageComponents == feedComponents
  }

  private func filterCoveredListings(_ listings: [ExtractedListing], source: Source,
    in database: any DatabaseWriter
  ) async throws -> ([ExtractedListing], [String]) {
    guard source.type == "aggregator" else { return (listings, []) }
    let sources = try await database.read { db in try Source.fetchAll(db) }
    var skippedNames = Set<String>()
    let filtered = listings.filter { listing in
      guard let venue = CoveredListing.coveringVenue(room: listing.room, aggregator: source, among: sources) else {
        return true
      }
      skippedNames.insert(venue.name)
      return false
    }
    return (filtered, skippedNames.sorted(by: NameOrder.areInIncreasingOrder))
  }
}
