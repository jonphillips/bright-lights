import Foundation

public enum JSONLDReader {
  public static func roots(in document: String, isJSON: Bool = false) throws -> [Any] {
    if isJSON {
      return [try JSONSerialization.jsonObject(with: Data(document.utf8))]
    }
    let pattern = #"(?is)<script\b[^>]*type\s*=\s*[\"']application/ld\+json[\"'][^>]*>(.*?)</script\s*>"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    return regex.matches(in: document, range: NSRange(document.startIndex..., in: document)).compactMap { match in
      guard let range = Range(match.range(at: 1), in: document) else { return nil }
      return try? JSONSerialization.jsonObject(with: Data(document[range].utf8))
    }
  }
}
