import BrightLightsPlaces
import Foundation

enum RefreshReceiptFile {
  struct Receipt: Sendable {
    var snapshot: PlaceRefreshOperations.UndoSnapshot
    var isUndone: Bool
  }

  static func save(_ snapshot: PlaceRefreshOperations.UndoSnapshot, at url: URL) throws {
    try updateJSON(at: url) { object in
      object["_brightLightsRefreshUndo"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot))
      object["_brightLightsRefreshUndone"] = false
    }
  }

  static func markUndone(at url: URL) throws {
    try updateJSON(at: url) { $0["_brightLightsRefreshUndone"] = true }
  }

  static func receipt(in text: String) -> Receipt? {
    let json = body(text)
    guard let data = json.data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let encoded = object["_brightLightsRefreshUndo"],
      let snapshotData = try? JSONSerialization.data(withJSONObject: encoded),
      let snapshot = try? JSONDecoder().decode(PlaceRefreshOperations.UndoSnapshot.self, from: snapshotData)
    else { return nil }
    return Receipt(snapshot: snapshot, isUndone: object["_brightLightsRefreshUndone"] as? Bool ?? false)
  }

  private static func updateJSON(at url: URL, update: (inout [String: Any]) throws -> Void) throws {
    var coordinationError: NSError?
    var writeError: Error?
    NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
      do {
        let modifiedAt = try coordinatedURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let text = try String(contentsOf: coordinatedURL, encoding: .utf8)
        guard let data = body(text).data(using: .utf8), var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
          throw ReceiptError.invalidDocument
        }
        try update(&object)
        let output = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        let marker = text.split(separator: "\n", omittingEmptySubsequences: false).first
          .map(String.init).flatMap { $0.hasPrefix("BL-") ? $0 + "\n" : nil } ?? ""
        try (marker + String(decoding: output, as: UTF8.self)).write(to: coordinatedURL, atomically: true, encoding: .utf8)
        if let modifiedAt { try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: coordinatedURL.path) }
      } catch { writeError = error }
    }
    if let coordinationError { throw coordinationError }
    if let writeError { throw writeError }
  }

  private static func body(_ text: String) -> String {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    return lines.first?.hasPrefix("BL-") == true ? lines.dropFirst().joined(separator: "\n") : text
  }

  private enum ReceiptError: Error, LocalizedError {
    case invalidDocument
    var errorDescription: String? { "The refresh file could not store its undo record." }
  }
}
