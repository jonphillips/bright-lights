import Foundation
import Testing
@testable import BrightLightsExtraction

@Suite struct ATGExtractionTests {
  private let now = ISO8601DateFormatter().date(from: "2026-12-15T17:00:00Z")!
  private let url = URL(string: "https://us.atgtickets.com/venues/example/whats-on/")!

  @Test func cardsAndRanges() async throws {
    let html = Self.card("Fri, Feb 19, 2027", "One")
      + Self.card("Fri, May 7 - Sat, May 8, 2027", "Two")
      + Self.card("Wed, Dec 30 - Sat, Jan 2, 2027", "Across")
      + Self.card("Mon, Nov 2, 2026", "Past")
    let engine = ExtractionEngine()
    let result = try await engine.extract(.html(html), sourceURL: url, source: .init(id: "test", adapter: .atgWhatsOn), now: now)
    #expect(result.complete)
    #expect(result.eventPages.map(\.title) == ["One", "Two", "Across"])
    #expect(result.eventPages[0].lastDay == nil)
    #expect(result.eventPages[0].url.absoluteString == "https://us.atgtickets.com/events/one/")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    #expect(calendar.dateComponents([.year, .month, .day], from: result.eventPages[1].lastDay!)
      == DateComponents(year: 2027, month: 5, day: 8))
    #expect(calendar.dateComponents([.year, .month, .day], from: result.eventPages[2].day)
      == DateComponents(year: 2026, month: 12, day: 30))
  }

  @Test func malformedAndAbsentCards() {
    let result = ExtractionEngine.atgEventPages(.html(Self.card("Fri, Feb 31, 2027", "Bad")), sourceURL: url, now: now)
    #expect(!result.complete)
    #expect(result.warnings.count == 1)
    #expect(!ExtractionEngine.hasATGCards(.html("<p>No cards</p>")))
  }

  @Test func noCardsFallsBackToJSONLD() async throws {
    let html = """
      <script type="application/ld+json">{"@type":"Event","name":"Example","startDate":"2027-02-19T20:00:00-05:00",
      "url":"https://us.atgtickets.com/events/example/"}</script>
      """
    let engine = ExtractionEngine()
    let source = SourceDescriptor(id: "test", adapter: .atgWhatsOn)
    #expect(engine.hasDeterministicRung(.html(html), sourceURL: url, source: source))
    let result = try await engine.extract(.html(html), sourceURL: url, source: source, now: now)
    #expect(result.eventPages.isEmpty)
    #expect(result.listings.first?.rung == .jsonLD)
  }

  static func card(_ date: String, _ title: String) -> String {
    """
    <div data-testid="showCard"><h2>\(title)</h2><p>Example Theatre</p><p>\(date)</p>
    <a href="/events/\(title.lowercased())/?ref=calendar"><span>More info</span></a></div>
    """
  }
}
