import BrightLightsExtraction
import Foundation
import Testing

@Suite struct HuntLateShowTests {
  private let url = URL(string: "https://example.com")!

  private func extract(_ event: String) async throws -> ExtractedListing {
    let result = try await ExtractionEngine().extract(.json("[\(event)]"), sourceURL: url, source: .init(id: "sample"))
    return try #require(result.listings.first)
  }

  private func date(_ value: String) throws -> Date {
    try #require(ISO8601DateFormatter().date(from: value))
  }

  @Test func linkedEventsAndDateOnlyEnds() async throws {
    let late = try await extract(#"{"@type":"Event","name":"Invented Late Set","startDate":"2027-01-09T22:30:00-05:00","endDate":"2027-01-10T00:30:00-05:00","url":"https://example.com/late"}"#)
    #expect(late.time == .performance(try date("2027-01-10T03:30:00Z")))
    #expect(late.stableKey == "sample:https://example.com/late")
    let encoded = try await extract(#"{"@type":"Event","name":"Invented &amp; Friends","startDate":"2027-01-09T20:00:00-05:00","url":"https://example.com/amp"}"#)
    #expect(encoded.title == "Invented & Friends")
    let dateOnly = try await extract(#"{"@type":"Event","name":"Invented Day","startDate":"2027-01-09","endDate":"2027-01-09"}"#)
    let midnight = try date("2027-01-09T05:00:00Z")
    #expect(dateOnly.time == .day(midnight))
    let sameDayEnd = try await extract(#"{"@type":"Event","name":"Invented Evening","startDate":"2027-01-09T20:00:00-05:00","endDate":"2027-01-09"}"#)
    #expect(sameDayEnd.time == .performance(try date("2027-01-10T01:00:00Z")))
    let shortHour = try await extract(#"{"@type":"Event","name":"Invented Set","startDate":"2027-01-09T22:30","endDate":"2027-01-10T0:30"}"#)
    #expect(shortHour.time == .performance(try date("2027-01-10T03:30:00Z")))
  }

  @Test func lateShowsAndRunsKeepTheirOriginalKeys() async throws {
    let late = try await extract(#"{"@type":"Event","name":"Invented Late Set","startDate":"2027-01-09T22:30:00-05:00","endDate":"2027-01-10T00:30:00-05:00"}"#)
    #expect(late.time == .performance(try date("2027-01-10T03:30:00Z")))
    #expect(late.stableKey == "sample:2ae39e506f8eb5350401cb65bbfa2d993955f74c2fcb08a6eee48db627dacee5")
    let start = try date("2027-01-10T01:00:00Z")
    for (end, expected) in [
      ("2027-01-10T22:00:00-05:00", "2027-01-11T03:00:00Z"),
      ("2027-01-10", "2027-01-10T05:00:00Z"),
      ("2027-01-10T08:00:00-05:00", "2027-01-10T13:00:00Z")
    ] {
      let event = try await extract("""
        {"@type":"Event","name":"Invented Run","startDate":"2027-01-09T20:00:00-05:00","endDate":"\(end)"}
        """)
      #expect(event.time == .run(opens: start, closes: try date(expected)))
    }
  }

  @Test func twinsPreserveOffersAndDistinctRoomsAndURLs() async throws {
    let date = "2027-01-09T19:00:00-05:00"
    let linked = #"{"@type":"Event","name":"Show","startDate":"\#(date)","url":"https://example.com/show"}"#
    let hash = #"{"@type":"Event","name":"Show","startDate":"\#(date)","offers":{"url":"https://example.com/tickets"}}"#
    let result = try await ExtractionEngine().extract(.json("[\(linked),\(hash)]"), sourceURL: url, source: .init(id: "sample"))
    let merged = try #require(result.listings.first)
    #expect(result.listings.count == 1)
    #expect(merged.eventURL?.absoluteString == "https://example.com/show")
    #expect(merged.ticketURL?.absoluteString == "https://example.com/tickets")
    let roomA = #"{"@type":"Event","name":"Show","startDate":"\#(date)","location":{"name":"Room A"}}"#
    let roomB = #"{"@type":"Event","name":"Show","startDate":"\#(date)","location":{"name":"Room B"}}"#
    let rooms = try await ExtractionEngine().extract(.json("[\(linked),\(roomA),\(roomB)]"), sourceURL: url, source: .init(id: "sample"))
    #expect(rooms.listings.count == 3)
    let hexURL = "https://example.com/:sha256:" + String(repeating: "a", count: 64)
    let other = #"{"@type":"Event","name":"Show","startDate":"\#(date)","url":"\#(hexURL)"}"#
    let urls = try await ExtractionEngine().extract(.json("[\(linked),\(other)]"), sourceURL: url, source: .init(id: "sample"))
    #expect(urls.listings.count == 2)
  }

  @Test func adapterMidnightIsDateOnly() async throws {
    let json = #"{"records":[{"fields":{"Event":"Invented Show","google_start_time":"2027-02-04T05:00:00Z"}}]}"#
    let result = try await ExtractionEngine().extract(.json(json), sourceURL: url,
      source: .init(id: "sample", adapter: .caveatJSON))
    let listing = try #require(result.listings.first)
    #expect(listing.time == .day(try date("2027-02-04T05:00:00Z")))
  }

  @Test func entitiesDecodeWithoutChangingTheKeyOrURLs() async throws {
    let event = try await extract(#"{"@type":"Event","name":"Invented &amp; Friends","startDate":"2027-01-09T20:00:00-05:00","location":{"name":"Room &amp; Hall"},"performer":{"name":"A &amp; B"},"offers":{"url":"https://example.com/?a=1&amp;b=2"}}"#)
    #expect(event.title == "Invented & Friends")
    #expect(event.room == "Room & Hall")
    #expect(event.performers == ["A & B"])
    #expect(event.stableKey == "sample:46455ae05812bc4e2b4dcd7417bbe61a7851d8ebeddb81e5be83f192812bfcc6")
    #expect(event.ticketURL?.absoluteString == "https://example.com/?a=1&amp;b=2")
  }
}
