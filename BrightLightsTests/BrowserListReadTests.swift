import BrightLightsExtraction
import BrightLightsPlaces
import Clocks
import Dependencies
import DependenciesTestSupport
import Foundation
import Testing
@testable import BrightLights

@Suite(.dependencies {
  $0.continuousClock = TestClock<Duration>()
  $0.uuid = .incrementing
})
@MainActor
struct BrowserListReadTests {
  @Dependency(\.continuousClock, as: TestClock<Duration>.self) private var clock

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
