import ChatAccessKit
import Foundation

public struct ChatInboxProcessedRefresh: Equatable, Sendable {
  public var url: URL
  public var modifiedAt: Date?
  public var isDirectory: Bool

  public init(url: URL, modifiedAt: Date?, isDirectory: Bool = false) {
    self.url = url; self.modifiedAt = modifiedAt; self.isDirectory = isDirectory
  }
}

public struct RefreshReceipt: Codable, Equatable, Sendable {
  public var snapshot: PlaceRefreshOperations.UndoSnapshot
  public var isUndone: Bool

  public static func decode(_ text: String) -> Self? {
    guard let data = RefreshReceiptFile.body(text).data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let encoded = object["_brightLightsRefreshUndo"],
      let snapshotData = try? JSONSerialization.data(withJSONObject: encoded),
      let snapshot = try? JSONDecoder().decode(PlaceRefreshOperations.UndoSnapshot.self, from: snapshotData) else { return nil }
    return Self(snapshot: snapshot, isUndone: object["_brightLightsRefreshUndone"] as? Bool ?? false)
  }
}

public struct ChatInboxRefreshFileClient: Sendable {
  public var processed: @Sendable (ChatAccessFolder) async throws -> [ChatInboxProcessedRefresh]
  public var saveReceipt: @Sendable (PlaceRefreshOperations.UndoSnapshot, URL) async throws -> Void
  public var markUndone: @Sendable (URL) async throws -> Void
  public var savePaste: @Sendable (String, PlaceRefreshOperations.UndoSnapshot, ChatAccessFolder, UUID) async throws -> URL

  public init(
    processed: @escaping @Sendable (ChatAccessFolder) async throws -> [ChatInboxProcessedRefresh],
    saveReceipt: @escaping @Sendable (PlaceRefreshOperations.UndoSnapshot, URL) async throws -> Void,
    markUndone: @escaping @Sendable (URL) async throws -> Void,
    savePaste: @escaping @Sendable (String, PlaceRefreshOperations.UndoSnapshot, ChatAccessFolder, UUID) async throws -> URL
  ) {
    self.processed = processed; self.saveReceipt = saveReceipt; self.markUndone = markUndone; self.savePaste = savePaste
  }

  public static let live = Self(
    processed: { folder in
      try await Task.detached(priority: .utility) {
        try FileManager.default.contentsOfDirectory(at: folder.processedURL,
          includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey], options: [.skipsHiddenFiles])
          .map { url in
            let values = try url.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey])
            return ChatInboxProcessedRefresh(url: url, modifiedAt: values.contentModificationDate, isDirectory: values.isDirectory ?? false)
          }
      }.value
    },
    saveReceipt: { snapshot, url in
      try await Task.detached(priority: .utility) { try RefreshReceiptFile.save(snapshot, at: url) }.value
    },
    markUndone: { url in
      try await Task.detached(priority: .utility) { try RefreshReceiptFile.markUndone(at: url) }.value
    },
    savePaste: { text, snapshot, folder, id in
      try await Task.detached(priority: .utility) { try RefreshReceiptFile.savePaste(text, snapshot: snapshot, folder: folder, id: id) }.value
    }
  )
}

private enum RefreshReceiptFile {
  static func save(_ snapshot: PlaceRefreshOperations.UndoSnapshot, at url: URL) throws {
    try updateJSON(at: url) { object in
      object["_brightLightsRefreshUndo"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot))
      object["_brightLightsRefreshUndone"] = false
    }
  }

  static func markUndone(at url: URL) throws {
    try updateJSON(at: url) { $0["_brightLightsRefreshUndone"] = true }
  }

  static func savePaste(_ rawText: String, snapshot: PlaceRefreshOperations.UndoSnapshot,
    folder: ChatAccessFolder, id: UUID) throws -> URL {
    try FileManager.default.createDirectory(at: folder.processedURL, withIntermediateDirectories: true)
    let text = BLPlacesContract.unfenced(rawText)
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    let marker = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("BL-") == true
      ? String(lines[0]) + "\n" : ""
    let bodyText = marker.isEmpty ? text : lines.dropFirst().joined(separator: "\n")
    guard let data = bodyText.data(using: .utf8), var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw ReceiptError.invalidDocument
    }
    object["_brightLightsRefreshUndo"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot))
    object["_brightLightsRefreshUndone"] = false
    let encoded = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    let url = folder.processedURL.appending(path: "paste-\(id.uuidString).blrefresh")
    try Data((marker + String(decoding: encoded, as: UTF8.self)).utf8).write(to: url, options: .atomic)
    return url
  }

  static func body(_ text: String) -> String {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    return lines.first?.hasPrefix("BL-") == true ? lines.dropFirst().joined(separator: "\n") : text
  }

  private static func updateJSON(at url: URL, update: (inout [String: Any]) throws -> Void) throws {
    var coordinationError: NSError?
    var writeError: Error?
    NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: [], error: &coordinationError) { target in
      do {
        let modifiedAt = try target.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let text = try String(contentsOf: target, encoding: .utf8)
        guard let data = body(text).data(using: .utf8), var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
          throw ReceiptError.invalidDocument
        }
        try update(&object)
        let output = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        let marker = text.split(separator: "\n", omittingEmptySubsequences: false).first
          .map(String.init).flatMap { $0.hasPrefix("BL-") ? $0 + "\n" : nil } ?? ""
        try (marker + String(decoding: output, as: UTF8.self)).write(to: target, atomically: true, encoding: .utf8)
        if let modifiedAt { try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: target.path) }
      } catch { writeError = error }
    }
    if let coordinationError { throw coordinationError }
    if let writeError { throw writeError }
  }

  private enum ReceiptError: LocalizedError {
    case invalidDocument
    var errorDescription: String? { "The refresh file could not store its undo record." }
  }
}
