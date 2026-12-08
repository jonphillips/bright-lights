import Foundation

public enum ChatPaste: Equatable, Sendable {
  case places(BLPlacesContract)
  case refresh(BLRefreshContract)

  public static func decode(_ rawText: String) throws -> Self {
    let text = BLPlacesContract.unfenced(rawText)
    let firstLine = text.split(separator: "\n", omittingEmptySubsequences: false).first?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if firstLine?.hasPrefix("BL-REFRESH ") == true { return .refresh(try BLRefreshContract.decode(text)) }
    if firstLine == "BL-REFRESH v1" { return .refresh(try BLRefreshContract.decode(text)) }
    if firstLine?.hasPrefix("BL-PLACES ") == true { return .places(try BLPlacesContract.decodePaste(text)) }

    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    let json = firstLine?.hasPrefix("BL-") == true ? lines.dropFirst().joined(separator: "\n") : text
    let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
    let firstPlace = (object?["places"] as? [[String: Any]])?.first
    if firstPlace?["ref"] != nil && firstPlace?["name"] != nil {
      return .refresh(try BLRefreshContract.decode(text))
    }
    return .places(try BLPlacesContract.decodePaste(text))
  }
}
