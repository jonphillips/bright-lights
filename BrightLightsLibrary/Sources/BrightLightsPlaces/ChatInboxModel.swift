import BrightLightsExtraction
import ChatAccessKit
import Dependencies
import Foundation
import Observation

public enum ChatInboxEntry: Identifiable, Equatable, Sendable {
  case places(BLPlacesContract, staged: Date, fileURL: URL)
  case unreadable(fileURL: URL, reason: String)

  public var id: URL {
    switch self { case let .places(_, _, url), let .unreadable(url, _): url }
  }
  public var fileURL: URL { id }
  public var stagedAt: Date {
    if case let .places(_, staged, _) = self { staged } else { .distantPast }
  }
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

  @ObservationIgnored @Dependency(\.brightLightsPlacesChatAccessContainer) private var container
  @ObservationIgnored @Dependency(\.chatInboxFiles) private var files
  @ObservationIgnored @Dependency(\.chatInboxWatcher) private var makeWatcher
  @ObservationIgnored @Dependency(\.date.now) private var now
  @ObservationIgnored private var watcher: ChatInboxObservation?
  @ObservationIgnored private var watcherTask: Task<Void, Never>?
  @ObservationIgnored private var folder: ChatAccessFolder?
  @ObservationIgnored private var reading = Set<URL>()
  @ObservationIgnored private var claimed = Set<URL>()
  private var snapshots: [ChatInboxSnapshot] = []
  private var cache: [URL: ChatInboxEntry] = [:]
  public private(set) var message: String?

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
      try await files.maintain(folder, [Self.placesKind], now)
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
      try await files.claim(folder, url, Self.placesKind)
    } catch {
      claimed.remove(url)
      snapshots = previousSnapshots
      cache[url] = previousEntry
      throw error
    }
  }

  private func receive(_ values: [ChatInboxSnapshot]) {
    let urls = Set(values.map(\.url))
    claimed.formIntersection(urls)
    snapshots = values.filter { !claimed.contains($0.url) && $0.url.pathExtension == Self.placesKind.fileExtension }
    for snapshot in snapshots where snapshot.isCurrent && cache[snapshot.url] == nil && reading.insert(snapshot.url).inserted {
      Task {
        defer { reading.remove(snapshot.url) }
        do {
          let text = try await files.read(snapshot.url)
          guard snapshots.contains(where: { $0.url == snapshot.url }), !claimed.contains(snapshot.url) else { return }
          do {
            let contract = try BLPlacesContract.decode(text)
            let date = (try? snapshot.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            cache[snapshot.url] = .places(contract, staged: date, fileURL: snapshot.url)
          } catch { cache[snapshot.url] = .unreadable(fileURL: snapshot.url, reason: error.localizedDescription) }
        } catch {
          guard snapshots.contains(where: { $0.url == snapshot.url }), !claimed.contains(snapshot.url) else { return }
          cache[snapshot.url] = .unreadable(fileURL: snapshot.url, reason: error.localizedDescription)
        }
      }
    }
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
