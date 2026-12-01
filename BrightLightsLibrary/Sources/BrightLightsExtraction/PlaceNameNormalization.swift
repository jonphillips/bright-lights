import Foundation

public enum PlaceNameNormalization {
  public static func normalized(_ value: String) -> String {
    var folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if folded.hasPrefix("the ") { folded.removeFirst(4) }
    folded = folded.replacingOccurrences(of: "&", with: " and ")
    return folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
      .map(String.init).joined()
  }
}
