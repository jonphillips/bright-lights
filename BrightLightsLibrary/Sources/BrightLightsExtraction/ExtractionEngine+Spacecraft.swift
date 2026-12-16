import Foundation

extension ExtractionEngine {
  /// Lossless-or-loud for calendar links. The calendar supplies days and titles; times come from the linked pages.
  public static func spacecraftEventPages(_ document: PageDocument, now: Date) -> ExtractionResult {
    let html = document.rawValue
    let starts = cardStarts(in: html)
    var pages: [EventPageLink] = []
    var dropped = 0
    for (index, start) in starts.enumerated() {
      let end = index + 1 < starts.count ? starts[index + 1].lowerBound : html.endIndex
      let card = String(html[start.lowerBound..<end])
      guard let month = classText("eventColl-month", in: card),
        let dayText = classText("eventColl-date", in: card), let day = Int(dayText),
        let anchor = captures(#"(?is)<[^>]+class\s*=\s*["'][^"']*\beventColl-eventInfo\b[^"']*["'][^>]*>\s*<a\b[^>]*href\s*=\s*["']([^"']+)["'][^>]*>(.*?)</a\s*>"#, in: card).first,
        let url = eventURL(anchor[0]), let date = calendarDay(month: month, day: day, now: now)
      else { dropped += 1; continue }
      let title = cleanHTML(anchor[1])
      guard !title.isEmpty else { dropped += 1; continue }
      pages.append(EventPageLink(url: url, day: date, title: title))
    }
    let warnings = dropped > 0 ? ["Dropped \(dropped) calendar cards with an invalid link, title, or day."] : []
    return ExtractionResult(listings: [], eventPages: pages, warnings: warnings, complete: !starts.isEmpty && dropped == 0)
  }

  static func hasSpacecraftCards(_ document: PageDocument) -> Bool {
    !cardStarts(in: document.rawValue).isEmpty
  }

  private static func cardStarts(in html: String) -> [Range<String.Index>] {
    let pattern = #"(?is)<(?:div|article)\b[^>]*\bclass\s*=\s*["'][^"']*(?<![\w-])eventColl-item(?![\w-])[^"']*["'][^>]*>"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    return regex.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { Range($0.range, in: html) }
  }

  private static func classText(_ name: String, in html: String) -> String? {
    let pattern = #"(?is)<[^>]+\bclass\s*=\s*["'][^"']*(?<![\w-])"# + name
      + #"(?![\w-])[^"']*["'][^>]*>([^<]*)"#
    return captures(pattern, in: html).first?.first?.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func captures(_ pattern: String, in html: String) -> [[String]] {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    return regex.matches(in: html, range: NSRange(html.startIndex..., in: html)).map { match in
      (1..<match.numberOfRanges).map { index in
        Range(match.range(at: index), in: html).map { String(html[$0]) } ?? ""
      }
    }
  }

  private static func eventURL(_ text: String) -> URL? {
    guard var components = URLComponents(string: decodeEntities(text)),
      let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme), components.host != nil
    else { return nil }
    components.query = nil
    components.fragment = nil
    return components.url
  }

  private static func calendarDay(month: String, day: Int, now: Date) -> Date? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    guard let monthIndex = formatter.shortMonthSymbols.firstIndex(where: { $0.caseInsensitiveCompare(month) == .orderedSame })
    else { return nil }
    let year = calendar.component(.year, from: now)
    let earliest = calendar.date(byAdding: .month, value: -1, to: calendar.startOfDay(for: now)) ?? now
    let candidates = (year - 1...year + 1).compactMap { candidateYear -> Date? in
      let parts = DateComponents(year: candidateYear, month: monthIndex + 1, day: day)
      guard let date = calendar.date(from: parts), date >= earliest,
        calendar.component(.year, from: date) == candidateYear,
        calendar.component(.month, from: date) == monthIndex + 1,
        calendar.component(.day, from: date) == day
      else { return nil }
      return date
    }
    return candidates.min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }
  }
}
