import BrightLightsExtraction
import ChatAccessKit
import Dependencies
import Foundation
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
  @ObservationIgnored @Dependency(\.chatInboxWatcher) private var makeWatcher
  @ObservationIgnored @Dependency(\.date.now) private var now
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  @ObservationIgnored private var watcher: ChatInboxObservation?
  @ObservationIgnored private var watcherTask: Task<Void, Never>?
  @ObservationIgnored private var folder: ChatAccessFolder?
  @ObservationIgnored private var reading = Set<URL>()
  @ObservationIgnored private var claimed = Set<URL>()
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
      recentRefreshes = await Self.loadRecentRefreshes(from: folder, using: files, now: now)
      message = nil
    } catch { message = error.localizedDescription }
  }

  public func claim(_ url: URL) async throws {
    guard let folder else { return }
    let previousSnapshots = snapshots
    let previousEntry = cache[url]
    claimed.insert(url)
    cache[url] = nil
    snapshots.removeAll { $0.url == url }
    do {
      let kind = Self.itemKinds.first { $0.fileExtension == url.pathExtension } ?? Self.placesKind
      try await files.claim(folder, url, kind)
      recentRefreshes = await Self.loadRecentRefreshes(from: folder, using: files, now: now)
    } catch {
      claimed.remove(url)
      snapshots = previousSnapshots
      cache[url] = previousEntry
      throw error
    }
  }

  public func refreshRecent() async {
    guard let folder else { return }
    recentRefreshes = await Self.loadRecentRefreshes(from: folder, using: files, now: now)
  }

  public func savePastedRefresh(_ rawText: String, snapshot: PlaceRefreshOperations.UndoSnapshot) async throws {
    let folder = try await container.resolveAndCreateInbox()
    try FileManager.default.createDirectory(at: folder.processedURL, withIntermediateDirectories: true)
    let lines = rawText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let marker = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("BL-") == true
      ? lines[0] + "\n" : ""
    let body = marker.isEmpty ? rawText : lines.dropFirst().joined(separator: "\n")
    guard let data = body.data(using: .utf8), var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw BLRefreshContract.ContractError("Could not save the pasted refresh for undo.")
    }
    object["_brightLightsRefreshUndo"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot))
    object["_brightLightsRefreshUndone"] = false
    let encoded = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    let url = folder.processedURL.appending(path: "paste-\(uuid().uuidString).blrefresh")
    try Data((marker + String(decoding: encoded, as: UTF8.self)).utf8).write(to: url, options: .atomic)
    recentRefreshes = await Self.loadRecentRefreshes(from: folder, using: files, now: now)
  }

  private func receive(_ values: [ChatInboxSnapshot]) {
    let urls = Set(values.map(\.url))
    claimed.formIntersection(urls)
    snapshots = values.filter { snapshot in
      !claimed.contains(snapshot.url) && Self.itemKinds.contains(where: { $0.fileExtension == snapshot.url.pathExtension })
    }
    for snapshot in snapshots where snapshot.isCurrent && cache[snapshot.url] == nil && reading.insert(snapshot.url).inserted {
      Task {
        defer { reading.remove(snapshot.url) }
        do {
          let text = try await files.read(snapshot.url)
          guard snapshots.contains(where: { $0.url == snapshot.url }), !claimed.contains(snapshot.url) else { return }
          do {
            let date = (try? snapshot.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if snapshot.url.pathExtension == Self.refreshKind.fileExtension {
              cache[snapshot.url] = .refresh(try BLRefreshContract.decode(text), staged: date, fileURL: snapshot.url)
            } else {
              cache[snapshot.url] = .places(try BLPlacesContract.decode(text), staged: date, fileURL: snapshot.url)
            }
          } catch { cache[snapshot.url] = .unreadable(fileURL: snapshot.url, reason: error.localizedDescription) }
        } catch {
          guard snapshots.contains(where: { $0.url == snapshot.url }), !claimed.contains(snapshot.url) else { return }
          cache[snapshot.url] = .unreadable(fileURL: snapshot.url, reason: error.localizedDescription)
        }
      }
    }
  }

  private static func loadRecentRefreshes(from folder: ChatAccessFolder, using files: ChatInboxFileClient,
    now: Date) async -> [ChatInboxRecentRefresh] {
    /// The UX is the 14-day undo window in ADR-0018 D8, expressed as seconds.
    let undoWindow: TimeInterval = 14 * 24 * 60 * 60
    guard let urls = try? FileManager.default.contentsOfDirectory(at: folder.processedURL,
      includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey], options: [.skipsHiddenFiles]) else { return [] }
    var values: [ChatInboxRecentRefresh] = []
    for url in urls where url.pathExtension == refreshKind.fileExtension {
      guard let attributes = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey]),
        attributes.isDirectory != true, let modifiedAt = attributes.contentModificationDate,
        (0...undoWindow).contains(now.timeIntervalSince(modifiedAt)),
        let text = try? await files.read(url) else { continue }
      values.append(.init(fileURL: url, modifiedAt: modifiedAt, text: text))
    }
    return values.sorted { $0.modifiedAt > $1.modifiedAt }
  }
}

private enum ChatInboxFilesKey: DependencyKey {
  static let liveValue: ChatInboxFileClient = .live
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
  public var chatInboxWatcher: @MainActor @Sendable (ChatAccessFolder) -> ChatInboxObservation {
    get { self[ChatInboxWatcherKey.self] }
    set { self[ChatInboxWatcherKey.self] = newValue }
  }
}
