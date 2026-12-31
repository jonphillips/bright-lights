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
  case finished(documentURL: URL)
  case failed(String)
  case discarded(id: UUID, task: Task<Void, Never>)
}

enum ListReadPurpose: Equatable { case importList, addPage(PlaceList.ID), listPhotos(PlaceList.ID) }

enum ListPhotoRunState {
  case idle
  case running(completed: Int, total: Int, task: Task<Void, Never>)
  case finished(ListPhotoSummary)
}

enum CapturePageOutcome: Equatable {
  case pending, reading, readByMac, captured(shows: Int, new: Int, skipped: Int, venues: [String]), failed(String)
}

struct CapturePageProgress: Identifiable, Equatable {
  let page: CapturePage
  var outcome: CapturePageOutcome
  var id: String { page.url }
}

struct ListImportPayload: Sendable {
  var id: UUID
  var extraction: ListExtractionResult
  var matching: ListMatchingResult
  var pageURL: String
  var targetListID: PlaceList.ID? = nil
  var iconCandidates: [URL] = []
}

struct BrowserReadKey: Hashable {
  var sourceID: Source.ID
  var url: URL
}

enum BrowserReadState {
  case reading
  case finished(BrowserCaptureReport, Date)
  case failed(String)
}

@MainActor
@Observable
final class BrowserModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.apiKeyStore) private var apiKeyStore
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  @ObservationIgnored @Dependency(\.continuousClock) private var clock
  @ObservationIgnored @Dependency(\.date) private var date
  let page = WebPage.browser(contentMode: .desktop)
  private let captureEngine = BrowserCapture()
  /// The page already asked for its icon. A page can settle several times while it's open.
  @ObservationIgnored private var iconRequestedURL: URL?
  var currentRoundsSource: Source?
  private(set) var roundOpened: Set<Source.ID> = []
  var roundFinished = false
  var canAdvanceRound: Bool { !roundFinished && !isWalkingCapture }
  var pendingPage: (URL, String)?
  var pendingSources: [Source] = []
  private(set) var reads: [BrowserReadKey: BrowserReadState] = [:]
  private(set) var visibleURL: URL?
  private var visibleSourceID: Source.ID?
  private var chosenSourceIDs: [URL: Source.ID] = [:]
  private(set) var offscreenFailure: String?
  var errorMessage: String?

  private var visibleRead: BrowserReadState? {
    guard let url = Self.documentURL(visibleURL), let sourceID = visibleSourceID else { return nil }
    return reads[BrowserReadKey(sourceID: sourceID, url: url)]
  }

  var isReading: Bool {
    if case .reading = visibleRead { return true }
    return false
  }

  var runningReadCount: Int {
    reads.values.filter { if case .reading = $0 { return true }; return false }.count
  }

  var report: BrowserCaptureReport? {
    if case let .finished(report, _) = visibleRead { return report }
    return nil
  }

  var captureError: String? {
    if case let .failed(message) = visibleRead { return message }
    return nil
  }
  private(set) var capturePageProgress: [CapturePageProgress] = []
  private(set) var capturePageWalkFinished = false
  private var captureWalkTask: Task<Void, Never>?
  private var captureWalkStopRequested = false
  private(set) var isWalkingCapture = false
  private var expectedWalkURL: URL?
  private(set) var listReadState: ListReadState = .idle
  private(set) var listImportPayload: ListImportPayload?
  private(set) var listPhotoRunState: ListPhotoRunState = .idle
  private var armedListPhotoRead: (id: PlaceList.ID, pageURL: String)?
  private var listPhotoDismissTask: Task<Void, Never>?
  private var queuedListPhotos: [(photos: [PlaceListPhoto], unpaired: Int)] = []

  var isReadingList: Bool {
    if case .reading = listReadState { return true }
    return false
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
    iconRequestedURL = nil
    cancelCaptureWalk()
    dismissCaptureWalk()
    currentRoundsSource = source
    roundFinished = false
    roundOpened.insert(source.id)
    guard let url = URL(string: source.pageURL) else {
      navigationStarted(to: nil)
      return
    }
    navigationStarted(to: url)
    loadPage(url)
  }

  func startRound() {
    roundOpened.removeAll()
    roundFinished = false
  }

  func open(_ url: URL) {
    iconRequestedURL = nil
    cancelCaptureWalk()
    currentRoundsSource = nil
    navigationStarted(to: url)
    loadPage(url)
  }

  private func loadPage(_ url: URL) {
    Task { @MainActor in
      do {
        for try await _ in page.load(URLRequest(url: url)) {}
      } catch {}
    }
  }

  func capture(page webPage: WebPage, sources: [Source], assignedSource: Source? = nil) async {
    guard !isReading && !isWalkingCapture else { return }
    guard let url = webPage.url else { return }
    let source = assignedSource ?? SourcePageMatcher.source(
      for: url, among: sources, currentSource: currentRoundsSource
    )
    guard let html = await webPage.currentDOM(), !html.isEmpty,
      Self.documentURL(webPage.url) == Self.documentURL(url) else { return }
    guard let source else {
      pendingPage = (url, html)
      pendingSources = sources.filter { $0.retiredAt == nil }.sorted {
        if $0.id == currentRoundsSource?.id { return true }
        if $1.id == currentRoundsSource?.id { return false }
        return NameOrder.areInIncreasingOrder($0.name, $1.name)
      }
      return
    }
    await runCapture(source: source, url: url, html: html)
  }

  func captureAutomatically(at url: URL, html: String, sources: [Source]) async {
    guard let source = SourcePageMatcher.source(for: url, among: sources, currentSource: currentRoundsSource),
      SourcePageMatcher.allowsPassiveCapture(source) else { return }
    await runCapture(source: source, url: url, html: html, passive: true)
  }

  func markChecked(_ source: Source, note: String = "Marked checked") {
    Task {
      do {
        try await database.write { db in
          try Source.find(source.id).update {
            $0.lastCheckedAt = #bind(Date.now)
            $0.lastCheckOutcome = #bind(SourceCheckOutcome.succeeded)
            $0.consecutiveFailures = #bind(0)
            $0.lastCheckNote = #bind(note)
          }.execute(db)
        }
      } catch { errorMessage = error.localizedDescription }
    }
  }

  func choose(_ source: Source) {
    guard let (url, html) = pendingPage else { return }
    pendingPage = nil
    if let documentURL = Self.documentURL(url) {
      chosenSourceIDs[documentURL] = source.id
      if visibleURL == documentURL { visibleSourceID = source.id }
    }
    Task { await runCapture(source: source, url: url, html: html) }
  }

  func navigationStarted(to url: URL?, sources: [Source] = []) {
    if !isWalkingCapture || Self.documentURL(url) != Self.documentURL(expectedWalkURL) { cancelCaptureWalk() }
    visibleURL = Self.documentURL(url)
    if visibleURL != iconRequestedURL { iconRequestedURL = nil }
    visibleSourceID = url.flatMap { SourcePageMatcher.source(for: $0, among: sources, currentSource: currentRoundsSource)?.id }
      ?? visibleURL.flatMap { chosenSourceIDs[$0] } ?? currentRoundsSource?.id
    offscreenFailure = nil
    switch listReadState {
    case let .reading(id, documentURL, _, task) where Self.documentURL(url) != documentURL:
      task.cancel()
      showDiscardedRead(id: id)
    case let .finished(documentURL) where Self.documentURL(url) != documentURL:
      listReadState = .idle
    case .failed:
      listReadState = .idle
    default:
      break
    }
    if case .idle = listReadState { listImportPayload = nil }
  }

  func captureAll(source: Source) {
    guard !source.capturePageList.isEmpty, captureWalkTask == nil else { return }
    capturePageProgress = source.capturePageList.map { CapturePageProgress(page: $0, outcome: .pending) }
    capturePageWalkFinished = false
    captureWalkStopRequested = false
    isWalkingCapture = true
    captureWalkTask = Task { @MainActor [weak self] in
      guard let self else { return }
      await self.runCaptureWalk(source: source)
    }
  }

  func stopCaptureWalk() { captureWalkStopRequested = true }

  func dismissCaptureWalk() {
    guard capturePageWalkFinished else { return }
    capturePageProgress = []
    capturePageWalkFinished = false
  }

  private func cancelCaptureWalk() {
    guard !capturePageWalkFinished else { return }
    captureWalkTask?.cancel()
    captureWalkTask = nil
    captureWalkStopRequested = false
    isWalkingCapture = false
    capturePageProgress = []
    capturePageWalkFinished = false
    expectedWalkURL = nil
  }

  private func runCaptureWalk(source: Source) async {
    guard !Task.isCancelled else { return }
    defer {
      if !Task.isCancelled {
        isWalkingCapture = false
        captureWalkTask = nil
        if !capturePageProgress.isEmpty { capturePageWalkFinished = true }
      }
    }
    for (index, item) in capturePageProgress.enumerated() {
      guard !Task.isCancelled, !captureWalkStopRequested else { return }
      capturePageProgress[index].outcome = .reading
      do {
        guard let url = URL(string: item.page.url) else { throw WalkError.invalidURL }
        expectedWalkURL = url
        navigationStarted(to: url)
        for try await event in page.load(URLRequest(url: url)) where event == .finished { break }
        try checkWalkContinues()
        try await scrollUntilSettled()
        try checkWalkContinues()
        guard let html = await page.currentDOM(), !html.isEmpty else { throw WalkError.emptyPage }
        // The engine finishes a read whoever cancels, so text taken during a navigation must stop here.
        try Task.checkCancellation()
        let report = try await captureEngine.capture(source: source, pageURL: url, html: html, in: database)
        reads[BrowserReadKey(sourceID: source.id, url: Self.documentURL(url) ?? url)] = .finished(report, date.now)
        try Task.checkCancellation()
        if report.readByMac {
          capturePageProgress[index].outcome = .readByMac
        } else if report.listings.isEmpty && report.skippedCovered == 0 {
          capturePageProgress[index].outcome = .failed("No listings on this page")
        } else {
          capturePageProgress[index].outcome = .captured(shows: report.listings.count,
            new: report.newListings, skipped: report.skippedCovered, venues: report.skippedCoveredVenueNames)
        }
      } catch is CancellationError {
        return
      } catch WalkError.stopped {
        guard !Task.isCancelled else { return }
        capturePageProgress[index].outcome = .pending
        return
      } catch {
        guard !Task.isCancelled else { return }
        capturePageProgress[index].outcome = .failed(error.localizedDescription)
      }
      if index < capturePageProgress.count - 1 {
        guard !captureWalkStopRequested else { return }
        try? await clock.sleep(for: .seconds(3))
      }
    }
  }

  /// Stop takes effect after the current step (load, one scroll, capture), not mid-step.
  private func checkWalkContinues() throws {
    try Task.checkCancellation()
    if captureWalkStopRequested { throw WalkError.stopped }
  }

  private func scrollUntilSettled() async throws {
    var heights = [try await documentHeight()]
    var scrolls = 0
    repeat {
      try checkWalkContinues()
      _ = try await page.callJavaScript("window.scrollTo(0, document.body.scrollHeight)")
      scrolls += 1
      try await clock.sleep(for: .milliseconds(1500))
      heights.append(try await documentHeight())
    } while !CapturePageWalk.shouldStop(heights: heights, scrolls: scrolls)
  }

  private func documentHeight() async throws -> Int {
    (try await page.callJavaScript("document.body.scrollHeight") as? NSNumber)?.intValue ?? 0
  }

  func readCurrentPageAsList(purpose: ListReadPurpose) {
    cancelListReadTask()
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
      let extraction = try await ListExtraction().extract(.html(html), pageURL: url) { completed, total in
        await self.updateListReadProgress("Reading the page: chunk \(completed) of \(total)", id: id)
      }
      switch purpose {
      case .importList, .addPage:
        let targetListID: PlaceList.ID? = if case let .addPage(id) = purpose { id } else { nil }
        await self.updateListReadProgress("Matching 0 of \(extraction.entries.count)", id: id)
        let matching = try await matchListEntries(extraction.entries, pageURL: url, addingTo: targetListID, readID: id)
        await self.setListImportPayload(ListImportPayload(id: id, extraction: extraction, matching: matching,
          pageURL: url.absoluteString, targetListID: targetListID, iconCandidates: PageIcon.candidates(in: html, pageURL: url)))
      case let .listPhotos(listID):
        let pairing = try await self.listPhotoPairing(extraction.entries, listID: listID)
        await self.enqueueListPhotos(pairing.photos, unpaired: pairing.unpaired)
      }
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

  func fillListIcon(householdID: UUID, url: URL, candidates: [URL]) {
    Task {
      try? await ListIconFetcher().fill(householdID: householdID, pageURL: url, candidates: candidates)
    }
  }

  func captureListIcon(at url: URL, html: String) async {
    guard let match = try? await database.read({ db -> PlaceList? in
      let lists = try PlaceList.fetchAll(db)
      let entries = try PlaceListEntry.where { $0.pageURL.isNot(nil) }.fetchAll(db)
      return PlaceListPages.list(for: url.absoluteString, lists: lists, entries: entries)
    }), match.publisherIcon == nil,
      PlaceListOperations.publisherHost(url.absoluteString) == PlaceListOperations.publisherHost(match.pageURL),
      iconRequestedURL != Self.documentURL(url) else { return }
    iconRequestedURL = Self.documentURL(url)
    try? await ListIconFetcher().fill(householdID: match.householdID, pageURL: URL(string: match.pageURL) ?? url,
      candidates: PageIcon.candidates(in: html, pageURL: url))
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

  private func matchListEntries(_ incoming: [ExtractedListEntry], pageURL: URL, addingTo targetListID: PlaceList.ID?,
    readID: UUID
  ) async throws -> ListMatchingResult {
    let (existingEntries, savedPlaces) = try await database.read { db in
      let lists = try PlaceList.fetchAll(db)
      let pagedEntries = try PlaceListEntry.where { $0.pageURL.isNot(nil) }.fetchAll(db)
      guard let list = PlaceListPages.list(for: pageURL.absoluteString, lists: lists, entries: pagedEntries)
        ?? lists.first(where: { $0.id == targetListID && $0.coverage == nil })
      else { return ([PlaceListEntry](), [Place]()) }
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
    operation: @escaping @Sendable (UUID) async throws -> Void
  ) {
    cancelListReadTask()
    let id = uuid()
    let documentURL = Self.documentURL(url) ?? url
    let task = Task { @MainActor [weak self] in
      do {
        try await operation(id)
        guard !Task.isCancelled else { return }
        self?.finishListRead(documentURL: documentURL, id: id)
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

  private func finishListRead(documentURL: URL, id: UUID) {
    guard case let .reading(currentID, _, _, _) = listReadState, currentID == id else { return }
    listReadState = .finished(documentURL: documentURL)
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

  private func runCapture(source: Source, url: URL, html: String, passive: Bool = false) async {
    await readPage(source: source, url: url, passive: passive) {
      try await self.captureEngine.capture(source: source, pageURL: url, html: html, in: self.database,
        refreshCompleted: true)
    }
  }

  func readPage(source: Source, url: URL, passive: Bool,
    operation: () async throws -> BrowserCaptureReport
  ) async {
    let key = BrowserReadKey(sourceID: source.id, url: Self.documentURL(url) ?? url)
    switch reads[key] {
    case .reading: return
    case let .finished(_, date) where passive && self.date.now.timeIntervalSince(date) < 30 * 60: return
    default: break
    }
    if visibleURL == key.url && visibleSourceID == nil { visibleSourceID = source.id }
    reads[key] = .reading
    do {
      let report = try await operation()
      reads[key] = .finished(report, date.now)
      offscreenFailure = nil
    } catch {
      let message = error.localizedDescription
      reads[key] = .failed(message)
      offscreenFailure = visibleURL == key.url && visibleSourceID == key.sourceID ? nil : "\(source.name) · \(message)"
    }
  }

}

private enum ListReadError: LocalizedError {
  case emptyPage
  var errorDescription: String? { "The current page has no readable content." }
}

private enum WalkError: LocalizedError {
  case invalidURL
  case emptyPage
  case stopped

  var errorDescription: String? {
    switch self {
    case .invalidURL: "The saved page URL is invalid."
    case .emptyPage: "The page has no readable content."
    case .stopped: "Stopped."
    }
  }
}
