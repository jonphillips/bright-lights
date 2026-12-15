import Foundation

extension ListExtraction {
  static func replacingImages(in html: String) -> String {
    guard let regex = try? NSRegularExpression(pattern: #"(?is)<img\b[^>]*>"#) else { return html }
    let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
    var result = ""
    var cursor = html.startIndex
    var index = 0
    while index < matches.count {
      guard let range = Range(matches[index].range, in: html) else { index += 1; continue }
      let tag = String(html[range])
      let source = attribute("src", in: tag).map(ExtractionEngine.decodeEntities) ?? ""
      let alt = attribute("alt", in: tag).map(ExtractionEngine.decodeEntities) ?? ""
      result += html[cursor..<range.lowerBound]
      var end = range.upperBound
      var count = 1
      while !source.isEmpty, index + 1 < matches.count,
        let next = Range(matches[index + 1].range, in: html),
        html[end..<next.lowerBound].allSatisfy(\.isWhitespace),
        attribute("src", in: String(html[next])).map(ExtractionEngine.decodeEntities) == source {
        count += 1
        index += 1
        end = next.upperBound
      }
      var marker = " Image URL: \(source) Alt: \(alt)"
      if alt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let name = imageName(source) {
        marker += " Name: \(name)"
      }
      if count > 1 { marker += " Count: \(count)" }
      result += marker + " "
      cursor = end
      index += 1
    }
    result += html[cursor...]
    return result
  }

  static func imageName(_ source: String) -> String? {
    let path = source.prefix { $0 != "?" && $0 != "#" }
    guard let component = path.split(separator: "/").last else { return nil }
    let filename = component.lastIndex(of: ".").map { component[..<$0] } ?? component[...]
    var tokens: [String] = []
    for token in filename.split(whereSeparator: { "-_. ".contains($0) }) {
      if token.allSatisfy(\.isNumber) || (token.count >= 8 && token.allSatisfy(\.isHexDigit)) { continue }
      tokens.append(String(token).lowercased())
    }
    let name = tokens.joined(separator: " ")
    return name.isEmpty ? nil : name
  }

  private static func attribute(_ name: String, in tag: String) -> String? {
    let pattern = #"(?i)\b\#(name)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
      let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)) else { return nil }
    for index in 1...3 {
      if let range = Range(match.range(at: index), in: tag) { return String(tag[range]) }
    }
    return nil
  }
}
