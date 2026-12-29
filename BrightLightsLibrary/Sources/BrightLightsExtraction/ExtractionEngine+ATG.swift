import Foundation

extension ExtractionEngine {
  static func hasATGCards(_ document: PageDocument) -> Bool {
    !atgCardStarts(atgMarkup(document.rawValue)).isEmpty
  }

  /// Lossless-or-loud for calendar links: unreadable cards make the check incomplete.
  public static func atgEventPages(_ document: PageDocument, sourceURL: URL, now: Date) -> ExtractionResult {
    let html = atgMarkup(document.rawValue)
    let starts = atgCardStarts(html)
    var pages: [EventPageLink] = []
    var dropped = 0
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    for (index, start) in starts.enumerated() {
      let end = index + 1 < starts.count ? starts[index + 1].lowerBound : html.endIndex
      let card = atgCard(in: String(html[start.lowerBound..<end]))
      let headings = atgCaptures(#"(?is)<h2\b[^>]*>(.*?)</h2>"#, in: card)
      let paragraphs = atgCaptures(#"(?is)<p\b[^>]*>(.*?)</p>"#, in: card)
      guard let title = headings.first?.first.map(cleanHTML), !title.isEmpty,
        let dateText = paragraphs.map({ cleanHTML($0[0]) }).first(where: {
          $0.range(of: #"^(Mon|Tue|Wed|Thu|Fri|Sat|Sun), "#, options: .regularExpression) != nil
        }),
        let days = atgDays(dateText, calendar: calendar)
      else { dropped += 1; continue }
      if days.last < calendar.startOfDay(for: now) { continue }
      let anchors = atgCaptures(#"(?is)<a\b[^>]*\bhref=["']([^"']+)["'][^>]*>(.*?)</a>"#, in: card)
      let info = anchors.first { $0.count == 2 && cleanHTML($0[1]).localizedCaseInsensitiveContains("More info") }
      guard let href = info?.first, var url = URL(string: decodeEntities(href), relativeTo: sourceURL)?.absoluteURL,
        url.scheme == "https", url.host != nil else { dropped += 1; continue }
      var components = URLComponents(url: url, resolvingAgainstBaseURL: true)!
      components.query = nil
      components.fragment = nil
      guard let canonical = components.url else { dropped += 1; continue }
      url = canonical
      pages.append(EventPageLink(url: url, day: days.first, title: title,
        lastDay: days.last == days.first ? nil : days.last))
    }
    let warnings = dropped > 0 ? ["Dropped \(dropped) ATG cards with an invalid link, title, or day."] : []
    return ExtractionResult(listings: [], eventPages: pages, warnings: warnings, complete: !starts.isEmpty && dropped == 0)
  }

  private static func tagMatches(_ html: String) -> [(text: String, range: NSRange)] {
    let pattern = #"(?s)<!--.*?-->|</?[A-Za-z][\w:-]*(?:[^>"']|"[^"]*"|'[^']*')*>"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    let text = html as NSString
    return regex.matches(in: html, range: NSRange(location: 0, length: text.length)).map {
      (text.substring(with: $0.range), $0.range)
    }
  }

  private static func atgMarkup(_ html: String) -> String {
    let ranges = tagMatches(html).filter { $0.text.hasPrefix("<!--") }.map(\.range)
    let result = NSMutableString(string: html)
    for range in ranges.reversed() { result.deleteCharacters(in: range) }
    return result as String
  }

  private static func atgCardStarts(_ html: String) -> [Range<String.Index>] {
    tagMatches(html).compactMap { tag in
      guard !tag.text.hasPrefix("</"), !tag.text.hasPrefix("<!--"),
        let name = atgCaptures(#"(?i)^<([a-z][\w:-]*)"#, in: tag.text).first?.first else { return nil }
      let attributes = String(tag.text.dropFirst(name.count + 1))
      let matches = atgCaptures(#"([^\s=/>]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+)))?"#, in: attributes)
      guard matches.contains(where: { $0[0].lowercased() == "data-testid" && $0.dropFirst().contains("showCard") })
      else { return nil }
      return Range(tag.range, in: html)
    }
  }

  private static func atgCard(in fragment: String) -> String {
    guard let name = atgCaptures(#"(?i)^<([a-z][\w:-]*)"#, in: fragment).first?.first else { return "" }
    var depth = 0
    for match in tagMatches(fragment) {
      let tag = match.text
      let tagName = atgCaptures(#"(?i)^</?([a-z][\w:-]*)"#, in: tag).first?.first
      guard tagName?.lowercased() == name.lowercased() else { continue }
      if tag.hasPrefix("</") { depth -= 1 }
      else if !tag.hasSuffix("/>") { depth += 1 }
      if depth == 0, let range = Range(match.range, in: fragment) { return String(fragment[..<range.upperBound]) }
    }
    return ""
  }

  private static func atgCaptures(_ pattern: String, in html: String) -> [[String]] {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    return regex.matches(in: html, range: NSRange(html.startIndex..., in: html)).map { match in
      (1..<match.numberOfRanges).map { index in
        Range(match.range(at: index), in: html).map { String(html[$0]) } ?? ""
      }
    }
  }

  private static func atgDays(_ text: String, calendar: Calendar) -> (first: Date, last: Date)? {
    let pattern = #"^(Mon|Tue|Wed|Thu|Fri|Sat|Sun), ([A-Za-z]{3}) (\d{1,2})(?: - (Mon|Tue|Wed|Thu|Fri|Sat|Sun), ([A-Za-z]{3}) (\d{1,2}))?, (\d{4})$"#
    guard let fields = atgCaptures(pattern, in: text).first, fields.count == 7,
      let firstDay = Int(fields[2]), let year = Int(fields[6]) else { return nil }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    let months: [String] = formatter.shortMonthSymbols
    guard let firstMonth = months.firstIndex(of: fields[1]),
      let lastMonth = months.firstIndex(of: fields[4].isEmpty ? fields[1] : fields[4]),
      let lastDay = fields[5].isEmpty ? firstDay : Int(fields[5]) else { return nil }
    func date(_ year: Int, _ month: Int, _ day: Int) -> Date? {
      guard let value = calendar.date(from: DateComponents(year: year, month: month + 1, day: day)),
        calendar.component(.year, from: value) == year, calendar.component(.month, from: value) == month + 1,
        calendar.component(.day, from: value) == day else { return nil }
      return value
    }
    guard let first = date(year - (firstMonth > lastMonth ? 1 : 0), firstMonth, firstDay),
      let last = date(year, lastMonth, lastDay), first <= last else { return nil }
    return (first, last)
  }
}
