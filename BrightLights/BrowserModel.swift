import BrightLightsChecking
import BrightLightsExtraction
import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import Foundation
import LLMClientKit
import MapPlacesKit
import Observation
import SQLiteData
import WebExtractorKit
import WebKit

enum ListReadState {
  case idle
  case reading(id: UUID, documentURL: URL, progress: String, task: Task<Void, Never>)
  case finished(documentURL: URL, report: ListReadReport)
  case failed(String)
  case discarded(id: UUID, task: Task<Void, Never>)
}

enum ListReadPurpose: Equatable { case report, importList }

struct ListImportPayload: Sendable {
  var extraction: ListExtractionResult
  var matching: ListMatchingResult
}

@MainActor
@Observable
final class BrowserModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.apiKeyStore) private var apiKeyStore
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  @ObservationIgnored @Dependency(\.continuousClock) private var clock
  let page = WebPage.browser(contentMode: .desktop)
  private let captureEngine = BrowserCapture()
  var currentRoundsSource: Source?
  var pendingPage: (URL, String)?
  var pendingSources: [Source] = []
  var report: BrowserCaptureReport?
  var captureError: String?
  var errorMessage: String?
  var isReading = false
  private(set) var listReadState: ListReadState = .idle
  private(set) var listReadPurpose: ListReadPurpose = .report
  private(set) var listImportPayload: ListImportPayload?

  var isReadingList: Bool {
    if case .reading = listReadState { return true }
    return false
  }
  var listReadReport: ListReadReport? {
    guard case let .finished(_, report) = listReadState else { return nil }
    return report
  }
  var listReadProgress: String? {
    guard case let .reading(_, _, progress, _) = listReadState else { return nil }
    return progress
  }
  var listReadError: String? {
    guard case let .failed(message) = listReadState else { return nil }
    return message
  }
  var listReadDiscardedMessage: String? {
    guard case .discarded = listReadState else { return nil }
    return "List read discarded because the page changed."
  }

  func open(_ source: Source) {
    currentRoundsSource = source
    guard let url = URL(string: source.pageURL) else {
      navigationStarted(to: nil)
      return
    }
    navigationStarted(to: url)
    page.load(URLRequest(url: url))
  }

  func open(_ url: URL) {
    currentRoundsSource = nil
    navigationStarted(to: url)
    page.load(URLRequest(url: url))
  }

  func capture(page webPage: WebPage, sources: [Source], assignedSource: Source? = nil) async {
    guard let url = webPage.url, let html = await webPage.currentDOM(), !html.isEmpty else { return }
    let source = assignedSource ?? SourcePageMatcher.source(
      for: url, among: sources, currentSource: currentRoundsSource
    )
    guard let source else {
      pendingPage = (url, html)
      pendingSources = sources.filter { $0.retiredAt == nil }.sorted {
        if $0.id == currentRoundsSource?.id { return true }
        if $1.id == currentRoundsSource?.id { return false }
        return $0.name.localizedStandardCompare($1.name) == .orderedAscending
      }
      return
    }
    await runCapture(source: source, url: url, html: html)
  }

  func captureAutomatically(at url: URL, html: String, sources: [Source]) async {
    guard let source = SourcePageMatcher.source(for: url, among: sources, currentSource: currentRoundsSource),
      SourcePageMatcher.allowsPassiveCapture(source) else { return }
    await runCapture(source: source, url: url, html: html)
  }

  func markChecked(_ source: Source) {
    Task {
      do {
        try await database.write { db in
          try Source.find(source.id).update {
            $0.lastCheckedAt = #bind(Date.now)
            $0.lastCheckOutcome = #bind(SourceCheckOutcome.succeeded)
            $0.consecutiveFailures = #bind(0)
            $0.lastCheckNote = #bind("Marked checked")
          }.execute(db)
        }
      } catch { errorMessage = error.localizedDescription }
    }
  }

  func choose(_ source: Source) {
    guard let (url, html) = pendingPage else { return }
    pendingPage = nil
    Task { await runCapture(source: source, url: url, html: html) }
  }

  func navigationStarted(to url: URL?) {
    report = nil
    captureError = nil
    switch listReadState {
    case let .reading(id, documentURL, _, task) where Self.documentURL(url) != documentURL:
      task.cancel()
      showDiscardedRead(id: id)
    case let .finished(documentURL, _) where Self.documentURL(url) != documentURL:
      listReadState = .idle
    case .failed:
      listReadState = .idle
    default:
      break
    }
    if case .idle = listReadState { listImportPayload = nil }
  }

  func readCurrentPageAsList(purpose: ListReadPurpose = .report) {
    cancelListReadTask()
    listReadPurpose = purpose
    listImportPayload = nil
    guard let url = page.url else { return }
    guard FrontierResolver().resolve(isConfigured: { apiKeyStore.key($0) != nil }) != nil else {
      listReadState = .failed("Reading a list needs an API key. Add one in Settings → Model.")
      return
    }
    startListRead(at: url) { [page, weak self] id in
      guard let self else { throw CancellationError() }
      guard let html = await page.currentDOM(), !html.isEmpty else { throw ListReadError.emptyPage }
      await self.updateListReadProgress("Reading the page…", id: id)
      let readingStart = Date.now
      let extraction = try await ListExtraction().extract(.html(html), pageURL: url) { completed, total in
        await self.updateListReadProgress("Reading the page: chunk \(completed) of \(total)", id: id)
      }
      let readingElapsed = Date.now.timeIntervalSince(readingStart)
      await self.updateListReadProgress("Matching 0 of \(extraction.entries.count)", id: id)
      let matchingStart = Date.now
      let matching = try await matchListEntries(extraction.entries, pageURL: url, readID: id)
      let matchingElapsed = Date.now.timeIntervalSince(matchingStart)
      if purpose == .importList {
        await self.setListImportPayload(ListImportPayload(extraction: extraction, matching: matching))
      }
      return ListReadReport(extraction: extraction, matching: matching,
        readingElapsed: readingElapsed, matchingElapsed: matchingElapsed)
    }
  }

  private func setListImportPayload(_ payload: ListImportPayload) {
    listImportPayload = payload
  }

  private func matchListEntries(_ incoming: [ExtractedListEntry], pageURL: URL, readID: UUID) async throws -> ListMatchingResult {
    let pageKey = PlaceListPageIdentity.canonical(pageURL.absoluteString)
    let (existingEntries, savedPlaces) = try await database.read { db in
      let lists = try PlaceList.fetchAll(db)
        .filter { PlaceListPageIdentity.canonical($0.pageURL) == pageKey }
        .sorted { lhs, rhs in
          if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
          return lhs.id.uuidString < rhs.id.uuidString
        }
      guard let list = lists.first else { return ([PlaceListEntry](), [Place]()) }
      return (try PlaceListEntry.where { $0.listID.eq(list.id) }.fetchAll(db), try Place.fetchAll(db))
    }
    let placeByID = Dictionary(savedPlaces.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let known = IncomingPlaces.existingEntries(for: incoming, among: existingEntries)
    var matches = Array<ListMatch?>(repeating: nil, count: incoming.count)
    var foundAt = Array<ListSearchStep?>(repeating: nil, count: incoming.count)
    var unmatched: [(Int, ExtractedListEntry)] = []
    for (index, entry) in incoming.enumerated() {
      if let stored = known[index], let place = placeByID[stored.placeID] {
        matches[index] = .matched(MapPlace(id: place.id, name: place.name, latitude: place.latitude,
          longitude: place.longitude, pointOfInterestCategory: place.kind.rawValue, url: place.websiteURL,
          address: place.address, mapItemIdentifier: place.mapItemIdentifier))
      } else {
        unmatched.append((index, entry))
      }
    }
    let alreadyMatched = incoming.count - unmatched.count
    if incoming.isEmpty { return ListMatchingResult(matches: [], foundAt: [], throttleRetries: 0) }
    let searched = try await ListMatching().match(unmatched.map(\.1)) { completed, total in
      await self.updateListReadProgress("Matching \(alreadyMatched + completed) of \(incoming.count)", id: readID)
      _ = total
    }
    for (offset, (index, _)) in unmatched.enumerated() {
      if searched.matches.indices.contains(offset) { matches[index] = searched.matches[offset] }
      if searched.foundAt.indices.contains(offset) { foundAt[index] = searched.foundAt[offset] }
    }
    updateListReadProgress("Matching \(incoming.count) of \(incoming.count)", id: readID)
    return ListMatchingResult(matches: matches.map { $0 ?? .notFound }, foundAt: foundAt,
      throttleRetries: searched.throttleRetries)
  }

  func startListRead(at url: URL,
    operation: @escaping @Sendable (UUID) async throws -> ListReadReport
  ) {
    cancelListReadTask()
    let id = uuid()
    let documentURL = Self.documentURL(url) ?? url
    let task = Task { @MainActor [weak self] in
      do {
        let report = try await operation(id)
        guard !Task.isCancelled else { return }
        self?.finishListRead(report, documentURL: documentURL, id: id)
      } catch is CancellationError {
        return
      } catch {
        guard !Task.isCancelled else { return }
        self?.failListRead(error.localizedDescription, id: id)
      }
    }
    listReadState = .reading(id: id, documentURL: documentURL, progress: "Starting list read…", task: task)
  }

  func dismissListReadError() {
    if case .failed = listReadState { listReadState = .idle }
  }

  func dismissListReadReport() {
    if case .finished = listReadState { listReadState = .idle }
  }

  func dismissListReadMessage() {
    guard case let .discarded(_, task) = listReadState else { return }
    task.cancel()
    listReadState = .idle
  }

  func updateListReadProgress(_ progress: String, id: UUID) {
    guard case let .reading(currentID, documentURL, _, task) = listReadState, currentID == id else { return }
    listReadState = .reading(id: currentID, documentURL: documentURL, progress: progress, task: task)
  }

  private func cancelListReadTask() {
    switch listReadState {
    case let .reading(_, _, _, task), let .discarded(_, task): task.cancel()
    case .idle, .finished, .failed: break
    }
  }

  private func finishListRead(_ report: ListReadReport, documentURL: URL, id: UUID) {
    guard case let .reading(currentID, _, _, _) = listReadState, currentID == id else { return }
    listReadState = .finished(documentURL: documentURL, report: report)
  }

  private func failListRead(_ message: String, id: UUID) {
    guard case let .reading(currentID, _, _, _) = listReadState, currentID == id else { return }
    listReadState = .failed(message)
  }

  private func showDiscardedRead(id: UUID) {
    let task = Task { @MainActor [weak self, clock] in
      try? await clock.sleep(for: .seconds(5))
      guard !Task.isCancelled else { return }
      self?.dismissDiscardedRead(id: id)
    }
    listReadState = .discarded(id: id, task: task)
  }

  private func dismissDiscardedRead(id: UUID) {
    guard case let .discarded(currentID, _) = listReadState, currentID == id else { return }
    listReadState = .idle
  }

  private static func documentURL(_ url: URL?) -> URL? {
    guard let url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
    components.fragment = nil
    return components.url
  }

  private func runCapture(source: Source, url: URL, html: String) async {
    isReading = true
    defer { isReading = false }
    do {
      let nextReport = try await captureEngine.capture(source: source, pageURL: url, html: html, in: database)
      guard page.url == url else { return }
      report = nextReport
      captureError = nil
    } catch {
      guard page.url == url else { return }
      captureError = error.localizedDescription
    }
  }
}

private enum ListReadError: LocalizedError {
  case emptyPage
  var errorDescription: String? { "The current page has no readable content." }
}
