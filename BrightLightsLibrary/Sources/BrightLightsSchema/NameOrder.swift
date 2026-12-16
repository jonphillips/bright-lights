import Foundation

public enum NameOrder {
  public static func sortKey(_ name: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let name = String(trimmed.drop(while: { !$0.isLetter && !$0.isNumber }))
    for article in ["The", "An", "A"] {
      guard let range = name.range(of: article, options: [.anchored, .caseInsensitive]),
        let next = name[range.upperBound...].first, next.isWhitespace else { continue }
      let remainder = name[range.upperBound...].drop(while: \.isWhitespace)
      if remainder.first?.isLetter == true { return String(remainder) }
    }
    return name
  }

  public static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
    let keys = folded(sortKey(lhs)).localizedStandardCompare(folded(sortKey(rhs)))
    if keys != .orderedSame { return keys }
    let names = folded(lhs).localizedStandardCompare(folded(rhs))
    if names != .orderedSame { return names }
    return lhs.compare(rhs, options: .literal)
  }

  public static func areInIncreasingOrder(_ lhs: String, _ rhs: String) -> Bool {
    compare(lhs, rhs) == .orderedAscending
  }

  private static func folded(_ name: String) -> String {
    name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
  }
}
