import BrightLightsExtraction
import BrightLightsSchema
import CryptoKit
import Dependencies
import Foundation
import LLMClientKit
import OSLog
import SQLiteData

private enum SourceCheckingPolicy {
  static let requestInterval: TimeInterval = 1 // M1 S3 minimum between source requests.
  static let pruningAge: TimeInterval = 30 * 24 * 60 * 60 // ADR-0002 retention window.
  static let zeroDropPreviousCountThreshold = 3 // Separate from the consecutive-failure threshold.
}

private enum PaginationRule {
  case pages(template: String, first: Int, max: Int)
  case months(template: String, monthsAhead: Int)
}

struct PaginatedFetchError: LocalizedError {
  var note: String
  var pagesRead: Int
  var errorDescription: String? { note }
}

private struct ExtractionBatch {
  var listings: [ExtractedListing]
  var warnings: [String]
  var modelCalls: Int
  var rungs: [ExtractionRung]
  var complete: Bool
  var modelListings: Int
}

private struct PageFetchResult {
  var pages: [FetchedPage]
  var complete: Bool
  var partialFailure: Bool
}

actor PassPacer {
  private var lastRequestEndedAt: Date?
  private var robotsByHost: [String: RobotsRules] = [:]

  func wait(for delay: TimeInterval, using wait: @Sendable (Duration) async throws -> Void) async throws {
    guard let lastRequestEndedAt else { return }
    let remaining = delay - Date.now.timeIntervalSince(lastRequestEndedAt)
    if remaining > 0 { try await wait(.milliseconds(Int64(remaining * 1_000))) }
  }

  func recordRequestEnd() { lastRequestEndedAt = .now }
  func rules(for host: String) -> RobotsRules? { robotsByHost[host] }
  func cache(_ rules: RobotsRules, for host: String) { robotsByHost[host] = rules }
}

public struct SourceCheckReport: Identifiable, Sendable, Equatable {
  public var id: UUID { sourceID }
  public var sourceID: UUID
  public var outcome: SourceCheckOutcome
  public var listingCount: Int
  public var pagesRead: Int
  public var rungs: [ExtractionRung]
  public var modelCalls: Int
  public var note: String?
  public var rowsWritten: Int
  public var newListings: Int
  public var changedListings: Int
  public var markedMissing: Int
  public var heldBack: Int = 0
  public var complete: Bool
  public var unchanged: Bool
  public var durationSeconds: Double
}

public struct SourceChecker: Sendable {
  @Dependency(\.sourceCheckClient) private var client
  @Dependency(\.apiKeyStore) private var apiKeyStore
  @Dependency(\.date.now) private var dateNow

  public init() {}

  public func runPass(in database: any DatabaseWriter, checkAll: Bool = false, now: Date = .now) async -> [SourceCheckReport] {
    await runPass(in: database, checkAll: checkAll, now: now, readsHours: false).sources
  }

  public func runPassWithHours(
    in database: any DatabaseWriter, checkAll: Bool = false, now: Date = .now
  ) async -> CheckerPassReport {
    await runPass(in: database, checkAll: checkAll, now: now, readsHours: true)
  }

  private func runPass(
    in database: any DatabaseWriter, checkAll: Bool, now: Date, readsHours: Bool
  ) async -> CheckerPassReport {
    let sources = (try? await database.read { try Source.canonical.fetchAll($0) }) ?? []
    let stays = (try? await database.read { try Stay.fetchAll($0) }) ?? []
    let due = checkAll ? sources.filter { $0.mode == .automated && $0.retiredAt == nil }
      .sorted { $0.lastCheckedAt ?? .distantPast < $1.lastCheckedAt ?? .distantPast }
      : SourceCadence.orderedDue(sources, at: now, stays: stays)
    var reports: [SourceCheckReport] = []
    let pacer = PassPacer()
    for source in due {
      let report = await check(source, in: database, now: now, pacer: pacer)
      reports.append(report)
      logReport(report, source: source)
    }
    let hours = readsHours
      ? await PlaceHoursReader().read(in: database, now: now, using: pacer)
      : PlaceHoursCheckReport(tried: 0, found: 0, nothingFound: 0, blockedByRobots: 0)
    try? await database.write { db in
      try Listing.pruneExpired(before: now.addingTimeInterval(-SourceCheckingPolicy.pruningAge), in: db)
    }
    return CheckerPassReport(sources: reports, hours: hours)
  }

  private func check(_ source: Source, in database: any DatabaseWriter, now: Date, pacer: PassPacer) async -> SourceCheckReport {
    let startedAt = dateNow
    var pagesRead = 0
    var calls = 0
    var rungs: [ExtractionRung] = []
    do {
      if source.extractionDescriptor.adapter == .spacecraftEvents {
        return try await checkEventCalendar(source, in: database, now: now, pacer: pacer, startedAt: startedAt)
      }
      let pageResult = try await fetchPages(source, now: now, pacer: pacer)
      let pages = pageResult.pages
      pagesRead = pages.count
      let documents = documents(from: pages, source: source)
      let descriptor = source.extractionDescriptor
      let requiresModel = requiresModel(for: documents, source: descriptor)
      let hash = Self.hashIfNeeded(requiresModel: requiresModel) {
        Self.combinedHash(documents.map { ExtractionEngine.pageHash(for: $0.1) })
      }
      let modelAllowed = apiKeyStore.key(.anthropic) != nil || apiKeyStore.key(.openai) != nil
      if requiresModel && !modelAllowed { throw SourceCheckError.noModelKey }
      if requiresModel && source.lastContentHash == hash {
        try await recordUnchanged(source, database: database, now: now)
        return SourceCheckReport(sourceID: source.id, outcome: .succeeded,
          listingCount: source.lastListingCount ?? 0, pagesRead: pages.count,
          rungs: [.model], modelCalls: 0,
          note: "unchanged; model not called", rowsWritten: 0,
          newListings: 0, changedListings: 0, markedMissing: 0,
          complete: pageResult.complete, unchanged: true, durationSeconds: elapsedSeconds(since: startedAt))
      }
      let batch = try await extractDocuments(documents, source: source, descriptor: descriptor, now: now)
      calls = batch.modelCalls
      rungs = batch.rungs
      let unique = Dictionary(batch.listings.map { ($0.stableKey, $0) }, uniquingKeysWith: { first, _ in first }).values.sorted { $0.stableKey < $1.stableKey }
      if unique.isEmpty, pageResult.complete && batch.complete, let previousCount = source.lastListingCount,
        previousCount >= SourceCheckingPolicy.zeroDropPreviousCountThreshold {
        throw SourceCheckError.noListings(previousCount: previousCount)
      }
      var warnings = batch.warnings
      if pageResult.partialFailure { warnings.append("partial check; a later page failed") }
      let note = warnings.isEmpty ? nil : String(warnings.joined(separator: "; ").prefix(Source.checkNoteCharacterLimit))
      let usedModel = calls > 0
      let complete = pageResult.complete && batch.complete
      let counts = try await recordSuccess(
        unique, source: source, complete: complete, database: database,
        now: now, contentHash: usedModel && batch.modelListings > 0 && batch.complete ? hash : nil, note: note
      )
      return SourceCheckReport(sourceID: source.id, outcome: .succeeded, listingCount: unique.count,
        pagesRead: pages.count, rungs: rungs.sorted { $0.rawValue < $1.rawValue },
        modelCalls: calls, note: Self.reconciliationNote(note, counts: counts, found: unique.count), rowsWritten: counts.written,
        newListings: counts.new, changedListings: counts.changed, markedMissing: counts.markedMissing,
        heldBack: counts.heldBack,
        complete: complete, unchanged: false, durationSeconds: elapsedSeconds(since: startedAt))
    } catch {
      return await recordFailure(error, source: source, database: database, now: now,
        pagesRead: pagesRead, rungs: rungs, calls: calls, startedAt: startedAt)
    }
  }

  private func recordFailure(
    _ error: any Error, source: Source, database: any DatabaseWriter, now: Date,
    pagesRead: Int, rungs: [ExtractionRung], calls: Int, startedAt: Date
  ) async -> SourceCheckReport {
    let failure = error as? PaginatedFetchError
    let note = String((failure?.note ?? error.localizedDescription).prefix(Source.checkNoteCharacterLimit))
    try? await database.write { db in
      try Source.find(source.id).update {
        $0.lastCheckedAt = #bind(now); $0.lastCheckOutcome = #bind(SourceCheckOutcome.failed)
        $0.consecutiveFailures = #bind(source.consecutiveFailures + 1); $0.lastCheckNote = #bind(note)
      }.execute(db)
    }
    return SourceCheckReport(sourceID: source.id, outcome: .failed, listingCount: 0,
      pagesRead: max(pagesRead, failure?.pagesRead ?? 0), rungs: rungs, modelCalls: calls, note: note, rowsWritten: 0,
      newListings: 0, changedListings: 0, markedMissing: 0,
      complete: false, unchanged: false, durationSeconds: elapsedSeconds(since: startedAt))
  }

  func elapsedSeconds(since start: Date) -> Double {
    max(0, dateNow.timeIntervalSince(start))
  }

  private func documents(from pages: [FetchedPage], source: Source) -> [(URL, PageDocument)] {
    pages.map { page in
      let isJSON = source.feedURL != nil
      return (page.effectiveURL, isJSON ? .json(page.document) : .html(page.document))
    }
  }

  private func requiresModel(for documents: [(URL, PageDocument)], source: SourceDescriptor) -> Bool {
    let engine = ExtractionEngine()
    return documents.contains { !engine.hasDeterministicRung($0.1, sourceURL: $0.0, source: source) }
  }

  private func extractDocuments(
    _ documents: [(URL, PageDocument)], source: Source, descriptor: SourceDescriptor, now: Date
  ) async throws -> ExtractionBatch {
    let engine = ExtractionEngine()
    var batch = ExtractionBatch(listings: [], warnings: [], modelCalls: 0, rungs: [], complete: true, modelListings: 0)
    for (index, (url, document)) in documents.enumerated() {
      let modelPage = !engine.hasDeterministicRung(document, sourceURL: url, source: descriptor)
      if modelPage { batch.modelCalls += 1 }
      let result: ExtractionResult
      do {
        result = try await engine.extract(document, sourceURL: url, source: descriptor, now: now)
      } catch {
        if modelPage { logModelCall(source: source, page: index + 1, pageCount: documents.count, listingCount: 0) }
        throw error
      }
      if modelPage { logModelCall(source: source, page: index + 1, pageCount: documents.count, listingCount: result.listings.count) }
      batch.listings.append(contentsOf: result.listings)
      batch.warnings.append(contentsOf: result.warnings)
      batch.complete = batch.complete && result.complete
      batch.modelListings += result.listings.filter { $0.rung == .model }.count
      for listing in result.listings {
        if let rung = ExtractionRung(rawValue: listing.rung.rawValue), !batch.rungs.contains(rung) { batch.rungs.append(rung) }
      }
      if modelPage && !batch.rungs.contains(.model) { batch.rungs.append(.model) }
    }
    return batch
  }

  private func logModelCall(source: Source, page: Int, pageCount: Int, listingCount: Int) {
    Logger(subsystem: "com.jonphillips.BrightLights", category: "ModelExtraction")
      .info("source=\(source.id.uuidString, privacy: .public) page=\(page) pages=\(pageCount) listings=\(listingCount)")
  }

  private func logReport(_ report: SourceCheckReport, source: Source) {
    let rungs = report.rungs.map(\.rawValue).joined(separator: ",")
    Logger(subsystem: "com.jonphillips.BrightLights", category: "SourceChecks")
      .info("source=\(source.id.uuidString, privacy: .public) outcome=\(report.outcome.rawValue, privacy: .public) listings=\(report.listingCount, privacy: .public) rungs=\(rungs, privacy: .public) pages=\(report.pagesRead, privacy: .public) modelCalls=\(report.modelCalls, privacy: .public) rowsWritten=\(report.rowsWritten, privacy: .public) note=\(report.note ?? "", privacy: .private)")
  }

  func recordSuccess(
    _ listings: [ExtractedListing], source: Source, complete: Bool, database: any DatabaseWriter,
    now: Date, contentHash: String?, note: String?, seenKeys: Set<String> = [], listingCount: Int? = nil
  ) async throws -> ListingReconcileCounts {
    try await database.write { db in
      let counts = try Listing.reconcile(
        listings, sourceID: source.id, capturedBy: .mac, complete: complete, seenKeys: seenKeys,
        now: now, makeID: UUID.init, in: db
      )
      try Source.find(source.id).update {
        $0.lastCheckedAt = #bind(now); $0.lastCheckOutcome = #bind(SourceCheckOutcome.succeeded)
        $0.lastListingCount = #bind(listingCount ?? listings.count); $0.consecutiveFailures = #bind(0)
        $0.lastContentHash = #bind(contentHash); $0.lastCheckNote = #bind(Self.reconciliationNote(note, counts: counts, found: listingCount ?? listings.count))
      }.execute(db)
      return counts
    }
  }

  static func reconciliationNote(_ note: String?, counts: ListingReconcileCounts, found: Int) -> String? {
    guard counts.heldBack > 0 else { return note }
    let prefix = "Found \(found) of about \(found + counts.heldBack) known shows; none marked missing"
    return String(([prefix] + (note.map { [$0] } ?? [])).joined(separator: "; ").prefix(Source.checkNoteCharacterLimit))
  }

  private func fetchPages(_ source: Source, now: Date, pacer: PassPacer) async throws -> PageFetchResult {
    let pagination = Self.pagination(source.pagination)
    let urls = try Self.urls(source: source, pagination: pagination, now: now)
    var pages: [FetchedPage] = []
    var complete = true
    var partialFailure = false
    do {
    for (index, url) in urls.enumerated() {
      let rendered = source.method == "rendered_scrape"
      let page: FetchedPage
      do { page = try await allowedFetch(url, render: rendered, pacer: pacer) }
      catch {
        if index == 0 { throw error }
        complete = false; partialFailure = true
        break
      }
      guard page.statusCode != 403 && page.statusCode != 429 else { throw SourceCheckError.challenge("HTTP \(page.statusCode)") }
      if page.statusCode == 404, index > 0, case .pages = pagination { break }
      guard (200..<300).contains(page.statusCode) else {
        if index == 0 { throw SourceCheckError.fetchFailed("HTTP \(page.statusCode)") }
        complete = false; partialFailure = true; break
      }
      if Self.isChallengePage(page.document) {
        throw SourceCheckError.challenge("The site showed a bot challenge. Make this source manual; nothing works around it.")
      }
      if page.effectiveURL.path.localizedCaseInsensitiveContains("login") {
        throw SourceCheckError.challenge("redirected to a login page")
      }
      pages.append(page)
      if index > 0, case .pages = pagination,
        Self.isEmptyPage(page, source: source, descriptor: source.extractionDescriptor) {
        pages.removeLast(); break
      }
      if case .pages = pagination, index == urls.count - 1 { complete = false }
    }
    } catch {
      throw PaginatedFetchError(note: error.localizedDescription, pagesRead: pages.count)
    }
    return PageFetchResult(pages: pages, complete: complete, partialFailure: partialFailure)
  }

  private static func urls(source: Source, pagination: PaginationRule?, now: Date) throws -> [URL] {
    guard let base = URL(string: source.feedURL ?? source.pageURL) else { throw SourceCheckError.fetchFailed("invalid listing URL") }
    var urls = [base]
    switch pagination {
    case let .pages(template, first, max):
      if first <= max {
        urls += (first...max).compactMap { URL(string: template.replacingOccurrences(of: "{n}", with: String($0))) }
      }
    case let .months(template, monthsAhead):
      let calendar = Calendar(identifier: .gregorian)
      let formatter = DateFormatter(); formatter.calendar = calendar
      formatter.timeZone = TimeZone(identifier: "America/New_York")
      formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy-MM"
      urls += (0...monthsAhead).compactMap { offset in
        calendar.date(byAdding: .month, value: offset, to: now).flatMap {
          URL(string: template.replacingOccurrences(of: "{yyyy-MM}", with: formatter.string(from: $0)))
        }
      }
    case nil: break
    }
    return urls
  }

  private static func isEmptyPage(_ page: FetchedPage, source: Source, descriptor: SourceDescriptor) -> Bool {
    return ExtractionEngine().deterministicListings(
      source.feedURL != nil ? .json(page.document) : .html(page.document), sourceURL: page.effectiveURL, source: descriptor
    ).isEmpty
  }

  static func isChallengePage(_ document: String) -> Bool {
    let lower = document.lowercased()
    // Cloudflare serves /cdn-cgi/challenge-platform/scripts/jsd/ on healthy pages; only /h/ is the challenge.
    if lower.contains("_cf_chl_opt") { return true }
    guard !lower.contains("cf-chl"), !lower.contains("/cdn-cgi/challenge-platform/h/"),
      !lower.contains("px-captcha") else { return true }
    guard let match = lower.range(of: #"(?is)<title\b[^>]*>(.*?)</title\s*>"#, options: .regularExpression) else { return false }
    let title = lower[match].replacingOccurrences(of: #"(?is)</?title\b[^>]*>"#, with: "", options: .regularExpression)
      .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return ["access denied", "verify you are human", "just a moment...", "just a moment…"].contains(title)
  }

  func allowedFetch(
    _ url: URL, render: Bool, script: String? = nil, requireRobots: Bool = false, pacer: PassPacer
  ) async throws -> FetchedPage {
    guard let host = url.host?.lowercased() else { throw SourceCheckError.fetchFailed("URL has no host") }
    if await pacer.rules(for: host) == nil {
      guard let robotsURL = URL(string: "\(url.scheme ?? "https")://\(host)/robots.txt") else {
        throw SourceCheckError.fetchFailed("invalid robots.txt URL")
      }
      let robots: FetchedPage?
      do {
        robots = try await pacedFetch(robotsURL, render: false, delay: SourceCheckingPolicy.requestInterval, pacer: pacer)
      } catch {
        if requireRobots || error is CancellationError { throw error }
        robots = nil
      }
      if let robots, robots.statusCode == 403 || robots.statusCode == 429 {
        throw SourceCheckError.challenge("robots.txt returned HTTP \(robots.statusCode)")
      }
      if requireRobots, let robots {
        if Self.isChallengePage(robots.document) { throw SourceCheckError.challenge("robots.txt showed a bot challenge") }
        guard robots.statusCode == 200 || robots.statusCode == 404 else {
          throw SourceCheckError.fetchFailed("robots.txt returned HTTP \(robots.statusCode)")
        }
      }
      await pacer.cache(RobotsRules(text: robots?.statusCode == 200 ? robots?.document ?? "" : ""), for: host)
    }
    let rules = await pacer.rules(for: host) ?? RobotsRules(text: "")
    guard rules.allows(url) else { throw SourceCheckError.disallowed(url) }
    let delay = max(SourceCheckingPolicy.requestInterval, rules.crawlDelay ?? 0)
    return try await pacedFetch(url, render: render, script: script, delay: delay, pacer: pacer)
  }

  private func pacedFetch(
    _ url: URL, render: Bool, script: String? = nil, delay: TimeInterval, pacer: PassPacer
  ) async throws -> FetchedPage {
    try await pacer.wait(for: delay, using: client.wait)
    do {
      let page: FetchedPage
      if let script { page = try await client.fetchWithScript(url, script) }
      else { page = try await client.fetch(url, render) }
      await pacer.recordRequestEnd()
      return page
    } catch {
      await pacer.recordRequestEnd()
      throw error
    }
  }

  private func recordUnchanged(_ source: Source, database: any DatabaseWriter, now: Date) async throws {
    try await database.write { db in
      try Source.find(source.id).update {
        $0.lastCheckedAt = #bind(now); $0.lastCheckOutcome = #bind(SourceCheckOutcome.succeeded)
        $0.lastListingCount = #bind(source.lastListingCount); $0.consecutiveFailures = #bind(0)
        $0.lastCheckNote = #bind("unchanged; model not called")
      }.execute(db)
    }
  }

  private static func pagination(_ raw: String?) -> PaginationRule? {
    guard let raw, let data = raw.data(using: .utf8),
      let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let kind = value["kind"] as? String, let template = value["template"] as? String else { return nil }
    if kind == "pages", let first = value["first"] as? Int, let max = value["max"] as? Int {
      return .pages(template: template, first: first, max: max)
    }
    if kind == "months", let months = value["months_ahead"] as? Int { return .months(template: template, monthsAhead: months) }
    return nil
  }

  static func hashIfNeeded(requiresModel: Bool, compute: () -> String) -> String? {
    requiresModel ? compute() : nil
  }

  private static func combinedHash(_ hashes: [String]) -> String {
    let versioned = ([ExtractionEngine.modelExtractionVersion] + hashes).joined(separator: "\n")
    return SHA256.hash(data: Data(versioned.utf8)).map { String(format: "%02x", $0) }.joined()
  }
}
