import Foundation

extension ExtractionEngine {
  struct ModelInputChunk {
    var text: String
    var links: String
  }

  static func modelChunks(in html: String, limit: Int = 3_500) -> [ModelInputChunk] {
    let records = listingRecordFragments(in: html)
    if !records.isEmpty {
      let units = records.map { ModelInputChunk(text: normalizedVisibleText($0), links: links(in: $0)) }
      return grouped(units, limit: limit)
    }
    let paragraphs = html
      .replacingOccurrences(
        of: #"(?i)</?(?:article|br|div|h[1-6]|li|main|p|section|tr|ul)\b[^>]*>"#,
        with: "\n", options: .regularExpression
      )
      .components(separatedBy: .newlines)
      .map { normalizedVisibleText($0) }
      .filter { !$0.isEmpty }
    guard !paragraphs.isEmpty else { return [.init(text: "", links: links(in: html))] }
    let units = paragraphs.map { ModelInputChunk(text: $0, links: "") }
    return grouped(units, limit: limit, includePageLinks: links(in: html))
  }

  private static func grouped(
    _ units: [ModelInputChunk], limit: Int, includePageLinks: String? = nil
  ) -> [ModelInputChunk] {
    var chunks: [ModelInputChunk] = []
    var current: [ModelInputChunk] = []
    var count = 0
    for unit in units {
      if !current.isEmpty, count + unit.text.count > limit {
        chunks.append(combine(current))
        current = [current[current.count - 1]]
        count = current[0].text.count
      }
      current.append(unit)
      count += unit.text.count
    }
    if !current.isEmpty { chunks.append(combine(current)) }
    if let includePageLinks, chunks.count == 1 { chunks[0].links = includePageLinks }
    return chunks
  }

  private static func combine(_ units: [ModelInputChunk]) -> ModelInputChunk {
    ModelInputChunk(
      text: units.map(\.text).joined(separator: "\n"),
      links: units.map(\.links).filter { !$0.isEmpty }.joined(separator: "\n")
    )
  }

  private static func listingRecordFragments(in html: String) -> [String] {
    struct Tag {
      var name: String
      var isClosing: Bool
      var isVoid: Bool
      var range: NSRange
      var classes: [String]
    }
    guard let tagRegex = try? NSRegularExpression(pattern: #"(?is)<(/?)([a-z][a-z0-9:-]*)\b[^>]*>"#),
      let classRegex = try? NSRegularExpression(pattern: #"(?is)\bclass\s*=\s*(["'])(.*?)\1"#)
    else { return [] }
    let nsHTML = html as NSString
    let fullRange = NSRange(location: 0, length: nsHTML.length)
    let tags = tagRegex.matches(in: html, range: fullRange).map { match -> Tag in
      let token = nsHTML.substring(with: match.range)
      let tokenString = token as NSString
      let tokenRange = NSRange(location: 0, length: tokenString.length)
      let classMatch = classRegex.firstMatch(in: token, range: tokenRange)
      let classes = classMatch.map { found in
        tokenString.substring(with: found.range(at: 2)).components(separatedBy: .whitespaces).filter { !$0.isEmpty }
      } ?? []
      let name = nsHTML.substring(with: match.range(at: 2)).lowercased()
      return Tag(
        name: name,
        isClosing: match.range(at: 1).length > 0,
        isVoid: token.hasSuffix("/") || ["br", "img", "hr", "meta", "link", "input"].contains(name),
        range: match.range,
        classes: classes
      )
    }
    let candidateTags = ["article", "div", "li", "section"]
    let candidates = tags.filter { !$0.isClosing && candidateTags.contains($0.name) }
    let signal = try? NSRegularExpression(pattern: #"(?i)(event|listing|show|schedule|performance|card|row|item)"#)
    let markers = candidates.flatMap { candidate in
      candidate.classes.filter { className in
        signal?.firstMatch(in: className, range: NSRange(location: 0, length: (className as NSString).length)) != nil
      }
    }
    let counts = Dictionary(grouping: markers, by: { $0 }).mapValues(\.count)
    guard let marker = counts.filter({ $0.value >= 2 }).max(by: { lhs, rhs in
      lhs.value == rhs.value ? lhs.key.count < rhs.key.count : lhs.value < rhs.value
    })?.key else { return [] }
    let starts = candidates.filter { $0.classes.contains(marker) }
    var records: [String] = []
    for start in starts {
      var depth = 0
      for tag in tags where tag.range.location >= start.range.location && tag.name == start.name {
        if tag.isClosing { depth -= 1 } else if !tag.isVoid { depth += 1 }
        guard depth == 0, tag.isClosing else { continue }
        let range = NSRange(location: start.range.location, length: NSMaxRange(tag.range) - start.range.location)
        records.append(nsHTML.substring(with: range))
        break
      }
    }
    return records
  }
}
