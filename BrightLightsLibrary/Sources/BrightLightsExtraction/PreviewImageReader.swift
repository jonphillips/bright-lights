import Foundation

public enum PreviewImageReader {
  public static func imageURL(in html: String, pageURL: URL) -> URL? {
    let metas = tags(named: "meta", in: html)
    let keys = ["og:image", "og:image:secure_url", "twitter:image", "twitter:image:src"]
    for key in keys {
      for tag in metas where attribute("property", in: tag)?.caseInsensitiveCompare(key) == .orderedSame
        || attribute("name", in: tag)?.caseInsensitiveCompare(key) == .orderedSame {
        if let content = attribute("content", in: tag), let url = resolved(content, against: pageURL) { return url }
      }
    }
    for root in (try? JSONLDReader.roots(in: html)) ?? [] {
      for value in imageValues(in: root) {
        if let url = resolved(value, against: pageURL) { return url }
      }
    }
    return nil
  }

  private static func imageValues(in value: Any) -> [String] {
    if let object = value as? [String: Any] {
      var values: [String] = []
      if let image = object["image"] {
        values.append(contentsOf: imageStrings(image))
      }
      for key in object.keys.sorted() where key != "image" {
        if let child = object[key] { values.append(contentsOf: imageValues(in: child)) }
      }
      return values
    } else if let array = value as? [Any] {
      return array.flatMap(imageValues)
    }
    return []
  }

  private static func imageStrings(_ value: Any) -> [String] {
    if let string = value as? String { return [string] }
    if let values = value as? [Any] { return values.flatMap(imageStrings) }
    if let object = value as? [String: Any], let url = object["url"] as? String { return [url] }
    return []
  }

  private static func resolved(_ raw: String, against pageURL: URL) -> URL? {
    let value = ExtractionEngine.decodeEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: value, relativeTo: pageURL)?.absoluteURL,
      ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
    return url
  }

  private static func tags(named name: String, in html: String) -> [String] {
    guard let regex = try? NSRegularExpression(pattern: #"(?is)<\#(name)\b[^>]*>"#) else { return [] }
    return regex.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { match in
      guard let range = Range(match.range, in: html) else { return nil }
      return String(html[range])
    }
  }

  private static func attribute(_ name: String, in tag: String) -> String? {
    let pattern = #"(?i)(?<![\w-])\#(name)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
      let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)) else { return nil }
    for index in 1...3 { if let range = Range(match.range(at: index), in: tag) { return String(tag[range]) } }
    return nil
  }
}
