import BrightLightsExtraction
import ChatAccessKit
import Dependencies
import Foundation
import LLMHandoffKit
import Observation

public enum ChatInboxEntry: Identifiable, Equatable, Sendable {
  case places(BLPlacesContract, staged: Date, fileURL: URL)
  case refresh(BLRefreshContract, staged: Date, fileURL: URL)
  case unreadable(fileURL: URL, reason: String)

  public var id: URL {
    switch self { case let .places(_, _, url), let .refresh(_, _, url), let .unreadable(url, _): url }
  }
  public var fileURL: URL { id }
  public var stagedAt: Date {
    switch self {
    case let .places(_, staged, _), let .refresh(_, staged, _): staged
    case .unreadable: .distantPast
    }
  }
}

public struct ChatInboxRecentRefresh: Identifiable, Equatable, Sendable {
  public var id: URL { fileURL }
  public var fileURL: URL
  public var modifiedAt: Date
  public var text: String
  public var receipt: RefreshReceipt?
}

public struct ChatInboxObservation: Sendable {
  public let snapshots: AsyncStream<[ChatInboxSnapshot]>
  public let stop: @MainActor @Sendable () -> Void
  public init(snapshots: AsyncStream<[ChatInboxSnapshot]>, stop: @escaping @MainActor @Sendable () -> Void) {
    self.snapshots = snapshots; self.stop = stop
  }
}

@MainActor
@Observable
public final class ChatInboxModel {
  public static let placesKind = ChatInboxItemKind(fileExtension: "blplaces", expiresUnclaimed: true, datesProcessedByClaim: true)
  public static let refreshKind = ChatInboxItemKind(fileExtension: "blrefresh", expiresUnclaimed: true, datesProcessedByClaim: true)
  public static let itemKinds = [placesKind, refreshKind]

  @ObservationIgnored @Dependency(\.brightLightsPlacesChatAccessContainer) private var container
  @ObservationIgnored @Dependency(\.chatInboxFiles) private var files
  @ObservationIgnored @Dependency(\.chatInboxRefreshFiles) private var refreshFiles
  @ObservationIgnored @Dependency(\.chatInboxWatcher) private var makeWatcher
  @ObservationIgnored @Dependency(\.date.now) private var now
  @ObservationIgnored private var watcher: ChatInboxObservation?
  @ObservationIgnored private var watcherTask: Task<Void, Never>?
  @ObservationIgnored private var folder: ChatAccessFolder?
  @ObservationIgnored private var reading = Set<URL>()
  @ObservationIgnored private var claimed = Set<URL>()
  @ObservationIgnored private var pendingMatches: [URL: (contract: BLPlacesContract, stagedAt: Date)] = [:]
  @ObservationIgnored private var preparingMatchBatch = false
  public let matching = StagedPlaceMatching()
  private var snapshots: [ChatInboxSnapshot] = []
  private var cache: [URL: ChatInboxEntry] = [:]
  public private(set) var message: String?
  public private(set) var recentRefreshes: [ChatInboxRecentRefresh] = []

  public init() {}

  isolated deinit { watcher?.stop(); watcherTask?.cancel() }

  public var entries: [ChatInboxEntry] {
    snapshots.compactMap { cache[$0.url] }.sorted {
      if $0.stagedAt != $1.stagedAt { return $0.stagedAt > $1.stagedAt }
      return $0.fileURL.lastPathComponent > $1.fileURL.lastPathComponent
    }
  }

  public func prepare() async {
    do {
      let folder = try await container.resolveAndCreateInbox()
      self.folder = folder
      if watcher == nil {
        let newWatcher = makeWatcher(folder)
        watcher = newWatcher
        watcherTask = Task { [weak self] in
          for await values in newWatcher.snapshots { self?.receive(values) }
        }
      }
      try await files.maintain(folder, Self.itemKinds, now)
      recentRefreshes = await Self.loadRecentRefreshes(from: folder, using: files, refreshFiles: refreshFiles, now: now)
      for entry in entries {
        if case let .places(contract, stagedAt, url) = entry {
          await matching.enqueue(contract, fileURL: url, stagedAt: stagedAt, startWorker: false)
        }
      }
      matching.startQueuedMatching()
      message = nil
    } catch { message = error.localizedDescription }
  }

  public func claim(_ url: URL) async throws {
    guard let folder else { return }
    let previousSnapshots = snapshots
    let previousEntry = cache[url]
    claimed.insert(url)
    await matching.cancel(url)
    cache[url] = nil
    snapshots.removeAll { $0.url == url }
    do {
      let kind = Self.itemKinds.first { $0.fileExtension == url.pathExtension } ?? Self.placesKind
      try await files.claim(folder, url, kind)
    } catch HandoffInboxError.alreadyClaimed {
      // Another device, or an open review, already removed the inbox file.
    } catch {
      claimed.remove(url)
      snapshots = previousSnapshots
      cache[url] = previousEntry
      if case let .places(contract, stagedAt, fileURL)? = previousEntry {
        await matching.enqueue(contract, fileURL: fileURL, stagedAt: stagedAt)
      }
      throw error
    }
    recentRefreshes = await Self.loadRecentRefreshes(from: folder, using: files, refreshFiles: refreshFiles, now: now)
  }

  public func refreshRecent() async {
    guard let folder else { return }
    recentRefreshes = await Self.loadRecentRefreshes(from: folder, using: files, refreshFiles: refreshFiles, now: now)
  }

  private func receive(_ values: [ChatInboxSnapshot]) {
    let urls = Set(values.map(\.url))
    claimed.formIntersection(urls)
    snapshots = values.filter { snapshot in
      !claimed.contains(snapshot.url) && Self.itemKinds.contains(where: { $0.fileExtension == snapshot.url.pathExtension })
    }
    Task { await matching.maintain(availableFiles: Set(snapshots.map(\.url))) }
    for snapshot in snapshots where snapshot.isCurrent && cache[snapshot.url] == nil && reading.insert(snapshot.url).inserted {
      Task { await read(snapshot) }
    }
  }

  private func read(_ snapshot: ChatInboxSnapshot) async {
    let date = (try? snapshot.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    do {
      let text = try await files.read(snapshot.url)
      guard snapshots.contains(where: { $0.url == snapshot.url }), !claimed.contains(snapshot.url) else {
        reading.remove(snapshot.url)
        await enqueueReadyMatches()
        return
      }
      do {
        if snapshot.url.pathExtension == Self.refreshKind.fileExtension {
          cache[snapshot.url] = .refresh(try BLRefreshContract.decode(text), staged: date, fileURL: snapshot.url)
        } else {
          let contract = try BLPlacesContract.decode(text)
          cache[snapshot.url] = .places(contract, staged: date, fileURL: snapshot.url)
          pendingMatches[snapshot.url] = (contract, date)
        }
      } catch { cache[snapshot.url] = .unreadable(fileURL: snapshot.url, reason: error.localizedDescription) }
    } catch {
      if snapshots.contains(where: { $0.url == snapshot.url }), !claimed.contains(snapshot.url) {
        cache[snapshot.url] = .unreadable(fileURL: snapshot.url, reason: error.localizedDescription)
      }
    }
    reading.remove(snapshot.url)
    await enqueueReadyMatches()
  }

  private func enqueueReadyMatches() async {
    guard !preparingMatchBatch, reading.isEmpty, !pendingMatches.isEmpty else { return }
    preparingMatchBatch = true
    let batch = pendingMatches.sorted { $0.value.stagedAt > $1.value.stagedAt }
    pendingMatches.removeAll()
    for (url, value) in batch {
      guard !claimed.contains(url), snapshots.contains(where: { $0.url == url }) else { continue }
      await matching.enqueue(value.contract, fileURL: url, stagedAt: value.stagedAt, startWorker: false)
    }
    matching.startQueuedMatching()
    preparingMatchBatch = false
    if reading.isEmpty, !pendingMatches.isEmpty { await enqueueReadyMatches() }
  }

  private static func loadRecentRefreshes(from folder: ChatAccessFolder, using files: ChatInboxFileClient,
    refreshFiles: ChatInboxRefreshFileClient, now: Date) async -> [ChatInboxRecentRefresh] {
    /// The UX is the 14-day undo window in ADR-0018 D8, expressed as seconds.
    let undoWindow: TimeInterval = 14 * 24 * 60 * 60
    guard let processed = try? await refreshFiles.processed(folder) else { return [] }
    var values: [ChatInboxRecentRefresh] = []
    for file in processed where file.url.pathExtension == refreshKind.fileExtension {
      guard !file.isDirectory, let modifiedAt = file.modifiedAt,
        (0...undoWindow).contains(now.timeIntervalSince(modifiedAt)),
        let text = try? await files.read(file.url) else { continue }
      values.append(.init(fileURL: file.url, modifiedAt: modifiedAt, text: text, receipt: RefreshReceipt.decode(text)))
    }
    return values.sorted { $0.modifiedAt > $1.modifiedAt }
  }
}

private enum ChatInboxFilesKey: DependencyKey {
  static let liveValue: ChatInboxFileClient = .live
}

private enum ChatInboxRefreshFilesKey: DependencyKey {
  static let liveValue: ChatInboxRefreshFileClient = .live
}

private enum BrightLightsPlacesContainerKey: DependencyKey {
  static var liveValue: ChatAccessContainerClient {
#if DEBUG
    .live(containerIdentifier: "iCloud.com.jonphillips.BrightLights", isDevelopment: true, appName: "Bright Lights")
#else
    .live(containerIdentifier: "iCloud.com.jonphillips.BrightLights", isDevelopment: false, appName: "Bright Lights")
#endif
  }
}

private enum ChatInboxWatcherKey: DependencyKey {
  static var liveValue: @MainActor @Sendable (ChatAccessFolder) -> ChatInboxObservation {
    { folder in
      let watcher = ChatInboxWatcher(folder: folder)
      watcher.start()
      return ChatInboxObservation(snapshots: watcher.snapshots, stop: { watcher.stop() })
    }
  }
}

extension DependencyValues {
  public var brightLightsPlacesChatAccessContainer: ChatAccessContainerClient {
    get { self[BrightLightsPlacesContainerKey.self] }
    set { self[BrightLightsPlacesContainerKey.self] = newValue }
  }
  public var chatInboxFiles: ChatInboxFileClient {
    get { self[ChatInboxFilesKey.self] }
    set { self[ChatInboxFilesKey.self] = newValue }
  }
  public var chatInboxRefreshFiles: ChatInboxRefreshFileClient {
    get { self[ChatInboxRefreshFilesKey.self] }
    set { self[ChatInboxRefreshFilesKey.self] = newValue }
  }
  public var chatInboxWatcher: @MainActor @Sendable (ChatAccessFolder) -> ChatInboxObservation {
    get { self[ChatInboxWatcherKey.self] }
    set { self[ChatInboxWatcherKey.self] = newValue }
  }
}
