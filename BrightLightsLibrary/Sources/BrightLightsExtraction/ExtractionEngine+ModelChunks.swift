import Foundation

extension ExtractionEngine {
  struct ModelInputChunk {
    var text: String
    var links: String
  }

  private struct ListingRecords {
    var fragments: [String]
    var uncoveredHTML: String
  }

  static func modelChunks(in html: String, limit: Int = 5_000, maxListingsPerChunk: Int = 30) -> [ModelInputChunk] {
    let cleanHTML = stripNonVisibleMarkup(html)
    let visibleText = normalizedVisibleText(cleanHTML)
    let records = listingRecordFragments(in: cleanHTML)
    let recordText = records.fragments.map(normalizedVisibleText)
    let coveredCharacterCount = recordText.filter { !$0.isEmpty }.reduce(0) { $0 + $1.count }
    let coverage = visibleText.isEmpty ? 0 : Double(coveredCharacterCount) / Double(visibleText.count)
    if records.fragments.count >= 2, coverage >= 0.85 {
      let units = zip(recordText, records.fragments).map { text, fragment in
        ModelInputChunk(text: text, links: links(in: fragment))
      }
      var chunks = grouped(units, limit: limit, maxUnits: maxListingsPerChunk)
      let residualText = normalizedVisibleText(records.uncoveredHTML)
      if !residualText.isEmpty {
        chunks[0].text += "\n\(residualText)"
        let residualLinks = links(in: records.uncoveredHTML)
        if !residualLinks.isEmpty { chunks[0].links += "\n\(residualLinks)" }
      }
      return chunks
    }
    return grouped(blockChunks(in: cleanHTML), limit: limit, maxUnits: Int.max)
  }

  private static func stripNonVisibleMarkup(_ html: String) -> String {
    html
      .replacingOccurrences(of: #"(?s)<!--.*?-->"#, with: " ", options: .regularExpression)
      .replacingOccurrences(
        of: #"(?is)<(script|style|noscript)\b[^>]*>.*?</\1\s*>"#,
        with: " ", options: .regularExpression
      )
  }

  private static func blockChunks(in html: String) -> [ModelInputChunk] {
    guard let regex = try? NSRegularExpression(
      pattern: #"(?i)</?(?:address|article|aside|blockquote|br|dd|div|dl|dt|figcaption|figure|footer|h[1-6]|header|li|main|nav|ol|p|section|td|th|tr|ul)\b[^>]*>"#
    ) else { return [.init(text: normalizedVisibleText(html), links: links(in: html))] }
    let nsHTML = html as NSString
    let tags = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
    var parts: [String] = []
    var cursor = 0
    for tag in tags {
      if tag.range.location > cursor {
        parts.append(nsHTML.substring(with: NSRange(location: cursor, length: tag.range.location - cursor)))
      }
      cursor = NSMaxRange(tag.range)
    }
    if cursor < nsHTML.length { parts.append(nsHTML.substring(from: cursor)) }
    return parts.compactMap { part in
      let text = normalizedVisibleText(part)
      guard !text.isEmpty else { return nil }
      return ModelInputChunk(text: text, links: links(in: part))
    }
  }

  private static func grouped(
    _ units: [ModelInputChunk], limit: Int, maxUnits: Int
  ) -> [ModelInputChunk] {
    guard !units.isEmpty else { return [.init(text: "", links: "")] }
    var chunks: [ModelInputChunk] = []
    var current: [ModelInputChunk] = []
    var count = 0
    for unit in units {
      if current.isEmpty {
        current = [unit]
        count = unit.text.count
        continue
      }
      if current.count < maxUnits, count + unit.text.count <= limit {
        current.append(unit)
        count += unit.text.count
        continue
      }
      chunks.append(combine(current))
      if let previous = current.last, maxUnits > 1, previous.text.count + unit.text.count <= limit {
        current = [previous, unit]
        count = previous.text.count + unit.text.count
      } else {
        current = [unit]
        count = unit.text.count
      }
    }
    if !current.isEmpty { chunks.append(combine(current)) }
    return chunks
  }

  private static func combine(_ units: [ModelInputChunk]) -> ModelInputChunk {
    ModelInputChunk(
      text: units.map(\.text).joined(separator: "\n"),
      links: units.map(\.links).filter { !$0.isEmpty }.joined(separator: "\n")
    )
  }

  private static func listingRecordFragments(in html: String) -> ListingRecords {
    struct Tag {
      var name: String
      var isClosing: Bool
      var isVoid: Bool
      var range: NSRange
      var classes: [String]
    }
    guard let tagRegex = try? NSRegularExpression(pattern: #"(?is)<(/?)([a-z][a-z0-9:-]*)\b[^>]*>"#),
      let classRegex = try? NSRegularExpression(pattern: #"(?is)\bclass\s*=\s*(["'])(.*?)\1"#)
    else { return .init(fragments: [], uncoveredHTML: html) }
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
      return Tag(name: name, isClosing: match.range(at: 1).length > 0,
        isVoid: token.hasSuffix("/") || ["br", "img", "hr", "meta", "link", "input"].contains(name),
        range: match.range, classes: classes)
    }
    let candidates = tags.filter { !$0.isClosing && ["article", "div", "li", "section"].contains($0.name) }
    let classCounts = Dictionary(grouping: candidates.flatMap(\.classes), by: { $0 }).mapValues(\.count)
    let visibleCharacterCount = normalizedVisibleText(html).count
    guard visibleCharacterCount > 0 else { return .init(fragments: [], uncoveredHTML: html) }
    var qualifying: [(name: String, spans: [NSRange])] = []
    for marker in classCounts.filter({ $0.value >= 2 }).keys {
      let starts = candidates.filter { $0.classes.contains(marker) }
      var candidateSpans: [NSRange] = []
      for start in starts where !candidateSpans.contains(where: { NSLocationInRange(start.range.location, $0) }) {
        var depth = 0
        for tag in tags where tag.range.location >= start.range.location && tag.name == start.name {
          if tag.isClosing { depth -= 1 } else if !tag.isVoid { depth += 1 }
          guard depth == 0, tag.isClosing else { continue }
          candidateSpans.append(NSRange(location: start.range.location, length: NSMaxRange(tag.range) - start.range.location))
          break
        }
      }
      let characterCount = candidateSpans.reduce(0) { total, span in
        let text = normalizedVisibleText(nsHTML.substring(with: span))
        return total + text.count
      }
      // On Gotham, stripping non-visible comments leaves its repeated row elements covering 86.9%;
      // preserve the residual text below rather than requiring the rows to contain the whole page.
      guard Double(characterCount) / Double(visibleCharacterCount) >= 0.85 else { continue }
      qualifying.append((marker, candidateSpans))
    }
    guard let selected = qualifying.max(by: { lhs, rhs in
      lhs.spans.count == rhs.spans.count ? lhs.name > rhs.name : lhs.spans.count < rhs.spans.count
    }) else { return .init(fragments: [], uncoveredHTML: html) }
    let spans = selected.spans
    let fragments = spans.map { nsHTML.substring(with: $0) }
    let uncovered = NSMutableString(string: html)
    for span in spans.sorted(by: { $0.location > $1.location }) { uncovered.replaceCharacters(in: span, with: " ") }
    return .init(fragments: fragments, uncoveredHTML: uncovered as String)
  }
}
