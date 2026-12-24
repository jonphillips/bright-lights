import BrightLightsPlaces
import ChatAccessKit
import Dependencies
import DependenciesTestSupport
import Clocks
import Foundation
import MapPlacesKit
import LLMHandoffKit
import Testing

@Suite(.serialized)
@MainActor
struct ChatInboxModelTests {
  @Test func watchesCurrentFilesOrdersThemAndClaimsReadableOrUnreadableItems() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let folder = ChatAccessFolder(containerURL: root, isDevelopment: false)
    try FileManager.default.createDirectory(at: folder.inboxURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let older = folder.inboxURL.appending(path: "a-older.blplaces")
    let unreadable = folder.inboxURL.appending(path: "z-unreadable.blplaces")
    let refresh = folder.inboxURL.appending(path: "m-refresh.blrefresh")
    let otherKind = folder.inboxURL.appending(path: "other.txt")
    try Data().write(to: older); try Data().write(to: unreadable); try Data().write(to: otherKind)
    try FileManager.default.createDirectory(at: folder.processedURL, withIntermediateDirectories: true)
    let recent = folder.processedURL.appending(path: "recent-processed.blrefresh")
    try Data("BL-REFRESH v1\n{\"places\":[{\"ref\":\"a1b2c3d4\",\"name\":\"Cafe Invented\",\"nothing_found\":true}]}".utf8).write(to: recent)

    let (stream, continuation) = AsyncStream<[ChatInboxSnapshot]>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let claims = InboxClaimRecorder()
    let valid = #"{"title":"Invented places","places":[{"name":"Invented Cafe","why":"Invented reason"}]}"#
    let refreshText = "BL-REFRESH v1\n{\"places\":[{\"ref\":\"a1b2c3d4\",\"name\":\"Cafe Invented\",\"nothing_found\":true}]}"
    let now = Date()
    let model = ChatInboxModel()
    try await withDependencies {
      $0.date.now = now
      $0.uuid = .incrementing
      $0.mapPlaceSearch = MapPlaceSearchClient(search: { _, _ in [] }, searchPointsOfInterest: { _, _ in [] },
        complete: { _, _ in [] }, resolve: { _ in nil })
      $0.continuousClock = ImmediateClock()
      $0.brightLightsPlacesChatAccessContainer = ChatAccessContainerClient(
        resolveFolder: { folder }, resolveAndCreateInbox: { folder })
      $0.chatInboxFiles = ChatInboxFileClient(read: { url in
        if url == unreadable { throw InboxReadError.unreadable }
        if url.pathExtension == "blrefresh" { return refreshText }
        return valid
      }, claim: { _, url, _ in await claims.record(url) }, maintain: { _, _, _ in })
      $0.chatInboxRefreshFiles = .live
      $0.chatInboxWatcher = { _ in ChatInboxObservation(snapshots: stream, stop: { continuation.finish() }) }
    } operation: {
      await model.prepare()
      continuation.yield([
        ChatInboxSnapshot(url: older, name: older.lastPathComponent, isCurrent: true),
        ChatInboxSnapshot(url: unreadable, name: unreadable.lastPathComponent, isCurrent: true),
        ChatInboxSnapshot(url: refresh, name: refresh.lastPathComponent, isCurrent: true),
        ChatInboxSnapshot(url: otherKind, name: otherKind.lastPathComponent, isCurrent: true)
      ])
      for _ in 0..<40 where model.entries.count < 3 { await Task.yield() }
      #expect(model.entries.count == 3)
      let sortedEntries = model.entries.sorted {
        if $0.stagedAt != $1.stagedAt { return $0.stagedAt > $1.stagedAt }
        return $0.fileURL.lastPathComponent > $1.fileURL.lastPathComponent
      }
      #expect(model.entries.map(\.fileURL) == sortedEntries.map(\.fileURL))
      #expect(model.entries.contains { if case .unreadable = $0 { true } else { false } })
      #expect(model.entries.contains { if case .places = $0 { true } else { false } })
      #expect(model.entries.contains { if case .refresh = $0 { true } else { false } })
      #expect(model.recentRefreshes.map(\.fileURL.lastPathComponent) == [recent.lastPathComponent])

      try await model.claim(unreadable)
      #expect(Set(model.entries.map(\.fileURL)) == [older, refresh])
    }
    #expect(await claims.urls == [unreadable])
  }

  @Test func recentUsesTheFourteenDayWindowAndDismissedRefreshHasNoReceipt() async throws {
    let now = Date().addingTimeInterval(60)
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let folder = ChatAccessFolder(containerURL: root, isDevelopment: false)
    try FileManager.default.createDirectory(at: folder.processedURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let body = #"{"places":[{"ref":"a1b2c3d4","name":"Cafe Invented","nothing_found":true}]}"#
    let dismissed = folder.processedURL.appending(path: "dismissed.blrefresh")
    let expired = folder.processedURL.appending(path: "expired.blrefresh")
    try Data(("BL-REFRESH v1\n" + body).utf8).write(to: dismissed)
    try Data(("BL-REFRESH v1\n" + body).utf8).write(to: expired)
    try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-1)], ofItemAtPath: dismissed.path)
    try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-15 * 86_400)], ofItemAtPath: expired.path)
    let (stream, _) = AsyncStream<[ChatInboxSnapshot]>.makeStream()
    let model = ChatInboxModel()
    await withDependencies {
      $0.date.now = now
      $0.uuid = .incrementing
      $0.mapPlaceSearch = MapPlaceSearchClient(search: { _, _ in [] }, searchPointsOfInterest: { _, _ in [] },
        complete: { _, _ in [] }, resolve: { _ in nil })
      $0.continuousClock = ImmediateClock()
      $0.brightLightsPlacesChatAccessContainer = ChatAccessContainerClient(
        resolveFolder: { folder }, resolveAndCreateInbox: { folder })
      $0.chatInboxFiles = ChatInboxFileClient(read: { try String(contentsOf: $0, encoding: .utf8) },
        claim: { _, _, _ in }, maintain: { _, _, _ in })
      $0.chatInboxRefreshFiles = .live
      $0.chatInboxWatcher = { _ in ChatInboxObservation(snapshots: stream, stop: {}) }
    } operation: {
      await model.prepare()
      #expect(model.recentRefreshes.map { $0.fileURL.lastPathComponent } == [dismissed.lastPathComponent])
      #expect(model.recentRefreshes.first?.receipt == nil)
    }
  }

  @Test func alreadyClaimedStaysGoneButOtherClaimErrorsRestoreTheEntry() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let folder = ChatAccessFolder(containerURL: root, isDevelopment: false)
    try FileManager.default.createDirectory(at: folder.inboxURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = folder.inboxURL.appending(path: "race.blplaces")
    try Data().write(to: url)
    let (stream, continuation) = AsyncStream<[ChatInboxSnapshot]>.makeStream()
    let outcomes = InboxClaimOutcomes([InboxClaimFailure.failed, HandoffInboxError.alreadyClaimed])
    let model = ChatInboxModel()
    try await withDependencies {
      $0.mapPlaceSearch = MapPlaceSearchClient(search: { _, _ in [] }, searchPointsOfInterest: { _, _ in [] },
        complete: { _, _ in [] }, resolve: { _ in nil })
      $0.continuousClock = ImmediateClock()
      $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
      $0.brightLightsPlacesChatAccessContainer = ChatAccessContainerClient(
        resolveFolder: { folder }, resolveAndCreateInbox: { folder })
      $0.chatInboxFiles = ChatInboxFileClient(read: { _ in throw InboxReadError.unreadable }, claim: { _, _, _ in
        if let error = await outcomes.next() { throw error }
      }, maintain: { _, _, _ in })
      $0.chatInboxRefreshFiles = .live
      $0.chatInboxWatcher = { _ in ChatInboxObservation(snapshots: stream, stop: { continuation.finish() }) }
    } operation: {
      await model.prepare()
      continuation.yield([ChatInboxSnapshot(url: url, name: url.lastPathComponent, isCurrent: true)])
      for _ in 0..<40 where model.entries.isEmpty { await Task.yield() }
      #expect(model.entries.map(\.fileURL) == [url])
      await #expect(throws: InboxClaimFailure.self) { try await model.claim(url) }
      #expect(model.entries.map(\.fileURL) == [url])
      try await model.claim(url)
      #expect(model.entries.isEmpty)
      #expect(model.message == nil)
    }
  }
}

private enum InboxReadError: Error { case unreadable }

private actor InboxClaimRecorder {
  private(set) var urls: [URL] = []
  func record(_ url: URL) { urls.append(url) }
}

private enum InboxClaimFailure: Error, Equatable { case failed }

private actor InboxClaimOutcomes {
  private var errors: [any Error]
  init(_ errors: [any Error]) { self.errors = errors }
  func next() -> (any Error)? { errors.isEmpty ? nil : errors.removeFirst() }
}
