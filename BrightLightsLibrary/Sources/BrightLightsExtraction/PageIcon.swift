import Foundation

public enum PageIcon {
  public static func candidates(in html: String, pageURL: URL) -> [URL] {
    let elements = matches(#"(?is)<!--.*?-->|<script\b(?:[^>"']|"[^"]*"|'[^']*')*>.*?</script\s*>|<style\b(?:[^>"']|"[^"]*"|'[^']*')*>.*?</style\s*>|<link\b(?:[^>"']|"[^"]*"|'[^']*')*>"#, in: html)
    let tags = elements.filter { $0.lowercased().hasPrefix("<link") }
    var icons: [(url: URL, touch: Bool, size: Int, index: Int)] = []
    for (index, tag) in tags.enumerated() {
      var attributes: [String: String] = [:]
      let pattern = #"(?is)([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
      guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
      let text = tag as NSString
      for match in regex.matches(in: tag, range: NSRange(location: 0, length: text.length)) {
        let key = text.substring(with: match.range(at: 1)).lowercased()
        let value = (2...4).first { match.range(at: $0).location != NSNotFound }.map {
          text.substring(with: match.range(at: $0))
        }
        attributes[key] = value
      }
      let rel = Set((attributes["rel"] ?? "").lowercased().split(whereSeparator: \.isWhitespace).map(String.init))
      guard !rel.contains("mask-icon") else { continue }
      let touch = rel.contains("apple-touch-icon") || rel.contains("apple-touch-icon-precomposed")
      guard touch || rel.contains("icon"), let href = attributes["href"],
        let url = URL(string: href.replacingOccurrences(of: "&amp;", with: "&"), relativeTo: pageURL)?.absoluteURL,
        ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil,
        url.pathExtension.lowercased() != "svg",
        !(attributes["type"] ?? "").lowercased().contains("svg") else { continue }
      let sizes = (attributes["sizes"] ?? "").lowercased().split(whereSeparator: \.isWhitespace).compactMap { size -> Int? in
        let dimensions = size.split(separator: "x").compactMap { Int($0) }
        return dimensions.count == 2 ? min(dimensions[0], dimensions[1]) : nil
      }
      let size = sizes.max() ?? (touch && attributes["sizes"] == nil ? 180 : 0)
      icons.append((url, touch, size, index))
    }
    var seen = Set<URL>()
    return icons.sorted {
      if $0.touch != $1.touch { return $0.touch }
      if $0.size != $1.size { return $0.size > $1.size }
      return $0.index < $1.index
    }.compactMap { seen.insert($0.url).inserted ? $0.url : nil }
  }

  private static func matches(_ pattern: String, in value: String) -> [String] {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    let text = value as NSString
    return regex.matches(in: value, range: NSRange(location: 0, length: text.length)).map { text.substring(with: $0.range) }
  }
}
