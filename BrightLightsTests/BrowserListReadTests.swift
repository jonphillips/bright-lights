import BrightLightsExtraction
import BrightLightsPlaces
import BrightLightsSchema
import Clocks
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import BrightLights

@Suite(.serialized, .dependencies {
  try $0.bootstrapBrightLightsDatabase()
  $0.continuousClock = TestClock<Duration>()
  $0.uuid = .incrementing
})
@MainActor
struct BrowserListReadTests {
  @Dependency(\.continuousClock, as: TestClock<Duration>.self) private var clock
  @Dependency(\.defaultDatabase) private var database

  @Test("navigation cancels a read and the discard notice expires")
  func navigationCancelsAndDismisses() async {
    let model = BrowserModel()
    let gate = ListReadGate()
    let readyReport = report()
    model.startListRead(at: pageURL) { _ in
      await gate.markStarted()
      do {
        try await Task.sleep(for: .seconds(3_600))
      } catch is CancellationError {
        await gate.markCancelled()
        throw CancellationError()
      }
      return readyReport
    }
    await gate.waitUntilStarted()

    model.navigationStarted(to: otherURL)

    if case .discarded = model.listReadState {} else { Issue.record("Expected a discarded state") }
    await gate.waitUntilCancelled()
    await clock.advance(by: .seconds(5))
    await Task.yield()
    if case .idle = model.listReadState {} else { Issue.record("Expected the notice to expire to idle") }
  }

  @Test("a fragment-only navigation keeps the read and it can finish")
  func fragmentNavigationKeepsRead() async {
    let model = BrowserModel()
    let gate = ListReadGate()
    let readyReport = report()
    model.startListRead(at: pageURL) { id in
      await model.updateListReadProgress("Reading the page…", id: id)
      await gate.hold()
      return readyReport
    }
    await gate.waitUntilStarted()

    model.navigationStarted(to: URL(string: "https://example.com/list#entry")!)

    if case .reading = model.listReadState {} else { Issue.record("Fragment navigation should keep reading") }
    await gate.release()
    while model.isReadingList { await Task.yield() }
    if case .finished = model.listReadState {} else { Issue.record("Expected the report to finish") }
  }

  @Test("late progress cannot replace a finished report")
  func lateProgressIsIgnored() async {
    let model = BrowserModel()
    let gate = ListReadGate()
    let readyReport = report()
    model.startListRead(at: pageURL) { id in
      await gate.saveID(id)
      return readyReport
    }
    while model.isReadingList { await Task.yield() }
    if case .finished = model.listReadState {} else { Issue.record("Expected the report to finish") }

    guard let id = await gate.getSavedID() else { Issue.record("Expected saved read identity"); return }
    model.updateListReadProgress("late chunk update", id: id)

    #expect(model.listReadProgress == nil)
    if case .finished = model.listReadState {} else { Issue.record("Late progress changed the state") }
  }

  @Test("the list report counts photo URLs and groups their hosts")
  func photoReportCountsURLsAndHosts() {
    let extraction = ListExtractionResult(entries: [
      ExtractedListEntry(name: "One", imageURL: "https://images.example/one.jpg"),
      ExtractedListEntry(name: "Two", imageURL: "https://images.example/two.jpg"),
      ExtractedListEntry(name: "Three", imageURL: "https://cdn.example/three.jpg"),
      ExtractedListEntry(name: "Missing"),
      ExtractedListEntry(name: "Blank", imageURL: ""),
      ExtractedListEntry(name: "Whitespace", imageURL: " \n ")
    ], rung: .itemList)
    let report = ListReadReport(extraction: extraction,
      matching: ListMatchingResult(matches: [], throttleRetries: 0), readingElapsed: 0, matchingElapsed: 0)

    #expect(report.photosCount == 3)
    #expect(report.photoHosts == ["images.example": 2, "cdn.example": 1])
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

  private func report() -> ListReadReport {
    ListReadReport(
      extraction: ListExtractionResult(entries: [], rung: .itemList),
      matching: ListMatchingResult(matches: [], throttleRetries: 0),
      readingElapsed: 0, matchingElapsed: 0
    )
  }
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
