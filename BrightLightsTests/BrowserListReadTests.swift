import BrightLightsChecking
import BrightLightsExtraction
import BrightLightsPlaces
import BrightLightsSchema
import Clocks
import Dependencies
import DependenciesTestSupport
import Foundation
import LLMClientKit
import SQLiteData
import Testing
@testable import BrightLights

@Suite(.serialized, .dependencies {
  try $0.bootstrapBrightLightsDatabase()
  $0.date.now = Date(timeIntervalSince1970: 1_900_000_000)
  $0.continuousClock = TestClock<Duration>()
  $0.uuid = .incrementing
})
@MainActor
struct BrowserListReadTests {
  @Dependency(\.continuousClock, as: TestClock<Duration>.self) private var clock
  @Dependency(\.defaultDatabase) private var database

  @Test("only a list page without an icon requests its icon")
  func captureListIconForKnownPagesOnly() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 100)
    let saved = {
      var list = PlaceList(id: UUID(), householdID: household.id, title: "Saved",
      pageURL: "https://saved.test/saved", importedAt: now, createdAt: now, updatedAt: now)
      list.publisherIcon = Data([1])
      return list
    }()
    let missing = PlaceList(id: UUID(), householdID: household.id, title: "Missing",
      pageURL: "https://example.test/missing", importedAt: now, createdAt: now, updatedAt: now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      for list in [saved, missing] { try PlaceList.insert { PlaceList.Draft(list) }.execute(db) }
    }
    let requests = IconCaptureRequests()
    await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await requests.record(url)
        return PictureFetchResponse(data: Data(), statusCode: 403, effectiveURL: url, contentType: nil)
      })
    } operation: {
      let model = BrowserModel()
      let html = #"<link rel="icon" href="/icon.png">"#
      for address in ["https://example.test/missing", "https://saved.test/saved", "https://example.test/unrelated"] {
        await model.captureListIcon(at: URL(string: address)!, html: html)
      }
    }
    #expect(await requests.urls.map(\.path) == ["/icon.png"])
  }

  @Test("a Reddit alias can supply the saved list’s icon")
  func captureRedditAliasIcon() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 100)
    let list = PlaceList(id: UUID(), householdID: household.id, title: "Thread",
      pageURL: "https://www.reddit.com/r/foodnyc/comments/abc123", importedAt: now, createdAt: now, updatedAt: now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceList.insert { PlaceList.Draft(list) }.execute(db)
    }
    let requests = IconCaptureRequests()
    await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await requests.record(url)
        return PictureFetchResponse(data: Data(), statusCode: 403, effectiveURL: url, contentType: nil)
      })
    } operation: {
      let model = BrowserModel()
      await model.captureListIcon(at: URL(string: "https://old.reddit.com/r/FoodNYC/comments/ABC123/slug")!,
        html: #"<link rel="icon" href="/icon.png">"#)
    }
    #expect(await requests.urls.map(\.absoluteString) == ["https://old.reddit.com/icon.png"])
  }

  @Test("a page that settles twice requests its icon once until it is opened again")
  func captureListIconOncePerOpening() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 100)
    let list = PlaceList(id: UUID(), householdID: household.id, title: "Missing",
      pageURL: "https://example.test/missing", importedAt: now, createdAt: now, updatedAt: now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceList.insert { PlaceList.Draft(list) }.execute(db)
    }
    let requests = IconCaptureRequests()
    try await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await requests.record(url)
        return PictureFetchResponse(data: Data(), statusCode: 403, effectiveURL: url, contentType: nil)
      })
    } operation: {
      let model = BrowserModel()
      let page = try #require(URL(string: "https://example.test/missing"))
      let html = #"<link rel="icon" href="/icon.png">"#
      for _ in 1...2 {
        model.navigationStarted(to: page)
        await model.captureListIcon(at: page, html: html)
      }
      #expect(await requests.urls.count == 1)
      model.open(page)
      model.navigationStarted(to: page)
      await model.captureListIcon(at: page, html: html)
      #expect(await requests.urls.count == 2)
      model.navigationStarted(to: URL(string: "https://example.test/other"))
      model.navigationStarted(to: page)
      await model.captureListIcon(at: page, html: html)
      #expect(await requests.urls.count == 3)
    }
  }

  @Test("capture page edits use the stored list even with a stale source")
  func staleCapturePageEdits() throws {
    let householdID = try database.write { try Household.ensureDefault(in: $0, sharing: { _ in .private }).id }
    let pages = (1...3).map { CapturePage(title: "Page \($0)", url: "https://example.com/\($0)") }
    let source = Source(id: UUID(), householdID: householdID, registryID: "test", name: "Test",
      type: "venue", priority: "core", area: "NYC", mode: .manual, method: "fixture",
      listingURL: "https://example.com", registeredHosts: "[\"example.com\"]", cadence: "weekly",
      capturePages: CapturePage.encode(pages))
    try database.write { db in try Source.insert { Source.Draft(source) }.execute(db) }
    let model = SourceFixesModel()
    model.updateCapturePages(for: source) { $0.filter { $0.id != pages[0].id } }
    model.updateCapturePages(for: source) { $0.filter { $0.id != pages[1].id } }
    model.updateCapturePages(for: source) { current in
      current.map { page in
        var page = page
        if page.id == pages[2].id { page.title = "Renamed" }
        return page
      }
    }
    model.updateCapturePages(for: source) { CapturePage.moving($0, ids: [pages[0].id], before: pages[2].id) }
    let saved = try database.read { try Source.find(source.id).fetchOne($0) }
    #expect(saved?.capturePageList == [CapturePage(title: "Renamed", url: pages[2].url)])
    #expect(model.errorMessage == nil)
  }

  @Test("moving a page preserves other changes to the stored order")
  func staleMovePreservesOtherChanges() throws {
    let pages = (1...4).map { CapturePage(title: "Page \($0)", url: "https://example.com/\($0)") }
    let stored = [pages[1], pages[0], pages[2], pages[3]]
    let moved = CapturePage.moving(stored, ids: [pages[3].id], before: pages[2].id)
    #expect(moved == [pages[1], pages[0], pages[3], pages[2]])
    #expect(CapturePage.moving(Array(stored.dropLast()), ids: [pages[3].id], before: pages[2].id) == Array(stored.dropLast()))
  }

  @Test("reads continue across navigation and finish independently")
  func pageReadsAreIndependent() async {
    let source = Source(id: UUID(), householdID: UUID(), registryID: "test", name: "Test",
      type: "venue", priority: "core", area: "NYC", mode: .manual, method: "fixture",
      listingURL: "https://example.com", registeredHosts: "[\"example.com\"]", cadence: "weekly")
    let first = URL(string: "https://example.com/first")!
    let second = URL(string: "https://example.com/second")!
    let model = BrowserModel()
    let gate = PhotoRunGate()
    let report = BrowserCaptureReport(sourceID: source.id, sourceName: source.name, listings: [],
      rowsWritten: 0, newListings: 0, warnings: [], rung: nil, modelCalls: 0)
    model.navigationStarted(to: first, sources: [source])
    let task = Task {
      await model.readPage(source: source, url: first, passive: true) {
        await gate.hold()
        return report
      }
    }
    await gate.waitUntilStarted()
    #expect(model.isReading)
    model.navigationStarted(to: second, sources: [source])
    #expect(!model.isReading)
    #expect(model.runningReadCount == 1)
    await model.readPage(source: source, url: second, passive: true) { report }
    #expect(model.runningReadCount == 1)
    #expect(model.report == report)
    model.roundFinished = true
    await gate.release()
    await task.value
    model.navigationStarted(to: first, sources: [source])
    #expect(model.report == report)
    await model.readPage(source: source, url: first, passive: true) {
      Issue.record("A recent page should not be read again")
      return report
    }
    #expect(model.runningReadCount == 0)
  }

  @Test("Next remains available during a page read and is unavailable during a walk")
  func nextAvailability() async {
    let source = Source(id: UUID(), householdID: UUID(), registryID: "test", name: "Test",
      type: "venue", priority: "core", area: "NYC", mode: .manual, method: "fixture",
      listingURL: "https://example.com", registeredHosts: "[]", cadence: "weekly",
      capturePages: CapturePage.encode([CapturePage(title: "Page", url: "https://example.com/first")]))
    let url = URL(string: "https://example.com/first")!
    let model = BrowserModel()
    let gate = PhotoRunGate()
    let report = BrowserCaptureReport(sourceID: source.id, sourceName: source.name, listings: [],
      rowsWritten: 0, newListings: 0, warnings: [], rung: nil, modelCalls: 0)
    model.navigationStarted(to: url, sources: [source])
    let task = Task {
      await model.readPage(source: source, url: url, passive: true) {
        await gate.hold()
        return report
      }
    }
    await gate.waitUntilStarted()
    #expect(model.isReading)
    #expect(model.canAdvanceRound)
    model.captureAll(source: source)
    #expect(!model.canAdvanceRound)
    model.navigationStarted(to: URL(string: "https://other.example"))
    #expect(model.canAdvanceRound)
    await gate.release()
    await task.value
  }

  @Test("leaving a walk's page puts the new page on screen")
  func leavingWalkTracksNewPage() async {
    let source = Source(id: UUID(), householdID: UUID(), registryID: "test", name: "Test",
      type: "venue", priority: "core", area: "NYC", mode: .manual, method: "fixture",
      listingURL: "https://example.com", registeredHosts: "[\"example.com\"]", cadence: "weekly",
      capturePages: CapturePage.encode([CapturePage(title: "Page", url: "https://example.com/first")]))
    let next = URL(string: "https://example.com/next")!
    let model = BrowserModel()
    let report = BrowserCaptureReport(sourceID: source.id, sourceName: source.name, listings: [],
      rowsWritten: 0, newListings: 0, warnings: [], rung: nil, modelCalls: 0)
    model.navigationStarted(to: URL(string: "https://example.com/first"), sources: [source])
    model.captureAll(source: source)
    model.navigationStarted(to: next, sources: [source])
    #expect(!model.isWalkingCapture)
    await model.readPage(source: source, url: next, passive: true) { report }
    #expect(model.report == report)
  }

  @Test("a page given to another source from the picker shows its read, and again on return")
  func pickedSourceOwnsVisibleRead() async {
    func source(_ name: String) -> Source {
      Source(id: UUID(), householdID: UUID(), registryID: name, name: name,
        type: "venue", priority: "core", area: "NYC", mode: .manual, method: "fixture",
        listingURL: "https://example.com", registeredHosts: "[\"example.com\"]", cadence: "weekly")
    }
    let open = source("Open")
    let picked = source("Picked")
    let url = URL(string: "https://unclaimed.example/show")!
    await withDependencies {
      $0.apiKeyStore = APIKeyStore(read: { _ in nil }, write: { _, _ in })
    } operation: {
      let model = BrowserModel()
      model.currentRoundsSource = open
      model.navigationStarted(to: url, sources: [open, picked])
      model.pendingPage = (url, "<main>Show</main>")
      model.choose(picked)
      for _ in 0..<10_000 where model.captureError == nil && model.offscreenFailure == nil {
        try? await Task.sleep(for: .milliseconds(1))
      }
      #expect(model.captureError == BrowserCaptureError.noModelKey.localizedDescription)
      #expect(model.offscreenFailure == nil)
      model.navigationStarted(to: URL(string: "https://example.com"), sources: [open, picked])
      #expect(model.captureError == nil)
      model.navigationStarted(to: url, sources: [open, picked])
      #expect(model.captureError != nil)
    }
  }

  @Test("sources sharing a URL do not share visible read state")
  func sharedURLKeepsSourceIdentity() async {
    func source(_ name: String) -> Source {
      Source(id: UUID(), householdID: UUID(), registryID: name, name: name,
        type: "venue", priority: "core", area: "NYC", mode: .manual, method: "fixture",
        listingURL: "https://example.com", registeredHosts: "[\"example.com\"]", cadence: "weekly")
    }
    let first = source("First")
    let second = source("Second")
    let url = URL(string: "https://example.com")!
    let model = BrowserModel()
    let gate = PhotoRunGate()
    model.currentRoundsSource = first
    model.navigationStarted(to: url, sources: [first, second])
    let task = Task {
      await model.readPage(source: first, url: url, passive: true) {
        await gate.hold()
        throw CancellationError()
      }
    }
    await gate.waitUntilStarted()
    model.currentRoundsSource = second
    model.navigationStarted(to: url, sources: [first, second])
    #expect(!model.isReading)
    await gate.release()
    await task.value
    #expect(model.offscreenFailure?.hasPrefix("First · ") == true)
    #expect(model.captureError == nil)
  }

  @Test("passive reads run again after thirty minutes")
  func passiveReadExpires() async {
    let time = LockIsolated(Date(timeIntervalSince1970: 1_900_000_000))
    await withDependencies {
      $0.date = DateGenerator { time.value }
    } operation: {
      let source = Source(id: UUID(), householdID: UUID(), registryID: "test", name: "Test",
        type: "venue", priority: "core", area: "NYC", mode: .manual, method: "fixture",
        listingURL: "https://example.com", registeredHosts: "[]", cadence: "weekly")
      let url = URL(string: "https://example.com/first")!
      let model = BrowserModel()
      let report = BrowserCaptureReport(sourceID: source.id, sourceName: source.name, listings: [],
        rowsWritten: 0, newListings: 0, warnings: [], rung: nil, modelCalls: 0)
      var calls = 0
      await model.readPage(source: source, url: url, passive: true) { calls += 1; return report }
      time.withValue { $0.addTimeInterval(29 * 60) }
      await model.readPage(source: source, url: url, passive: true) { calls += 1; return report }
      time.withValue { $0.addTimeInterval(60) }
      await model.readPage(source: source, url: url, passive: true) { calls += 1; return report }
      #expect(calls == 2)
    }
  }

  @Test("failed offscreen reads name their source and can be retried")
  func failedPageCanBeRetried() async {
    let source = Source(id: UUID(), householdID: UUID(), registryID: "test", name: "Test",
      type: "venue", priority: "core", area: "NYC", mode: .manual, method: "fixture",
      listingURL: "https://example.com", registeredHosts: "[\"example.com\"]", cadence: "weekly")
    let url = URL(string: "https://example.com/first")!
    let model = BrowserModel()
    await model.readPage(source: source, url: url, passive: true) { throw CancellationError() }
    #expect(model.offscreenFailure?.hasPrefix("Test · ") == true)
    let report = BrowserCaptureReport(sourceID: source.id, sourceName: source.name, listings: [],
      rowsWritten: 0, newListings: 0, warnings: [], rung: nil, modelCalls: 0)
    await model.readPage(source: source, url: url, passive: true) { report }
    model.navigationStarted(to: url, sources: [source])
    #expect(model.report == report)
    #expect(model.offscreenFailure == nil)
  }

  @Test("navigation cancels a read and the discard notice expires")
  func navigationCancelsAndDismisses() async {
    let model = BrowserModel()
    let gate = ListReadGate()
    model.startListRead(at: pageURL) { _ in
      await gate.markStarted()
      do {
        try await Task.sleep(for: .seconds(3_600))
      } catch is CancellationError {
        await gate.markCancelled()
        throw CancellationError()
      }
    }
    await gate.waitUntilStarted()

    model.navigationStarted(to: otherURL)

    if case .discarded = model.listReadState {} else { Issue.record("Expected a discarded state") }
    await gate.waitUntilCancelled()
    await clock.advance(by: .seconds(5))
    await Task.yield()
    if case .idle = model.listReadState {} else { Issue.record("Expected the notice to expire to idle") }
  }

  @Test("a fragment-only navigation keeps the read running")
  func fragmentNavigationKeepsRead() async {
    let model = BrowserModel()
    let gate = ListReadGate()
    model.startListRead(at: pageURL) { id in
      await model.updateListReadProgress("Reading the page…", id: id)
      await gate.hold()
    }
    await gate.waitUntilStarted()

    model.navigationStarted(to: URL(string: "https://example.com/list#entry")!)

    if case .reading = model.listReadState {} else { Issue.record("Fragment navigation should keep reading") }
    await gate.release()
    while model.isReadingList { await Task.yield() }
    if case .finished = model.listReadState {} else { Issue.record("Expected the read to finish") }
  }

  @Test("late progress cannot replace a finished read")
  func lateProgressIsIgnored() async {
    let model = BrowserModel()
    let gate = ListReadGate()
    model.startListRead(at: pageURL) { id in
      await gate.saveID(id)
    }
    while model.isReadingList { await Task.yield() }
    if case .finished = model.listReadState {} else { Issue.record("Expected the read to finish") }

    guard let id = await gate.getSavedID() else { Issue.record("Expected saved read identity"); return }
    model.updateListReadProgress("late chunk update", id: id)

    #expect(model.listReadProgress == nil)
    if case .finished = model.listReadState {} else { Issue.record("Late progress changed the state") }
  }

  @Test("queued imports start after the current photo run and keep a stable total")
  func queuedImportRunsAfterCurrent() async throws {
    let placeIDs = try await insertPlaces(2)
    let gate = PhotoRunGate()
    let recorder = PhotoRunRecorder()
    let model = BrowserModel()
    await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        await recorder.record(url)
        if url.path == "/robots.txt" { return PictureFetchResponse(data: Data(), statusCode: 404, effectiveURL: url, contentType: nil) }
        if url.path == "/first.jpg" { await gate.hold() }
        return PictureFetchResponse(data: Data(), statusCode: 404, effectiveURL: url, contentType: nil)
      })
    } operation: {
      model.addListPhotos([PlaceListPhoto(placeID: placeIDs[0], imageURL: "https://queue.example.test/first.jpg")])
      await gate.waitUntilStarted()
      model.addListPhotos([PlaceListPhoto(placeID: placeIDs[1], imageURL: "https://queue.example.test/second.jpg")])
      if case let .running(_, total, _) = model.listPhotoRunState { #expect(total == 1) }
      else { Issue.record("Expected the first photo run to remain active") }

      await gate.release()
      while !(await recorder.urls.contains(where: { $0.path == "/second.jpg" })) { await Task.yield() }
      while model.isFetchingListPhotos { await Task.yield() }
    }
    #expect(await recorder.urls.filter { $0.path == "/robots.txt" }.count == 2)
    if case let .finished(summary) = model.listPhotoRunState { #expect(summary.failed == 1) }
    else { Issue.record("Expected the queued run to finish") }
  }

  @Test("navigation does not cancel a photo run")
  func navigationKeepsPhotoRun() async throws {
    let gate = PhotoRunGate()
    let model = BrowserModel()
    let placeID = try await insertPlaces(1)[0]
    await withDependencies {
      $0.pictureFetchClient = PictureFetchClient(fetch: { url, _ in
        if url.path == "/robots.txt" { return PictureFetchResponse(data: Data(), statusCode: 404, effectiveURL: url, contentType: nil) }
        await gate.hold()
        return PictureFetchResponse(data: Data(), statusCode: 404, effectiveURL: url, contentType: nil)
      })
    } operation: {
      model.addListPhotos([PlaceListPhoto(placeID: placeID, imageURL: "https://navigation.example.test/one.jpg")])
      await gate.waitUntilStarted()
      model.navigationStarted(to: otherURL)
      #expect(model.isFetchingListPhotos)
      await gate.release()
      while model.isFetchingListPhotos { await Task.yield() }
    }
    if case let .finished(summary) = model.listPhotoRunState { #expect(summary.failed == 1) }
    else { Issue.record("Expected the run to finish after navigation") }
  }

  @Test("the armed list read only starts for the matching canonical page")
  func armedReadChecksCanonicalPage() {
    let model = BrowserModel()
    let list = PlaceList(id: UUID(), householdID: UUID(), title: "Sample", pageURL: pageURL.absoluteString,
      importedAt: .now, createdAt: .now, updatedAt: .now)
    var started: [UUID] = []
    model.armListPhotoRead(for: list)
    model.beginArmedListPhotoRead(at: otherURL) { started.append($0) }
    #expect(started.isEmpty)
    model.armListPhotoRead(for: list)
    model.beginArmedListPhotoRead(at: URL(string: "https://example.com/list/?edition=2#top")!) { started.append($0) }
    #expect(started == [list.id])
  }

  private func insertPlaces(_ count: Int) async throws -> [UUID] {
    let household = Household(id: UUID())
    let places = (0..<count).map { Place(id: UUID(), householdID: household.id, name: "Photo \($0)", latitude: 40.7, longitude: -73.9) }
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      for place in places { try Place.insert { Place.Draft(place) }.execute(db) }
    }
    return places.map(\.id)
  }

  private var pageURL: URL { URL(string: "https://example.com/list")! }
  private var otherURL: URL { URL(string: "https://example.com/other")! }

}

private actor PhotoRunGate {
  private var started = false
  private var continuation: CheckedContinuation<Void, Never>?
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func hold() async {
    started = true
    waiters.forEach { $0.resume() }
    waiters.removeAll()
    await withCheckedContinuation { continuation = $0 }
  }
  func waitUntilStarted() async {
    guard !started else { return }
    await withCheckedContinuation { waiters.append($0) }
  }
  func release() { continuation?.resume(); continuation = nil }
}

private actor PhotoRunRecorder {
  private(set) var urls: [URL] = []
  func record(_ url: URL) { urls.append(url) }
}

private actor ListReadGate {
  private var started = false
  private var cancelled = false
  private var startWaiters: [CheckedContinuation<Void, Never>] = []
  private var cancelWaiters: [CheckedContinuation<Void, Never>] = []
  private var releaseContinuation: CheckedContinuation<Void, Never>?
  private var savedID: UUID?

  func markStarted() {
    started = true
    startWaiters.forEach { $0.resume() }
    startWaiters.removeAll()
  }

  func markCancelled() {
    cancelled = true
    cancelWaiters.forEach { $0.resume() }
    cancelWaiters.removeAll()
  }

  func waitUntilStarted() async {
    guard !started else { return }
    await withCheckedContinuation { startWaiters.append($0) }
  }

  func waitUntilCancelled() async {
    guard !cancelled else { return }
    await withCheckedContinuation { cancelWaiters.append($0) }
  }

  func hold() async {
    markStarted()
    await withCheckedContinuation { releaseContinuation = $0 }
  }

  func release() {
    releaseContinuation?.resume()
    releaseContinuation = nil
  }

  func saveID(_ id: UUID) { savedID = id }
  func getSavedID() -> UUID? { savedID }
}

private actor IconCaptureRequests {
  private(set) var urls: [URL] = []
  func record(_ url: URL) { urls.append(url) }
}
