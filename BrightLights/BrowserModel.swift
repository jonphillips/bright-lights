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

enum ListReadPurpose: Equatable { case report, importList, listPhotos(PlaceList.ID) }

enum ListPhotoRunState {
  case idle
  case running(completed: Int, total: Int, task: Task<Void, Never>)
  case finished(ListPhotoSummary)
}

struct ListImportPayload: Sendable {
  var id: UUID
  var extraction: ListExtractionResult
  var matching: ListMatchingResult
  var pageURL: String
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
  private(set) var listPhotoRunState: ListPhotoRunState = .idle
  private var armedListPhotoRead: (id: PlaceList.ID, pageURL: String)?
  private var listPhotoDismissTask: Task<Void, Never>?
  private var queuedListPhotos: [(photos: [PlaceListPhoto], unpaired: Int)] = []

  var isReadingList: Bool {
    if case .reading = listReadState { return true }
    return false
  }
  var listReadReport: ListReadReport? {
    guard listReadPurpose == .report else { return nil }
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
      let matching: ListMatchingResult
      let matchingElapsed: TimeInterval
      if case .listPhotos = purpose {
        matching = ListMatchingResult(matches: [], throttleRetries: 0)
        matchingElapsed = 0
      } else {
        await self.updateListReadProgress("Matching 0 of \(extraction.entries.count)", id: id)
        let matchingStart = Date.now
        matching = try await matchListEntries(extraction.entries, pageURL: url, readID: id, purpose: purpose)
        matchingElapsed = Date.now.timeIntervalSince(matchingStart)
      }
      if purpose == .importList {
        await self.setListImportPayload(ListImportPayload(id: id, extraction: extraction, matching: matching,
          pageURL: url.absoluteString))
      } else if case let .listPhotos(listID) = purpose {
        let pairing = try await self.listPhotoPairing(extraction.entries, listID: listID)
        await self.enqueueListPhotos(pairing.photos, unpaired: pairing.unpaired)
      }
      return ListReadReport(extraction: extraction, matching: matching,
        readingElapsed: readingElapsed, matchingElapsed: matchingElapsed)
    }
  }

  func armListPhotoRead(for list: PlaceList) { armedListPhotoRead = (list.id, list.pageURL) }

  func beginArmedListPhotoRead(at url: URL, startRead: (PlaceList.ID) -> Void) {
    guard let armed = armedListPhotoRead else { return }
    armedListPhotoRead = nil
    guard PlaceListPageIdentity.canonical(armed.pageURL) == PlaceListPageIdentity.canonical(url.absoluteString) else { return }
    startRead(armed.id)
  }

  func beginArmedListPhotoRead(at url: URL) {
    beginArmedListPhotoRead(at: url) { [weak self] listID in
      self?.readCurrentPageAsList(purpose: .listPhotos(listID))
    }
  }

  func addListPhotos(_ photos: [PlaceListPhoto], unpaired: Int = 0) {
    guard !photos.isEmpty else { return }
    enqueueListPhotos(photos, unpaired: unpaired)
  }

  var isFetchingListPhotos: Bool {
    if case .running = listPhotoRunState { true } else { false }
  }

  var listPhotoMessage: String? {
    switch listPhotoRunState {
    case .idle: return nil
    case let .running(completed, total, _): return "List photos: \(completed) of \(total)"
    case let .finished(summary):
      var pieces = ["Added \(summary.added) list photos"]
      if summary.alreadyHadPicture > 0 { pieces.append("\(summary.alreadyHadPicture) had one") }
      if summary.failed > 0 { pieces.append("\(summary.failed) failed") }
      if summary.disallowed > 0 { pieces.append("\(summary.disallowed) disallowed") }
      if summary.unpaired > 0 { pieces.append("\(summary.unpaired) unmatched") }
      if case let .blocked(host) = summary.stopped { pieces.append("Stopped: \(host) blocked the request") }
      return pieces.joined(separator: " · ")
    }
  }

  func dismissListPhotoMessage() {
    listPhotoDismissTask?.cancel()
    listPhotoDismissTask = nil
    if case .finished = listPhotoRunState { listPhotoRunState = .idle }
  }

  private func listPhotoPairing(_ entries: [ExtractedListEntry], listID: PlaceList.ID) async throws -> IncomingPlaces.ListPhotoPairing {
    try await database.read { db in
      let saved = try PlaceListEntry.where { $0.listID.eq(listID) }.fetchAll(db)
      return IncomingPlaces.listPhotos(for: entries, among: saved)
    }
  }

  private func enqueueListPhotos(_ photos: [PlaceListPhoto], unpaired: Int) {
    guard !photos.isEmpty else { return }
    if isFetchingListPhotos { queuedListPhotos.append((photos, unpaired)); return }
    runListPhotos(photos, unpaired: unpaired)
  }

  private func runListPhotos(_ photos: [PlaceListPhoto], unpaired: Int) {
    let photos = ListPhotoFetcher.uniquePhotos(photos)
    guard !photos.isEmpty else { return }
    listPhotoDismissTask?.cancel()
    listPhotoDismissTask = nil
    let task = Task { @MainActor [weak self] in
      guard let self else { return }
      let summary: ListPhotoSummary
      do {
        summary = try await ListPhotoFetcher().fetch(photos, unpaired: unpaired) { completed, total in
          await MainActor.run {
            if case let .running(_, _, task) = self.listPhotoRunState {
              self.listPhotoRunState = .running(completed: completed, total: total, task: task)
            }
          }
        }
      } catch {
        summary = ListPhotoSummary(failed: photos.count, unpaired: unpaired)
      }
      self.listPhotoRunState = .finished(summary)
      if !self.queuedListPhotos.isEmpty {
        let next = self.queuedListPhotos.removeFirst()
        self.runListPhotos(next.photos, unpaired: next.unpaired)
      } else {
        self.listPhotoDismissTask = Task { @MainActor [weak self, clock] in
          do { try await clock.sleep(for: .seconds(10)) } catch { return }
          self?.dismissListPhotoMessage()
        }
      }
    }
    listPhotoRunState = .running(completed: 0, total: photos.count, task: task)
  }

  private func setListImportPayload(_ payload: ListImportPayload) {
    listImportPayload = payload
  }

  private func matchListEntries(_ incoming: [ExtractedListEntry], pageURL: URL, readID: UUID,
    purpose: ListReadPurpose) async throws -> ListMatchingResult {
    if case .listPhotos = purpose {
      return ListMatchingResult(matches: [], throttleRetries: 0)
    }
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
    let matcher = ListMatching()
    return try await matcher.matchReimport(incoming, savedEntries: existingEntries, places: savedPlaces) { unmatched in
      let alreadyMatched = incoming.count - unmatched.count
      let searched = try await matcher.match(unmatched) { completed, _ in
        await self.updateListReadProgress("Matching \(alreadyMatched + completed) of \(incoming.count)", id: readID)
      }
      await self.updateListReadProgress("Matching \(incoming.count) of \(incoming.count)", id: readID)
      return searched
    }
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
