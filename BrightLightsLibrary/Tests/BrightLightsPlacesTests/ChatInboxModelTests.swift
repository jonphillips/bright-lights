import BrightLightsPlaces
import ChatAccessKit
import Dependencies
import DependenciesTestSupport
import Foundation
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
    let otherKind = folder.inboxURL.appending(path: "other.txt")
    try Data().write(to: older); try Data().write(to: unreadable); try Data().write(to: otherKind)

    let (stream, continuation) = AsyncStream<[ChatInboxSnapshot]>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let claims = InboxClaimRecorder()
    let valid = #"{"title":"Invented places","places":[{"name":"Invented Cafe","why":"Invented reason"}]}"#
    let model = ChatInboxModel()
    try await withDependencies {
      $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
      $0.brightLightsPlacesChatAccessContainer = ChatAccessContainerClient(
        resolveFolder: { folder }, resolveAndCreateInbox: { folder })
      $0.chatInboxFiles = ChatInboxFileClient(read: { url in
        if url == unreadable { throw InboxReadError.unreadable }
        return valid
      }, claim: { _, url, _ in await claims.record(url) }, maintain: { _, _, _ in })
      $0.chatInboxWatcher = { _ in ChatInboxObservation(snapshots: stream, stop: { continuation.finish() }) }
    } operation: {
      await model.prepare()
      continuation.yield([
        ChatInboxSnapshot(url: older, name: older.lastPathComponent, isCurrent: true),
        ChatInboxSnapshot(url: unreadable, name: unreadable.lastPathComponent, isCurrent: true),
        ChatInboxSnapshot(url: otherKind, name: otherKind.lastPathComponent, isCurrent: true)
      ])
      for _ in 0..<40 where model.entries.count < 2 { await Task.yield() }
      #expect(model.entries.count == 2)
      let sortedEntries = model.entries.sorted {
        if $0.stagedAt != $1.stagedAt { return $0.stagedAt > $1.stagedAt }
        return $0.fileURL.lastPathComponent > $1.fileURL.lastPathComponent
      }
      #expect(model.entries.map(\.fileURL) == sortedEntries.map(\.fileURL))
      #expect(model.entries.contains { if case .unreadable = $0 { true } else { false } })
      #expect(model.entries.contains { if case .places = $0 { true } else { false } })

      try await model.claim(unreadable)
      #expect(model.entries.map(\.fileURL) == [older])
    }
    #expect(await claims.urls == [unreadable])
  }
}

private enum InboxReadError: Error { case unreadable }

private actor InboxClaimRecorder {
  private(set) var urls: [URL] = []
  func record(_ url: URL) { urls.append(url) }
}
