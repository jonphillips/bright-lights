import Foundation
import Testing
@testable import BrightLightsExtraction

@Suite struct SpacecraftExtractionTests {
  private let now = ISO8601DateFormatter().date(from: "2026-12-15T17:00:00Z")!
  private let sourceURL = URL(string: "https://venue.example/calendar")!

  @Test("Calendar cards retain their links and infer the nearest permitted year")
  func calendarCards() async throws {
    let html = """
      <div class="item eventColl-item"><span class="eventColl-month">Dec</span><span class="eventColl-date">10</span>
      <h2 class="eventColl-eventInfo"><a href="https://www.eventbrite.com/e/one?aff=calendar#tickets">A &amp; B</a></h2></div>
      <div class="item eventColl-item"><span class="eventColl-month">Mar</span><span class="eventColl-date">4</span>
      <h2 class="eventColl-eventInfo"><a href="https://www.eventbrite.com/e/two">Second</a></h2></div>
      """
    let result = try await ExtractionEngine().extract(.html(html), sourceURL: sourceURL,
      source: .init(id: "invented", adapter: .spacecraftEvents), now: now)
    #expect(result.complete)
    #expect(result.listings.isEmpty)
    #expect(result.eventPages.map(\.title) == ["A & B", "Second"])
    #expect(result.eventPages.map(\.url.absoluteString) == ["https://www.eventbrite.com/e/one", "https://www.eventbrite.com/e/two"])
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    #expect(result.eventPages.map { calendar.dateComponents([.year, .month, .day], from: $0.day) } == [
      DateComponents(year: 2026, month: 12, day: 10), DateComponents(year: 2027, month: 3, day: 4)
    ])
  }

  @Test("Malformed cards make the calendar incomplete")
  func malformedCard() {
    let result = ExtractionEngine.spacecraftEventPages(.html("""
      <div class="eventColl-item"><span class="eventColl-month">Feb</span><span class="eventColl-date">31</span>
      <h2 class="eventColl-eventInfo"><a href="https://example.com/event">Invalid</a></h2></div>
      """), now: now)
    #expect(result.eventPages.isEmpty)
    #expect(!result.complete)
    #expect(!result.warnings.isEmpty)
  }

  @Test("An Eventbrite page and the old organizer adapter share identity")
  func identity() async throws {
    let organizer = #"<script>{"upcomingEvents":[{"name":"Show","start_date":"2027-03-04","start_time":"20:00","timezone":"America/New_York","url":"https://www.eventbrite.com/e/show"}]}</script>"#
    let page = #"<script type="application/ld+json">{"@type":"Event","name":"Show","startDate":"2027-03-04T20:00:00-05:00","url":"https://www.eventbrite.com/e/show?aff=calendar"}</script>"#
    let engine = ExtractionEngine()
    let old = try await engine.extract(.html(organizer), sourceURL: sourceURL, source: .init(id: "invented", adapter: .eventbriteOrganizer))
    let new = engine.deterministicListings(.html(page), sourceURL: URL(string: "https://www.eventbrite.com/e/show")!, source: .init(id: "invented"))
    #expect(old.listings.first?.stableKey == "invented:https://www.eventbrite.com/e/show")
    #expect(new.first?.stableKey == old.listings.first?.stableKey)
  }
}
