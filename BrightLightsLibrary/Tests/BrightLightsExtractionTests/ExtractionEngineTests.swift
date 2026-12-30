import Dependencies
import Foundation
import LLMClientKit
import Testing
@testable import BrightLightsExtraction

@Suite struct ExtractionEngineTests {
  private let sourceURL = URL(string: "https://example.com/events")!

  @Test("JSON-LD fixtures extract through the first rung")
  func jsonLD() async throws {
    let cases: [(String, String, Int, String, String, String, String, String, String)] = [
      ("bell-house.json", "bell-house", 5, "Duncan Trussell", "2026-11-19T00:30:00Z",
       "https://www.ticketmaster.com/duncan-trussell-brooklyn-new-york-11-18-2026/event/300063701DCE9DB2",
       "The George Lucas Talk Show", "2026-12-20T00:00:00Z",
       "https://www.ticketmaster.com/the-george-lucas-talk-show-brooklyn-new-york-12-19-2026/event/3000653B4011B32C"),
      ("ny-comedy-club.json", "ny-comedy-club", 21,
       "The Boy Friends ft: Jason Salmon, Keegan Tindall, Matt Lopes, Corey B, Alaina Hirschi, Myq Kaplan, Marcus Monroe",
       "2026-11-19T00:00:00Z",
       "https://newyorkcomedyclub.com/events/the-boy-friends-ft-jason-salmon-keegan-tindall-matt-lopes-corey-b-alaina-hirschi-myq-kaplan-marcus-monroe",
       "Jack Grady (Comedy Magic Show)", "2026-11-21T03:45:00Z",
       "https://newyorkcomedyclub.com/events/jack-grady-comedy")
    ]
    for (fixture, sourceID, count, firstTitle, firstStart, firstKey, lastTitle, lastStart, lastKey) in cases {
      let text = try fixtureText(fixture)
      let result = try await ExtractionEngine().extract(.json(text), sourceURL: sourceURL,
        source: .init(id: sourceID))
      #expect(result.listings.count == count)
      #expect(result.listings.first?.title == firstTitle)
      #expect(startISO(result.listings.first?.time) == firstStart)
      #expect(result.listings.first?.stableKey == "\(sourceID):\(firstKey)")
      #expect(result.listings.last?.title == lastTitle)
      #expect(startISO(result.listings.last?.time) == lastStart)
      #expect(result.listings.last?.stableKey == "\(sourceID):\(lastKey)")
      #expect(result.listings.allSatisfy { $0.rung == .jsonLD })
    }
  }

  @Test("JSON-LD separates event pages from offer links and keeps the fallback")
  func jsonLDEventAndTicketURLs() async throws {
    let document = #"{"@graph":[{"@type":"Event","name":"Offer Show","startDate":"2027-02-01T19:00:00-05:00","url":"https://events.example/show","offers":{"url":"https://tickets.example/show"}},{"@type":"Event","name":"No Offer Show","startDate":"2027-02-02T19:00:00-05:00","@id":"https://events.example/no-offer"}]}"#
    let result = try await ExtractionEngine().extract(.json(document), sourceURL: sourceURL,
      source: .init(id: "jsonld-links"))
    #expect(result.listings.count == 2)
    #expect(result.listings[0].eventURL?.absoluteString == "https://events.example/show")
    #expect(result.listings[0].ticketURL?.absoluteString == "https://tickets.example/show")
    #expect(result.listings[1].eventURL?.absoluteString == "https://events.example/no-offer")
    #expect(result.listings[1].ticketURL?.absoluteString == "https://events.example/no-offer")
  }

  @Test("adapters map the sampled source fixtures")
  func adapters() async throws {
    let cases: [(String, SourceDescriptor.Adapter, String, Int, String, String, String, String, String, String)] = [
      ("bowery-ballroom.html", .mercuryEast, "bowery-ballroom", 20, "Liana Flores", "2026-11-19T00:00:00Z",
       "https://mercuryeastpresents.com/tm-event/liana-flores", "Wild Pink", "2026-12-13T00:00:00Z",
       "https://mercuryeastpresents.com/tm-event/wild-pink"),
      ("brooklyn-steel.json", .aegAXS, "brooklyn-steel", 4, "The Music of Hey Arnold! Live!", "2027-01-17T01:00:00Z",
       "1706806", "Whitney", "2027-06-19T00:00:00Z", "1694427"),
      ("caveat.json", .caveatJSON, "caveat", 4, "Pitch Roast Live", "2026-11-19T00:00:00Z",
       "recL9b8lSSWVpFEBP", "The Power Joker: A Robert Moses Comedy Show", "2027-03-27T23:00:00Z",
       "rectT5FeZKkL6lsWM")
    ]
    for (fixture, adapter, sourceID, count, firstTitle, firstStart, firstKey, lastTitle, lastStart, lastKey) in cases {
      let value = try fixtureText(fixture)
      let document: PageDocument = fixture.hasSuffix(".html") ? .html(value) : .json(value)
      let result = try await ExtractionEngine().extract(document, sourceURL: sourceURL,
        source: .init(id: sourceID, adapter: adapter,
          adapterVenue: adapter == .aegAXS ? "Brooklyn Steel" : nil))
      #expect(result.listings.count == count)
      #expect(result.listings.first?.title == firstTitle)
      #expect(startISO(result.listings.first?.time) == firstStart)
      #expect(result.listings.first?.stableKey == "\(sourceID):\(firstKey)")
      #expect(result.listings.last?.title == lastTitle)
      #expect(startISO(result.listings.last?.time) == lastStart)
      #expect(result.listings.last?.stableKey == "\(sourceID):\(lastKey)")
      #expect(result.listings.allSatisfy { $0.rung == .adapter })
    }
  }

  @Test("Eventbrite organizer maps timed events and skips missing times")
  func eventbriteOrganizer() async throws {
    let document = #"<script>window.data={"upcomingEvents":[{"name":"  Invented   Comedy Night ","start_date":"2027-02-01","start_time":"7:30 PM","timezone":"America/New_York","url":"https://example.com/one"},{"name":"Invented Talk","start_date":"2027-02-02","start_time":"19:00:00","timezone":"America/New_York","is_cancelled":true,"url":"https://example.com/two"},{"name":"No time","start_date":"2027-02-03","timezone":"America/New_York","url":"https://example.com/three"}]};</script>"#
    let source = SourceDescriptor(id: "invented-organizer", adapter: .eventbriteOrganizer)
    let result = try await ExtractionEngine().extract(.html(document), sourceURL: sourceURL, source: source)
    #expect(result.listings.count == 2)
    #expect(result.listings[0].title == "Invented Comedy Night")
    #expect(result.listings[0].stableKey == "invented-organizer:https://example.com/one")
    #expect(result.listings[0].ticketURL?.absoluteString == "https://example.com/one")
    #expect(result.listings[0].eventURL?.absoluteString == "https://example.com/one")
    #expect(startISO(result.listings[0].time) == "2027-02-02T00:30:00Z")
    #expect(result.listings[0].status == .listed)
    #expect(result.listings[1].status == .cancelled)
    #expect(startISO(result.listings[1].time) == "2027-02-03T00:00:00Z")
    let empty = ExtractionEngine().deterministicListings(.html("<main>No events</main>"), sourceURL: sourceURL, source: source)
    #expect(empty.isEmpty)
  }

  @Test("model request includes New York today and reports token truncation")
  func modelDateAndTruncation() async throws {
    let now = ISO8601DateFormatter().date(from: "2026-11-25T04:59:00Z")!
    let output = #"{"listings":[{"title":"Invented Show","performers":[],"room":"","startsAt":"2026-12-01T20:00:00","opensAt":"","closesAt":"","eventURL":"https://example.com/show","ticketURL":"","onSaleDate":"","status":"listed"}]}"#
    let recorder = ModelRequestRecorder()
    let result = try await withDependencies {
      $0.modelClient = StubModelClient { request in
        await recorder.save(request)
        return ModelResponse(text: output, stopReason: "max_tokens")
      }
    } operation: {
      try await ExtractionEngine().extract(.html("<main>Show</main>"), sourceURL: sourceURL,
        source: .init(id: "date-test"), now: now)
    }
    let request = try #require(await recorder.request)
    #expect(request.messages.first?.text.hasPrefix("Today is 2026-11-24 in New York.") == true)
    #expect(request.system?.contains("use the year that puts the date closest to today") == true)
    #expect(request.maxTokens == 16000)
    #expect(result.listings.count == 1)
    #expect(result.listings[0].eventURL?.absoluteString == "https://example.com/show")
    #expect(result.listings[0].ticketURL == nil)
    #expect(!result.complete)
    #expect(result.warnings.contains("Model output hit the token limit; some listings may be missing."))

    for stopReason in ["max_tokens", "max_output_tokens"] {
      let truncated = try await withDependencies {
        $0.modelClient = StubModelClient { _ in ModelResponse(text: output, stopReason: stopReason) }
      } operation: {
        try await ExtractionEngine().extract(.html("<main>Show</main>"), sourceURL: sourceURL,
          source: .init(id: "truncated-\(stopReason)"), now: now)
      }
      #expect(truncated.listings.count == 1)
      #expect(!truncated.complete)
    }
  }

  @Test("model extraction chunks listing cards, deduplicates overlap, and records truncation")
  func modelChunkingAndOverlap() async throws {
    func card(_ title: String) -> String {
      #"<article class="event-card"><h2>"# + title + "</h2><p>" + String(repeating: "detail ", count: 240) + "</p></article>"
    }
    let html = "<main>" + card("Invented First") + card("Invented Middle") + card("Invented Last") + "</main>"
    let chunks = ExtractionEngine.modelChunks(in: html)
    #expect(chunks.count == 2)
    #expect(chunks[0].text.contains("Invented First"))
    #expect(chunks[0].text.contains("Invented Middle"))
    #expect(chunks[1].text.contains("Invented Middle"))
    #expect(chunks[1].text.contains("Invented Last"))

    let row: @Sendable (String, String) -> String = { title, slug in
      #"{"title":"\#(title)","performers":[],"room":"Invented Room","startsAt":"2027-02-01T20:00:00","opensAt":"","closesAt":"","eventURL":"https://example.com/\#(slug)","ticketURL":"","onSaleDate":"","status":"listed"}"#
    }
    let recorder = ModelRequestRecorder()
    let result = try await withDependencies {
      $0.modelClient = StubModelClient { request in
        await recorder.save(request)
        if request.messages.first?.text.contains("Part 1 of 2") == true {
          return ModelResponse(text: #"{"listings":["# + row("Invented First", "first") + "," + row("Invented Middle", "middle") + "]}")
        }
        return ModelResponse(text: #"{"listings":["# + row("Invented Middle", "middle") + "," + row("Invented Last", "last") + "]}", stopReason: "max_tokens")
      }
    } operation: {
      try await ExtractionEngine().extract(.html(html), sourceURL: sourceURL,
        source: .init(id: "invented-chunk-source"))
    }
    let requests = await recorder.requests
    let titles: [String] = result.listings.map { $0.title }
    #expect(requests.count == 2)
    #expect(titles == ["Invented First", "Invented Middle", "Invented Last"])
    #expect(!result.complete)
    #expect(result.warnings.contains("Model output hit the token limit; some listings may be missing."))

    let thirtyOneListings = (1...31).map { #"<article class="event-card">Invented #\#($0)</article>"# }.joined()
    let cappedChunks = ExtractionEngine.modelChunks(in: thirtyOneListings)
    #expect(cappedChunks.count == 2)
    #expect(cappedChunks[0].text.components(separatedBy: "Invented #").count - 1 == 30)
    #expect(cappedChunks[1].text.contains("Invented #30"))
    #expect(cappedChunks[1].text.contains("Invented #31"))
  }

  @Test("nav-heavy pages retain all text instead of selecting menu classes as event records")
  func navHeavyPageKeepsListings() {
    let navigation = (1...20).map { #"<li class="menu-item"><a href="/menu/\#($0)">Nav \#($0)</a></li>"# }.joined()
    let listings = (1...31).map { index in
      #"<div class="gsc-schedule-row"><div class="gsc-schedule-date">Date one \#(index)</div><div class="gsc-schedule-date">Date two</div><div class="gsc-schedule-date">Date three</div><div class="gsc-schedule-time">Time one</div><div class="gsc-schedule-time">Time two</div><div class="gsc-schedule-time">Time three</div><h2>Invented Listing \#(index)</h2></div>"#
    }.joined()
    let html = "<div class=\"et_pb_row\">\(navigation)\(listings)</div>"
      + #"<script>window.injected = "<div class='fake'>script payload</div>";</script><!-- <div class="gsc-schedule-date">comment only</div> -->"#
    let chunks = ExtractionEngine.modelChunks(in: html)
    let combinedText = chunks.map(\.text).joined(separator: " ")
    #expect(chunks.count == 2)
    #expect(chunks.allSatisfy { $0.text.components(separatedBy: "Invented Listing ").count - 1 <= 30 })
    #expect(chunks[0].text.contains("Invented Listing 1"))
    #expect(chunks[1].text.contains("Invented Listing 31"))
    #expect(!combinedText.contains("script payload"))
    #expect(!combinedText.contains("comment only"))
    #expect(!combinedText.contains("window.injected"))
    #expect(combinedText.contains("Nav 20"))
    for index in 1...31 { #expect(combinedText.contains("Invented Listing \(index)")) }
  }

  @Test("the block path splits pages over 5,000 visible characters and keeps shorter pages whole")
  func blockPathUsesFiveThousandCharacterLimit() {
    let longBlock = String(repeating: "long block ", count: 80)
    let shortBlock = String(repeating: "short block ", count: 70)
    let longPage = (1...6).map { _ in "<p>\(longBlock)</p>" }.joined()
    let shortPage = (1...4).map { _ in "<p>\(shortBlock)</p>" }.joined()
    let longChunks = ExtractionEngine.modelChunks(in: longPage)
    let shortChunks = ExtractionEngine.modelChunks(in: shortPage)
    #expect(ExtractionEngine.normalizedVisibleText(longPage).count > 5_000)
    #expect(ExtractionEngine.normalizedVisibleText(shortPage).count < 5_000)
    #expect(longChunks.count > 1)
    #expect(shortChunks.count == 1)
  }

  @Test("every text chunk keeps the links from its own HTML blocks")
  func linksStayWithTheirChunks() {
    let paragraphs = (1...40).map { index in
      #"<p><a href="https://example.com/event/\#(index)">Invented Show \#(index)</a> \#(String(repeating: "detail ", count: 20))</p>"#
    }.joined()
    let chunks = ExtractionEngine.modelChunks(in: paragraphs, limit: 500)
    #expect(chunks.count > 1)
    #expect(chunks.allSatisfy { !$0.links.isEmpty })
    let linkedEvents = chunks.flatMap { $0.links.components(separatedBy: .newlines) }
    #expect(Set(linkedEvents).count == 40)
    for index in 1...40 { #expect(linkedEvents.contains { $0.contains("/event/\(index)") }) }
  }

  @Test("large listing units do not create a chunk containing only overlap")
  func largeListingUnitsAvoidOverlapOnlyChunk() {
    let cards = (1...3).map { index in
      #"<article class="event-card"><h2>Invented Large Listing \#(index)</h2><p>\#(String(repeating: "detail ", count: 285))</p></article>"#
    }.joined()
    let chunks = ExtractionEngine.modelChunks(in: cards, limit: 2_500)
    #expect(chunks.count == 3)
    for index in 1...3 {
      #expect(chunks[index - 1].text.contains("Invented Large Listing \(index)"))
      #expect(!chunks[index - 1].text.contains("Invented Large Listing \(index == 3 ? 1 : index + 1)"))
    }
  }

  @Test("a page part with invalid structured output marks the result incomplete")
  func invalidModelPartMarksIncomplete() async throws {
    let html = (1...2).map { index in
      "<p>Invented listing \(index): " + String(repeating: "detail ", count: 430) + "</p>"
    }.joined()
    let recorder = ModelRequestRecorder()
    let result = try await withDependencies {
      $0.modelClient = StubModelClient { request in
        await recorder.save(request)
        if request.messages.first?.text.contains("Part 1 of 2") == true {
          return ModelResponse(text: #"{"listings":[]}"#)
        }
        return ModelResponse(text: "not JSON")
      }
    } operation: {
      try await ExtractionEngine().extract(.html(html), sourceURL: sourceURL,
        source: .init(id: "invented-invalid-part"))
    }
    let requests = await recorder.requests
    #expect(requests.count == 2)
    #expect(!result.complete)
    #expect(result.warnings.contains("Model output for a page part was not valid structured data; extraction may be incomplete."))
    #expect(!result.warnings.contains("Model output hit the token limit; some listings may be missing."))
  }

  @Test("model rung maps recorded structured output, NYC time and multi-day runs")
  func modelMapping() async throws {
    let output = #"{"listings":[{"title":"The Stand: Jane Doe","performers":["Jane Doe"],"room":"The Stand","startsAt":"2026-12-04T20:00:00Z","opensAt":"2026-12-04T19:00:00","closesAt":"2026-12-04T21:00:00","eventURL":"https://thestandnyc.com/show/jane-doe","ticketURL":"https://tickets.example/jane-doe","onSaleDate":"2026-11-20T10:00:00","status":"listed"},{"title":"Winter Repertory","performers":[],"room":"The Stand","startsAt":"","opensAt":"2026-12-01","closesAt":"2026-12-20","eventURL":"","ticketURL":"","onSaleDate":"","status":"listed"},{"title":"Wrong source","performers":[],"room":"Other room","startsAt":"2026-12-04T20:00:00","opensAt":"","closesAt":"","eventURL":"https://thestandwest.com/show/wrong","ticketURL":"","onSaleDate":"","status":"listed"},{"title":"Wrong subdomain","performers":[],"room":"Other room","startsAt":"2026-12-04T20:00:00","opensAt":"","closesAt":"","eventURL":"https://events.thestandwest.com/show/wrong","ticketURL":"","onSaleDate":"","status":"listed"}]}"#
    let result = try await withDependencies {
      $0.modelClient = StubModelClient.constant(output)
    } operation: {
      try await ExtractionEngine().extract(.html(try fixtureText("the-stand.html")), sourceURL: sourceURL,
        source: .init(id: "the-stand", excludedHosts: ["thestandwest.com"]))
    }
    #expect(result.listings.count == 2)
    #expect(result.listings[0].rung == .model)
    #expect(result.listings[0].stableKey == "the-stand:https://thestandnyc.com/show/jane-doe")
    #expect(result.warnings.contains("Dropped 2 listings on excluded hosts"))
    #expect(startISO(result.listings[0].time) == "2026-12-05T01:00:00Z")
    #expect(result.listings[0].performers == ["Jane Doe"])
    if case let .run(opens, closes) = result.listings[1].time {
      #expect(iso(opens) == "2026-12-01T05:00:00Z")
      #expect(iso(closes) == "2026-12-20T05:00:00Z")
    } else {
      Issue.record("Expected a run with opening and closing dates")
    }
  }

  @Test("the deterministic ladder stops before the model")
  func ladder() async throws {
    let model = StubModelClient.constant(#"{"listings":[]}"#)
    let jsonLD = #"[{"@type":"Event","name":"Example","startDate":"2026-12-04T20:00:00-05:00","url":"https://example.com/event"}]"#
    let result = try await withDependencies { $0.modelClient = model } operation: {
      try await ExtractionEngine().extract(.json(jsonLD), sourceURL: sourceURL,
        source: .init(id: "example"))
    }
    #expect(result.listings.count == 1)
    #expect(result.listings[0].rung == .jsonLD)

    let html = "<script type=\"application/ld+json\">\(jsonLD.dropFirst().dropLast())</script>" + (try fixtureText("bowery-ballroom.html"))
    let adapterResult = try await ExtractionEngine().extract(.html(html), sourceURL: sourceURL,
      source: .init(id: "bowery-ballroom", adapter: .mercuryEast))
    #expect(adapterResult.listings.count == 20)
    #expect(adapterResult.listings.allSatisfy { $0.rung == .adapter })
  }

  @Test("JSON-LD same-day end times and offer arrays map without losing ticket data")
  func sameDayEndAndOfferArray() async throws {
    let event = #"{"@type":"Event","name":"Late Set","startDate":"2026-12-04T20:00:00-05:00","endDate":"2026-12-04T22:00:00-05:00","url":"https://example.com/late-set","offers":[{"availability":"https://schema.org/InStock"},{"url":"https://tickets.example/late-set","validFrom":"2026-11-20T10:00:00-05:00","availability":"https://schema.org/SoldOut"}]}"#
    let result = try await ExtractionEngine().extract(.json("[\(event),\(event)]"), sourceURL: sourceURL,
      source: .init(id: "sample"))
    #expect(result.listings.count == 1)
    #expect(result.listings[0].stableKey == "sample:https://example.com/late-set")
    #expect(result.listings[0].ticketURL?.absoluteString == "https://tickets.example/late-set")
    #expect(result.listings[0].status == .soldOut)
    #expect(result.listings[0].onSaleDate != nil)
    #expect(startISO(result.listings[0].time) == "2026-12-05T01:00:00Z")
  }

  @Test("duplicate adapter and model keys are deduplicated in source namespaces")
  func adapterAndModelDeduplication() async throws {
    let caveat = #"{"records":[{"fields":{"Event":"Same show","google_start_time":"2026-12-04T20:00:00-05:00","MainRecordID":"shared-id"}},{"fields":{"Event":"Same show","google_start_time":"2026-12-04T20:00:00-05:00","MainRecordID":"shared-id"}}]}"#
    let adapterResult = try await ExtractionEngine().extract(.json(caveat), sourceURL: sourceURL,
      source: .init(id: "caveat-source", adapter: .caveatJSON))
    #expect(adapterResult.listings.count == 1)
    #expect(adapterResult.listings[0].stableKey == "caveat-source:shared-id")

    let duplicate = #"{"listings":[{"title":"Same show","performers":[],"room":"Room","startsAt":"2026-12-04T20:00:00","opensAt":"","closesAt":"","eventURL":"https://example.com/same","ticketURL":"","onSaleDate":"","status":"listed"},{"title":"Same show","performers":[],"room":"Room","startsAt":"2026-12-04T20:00:00","opensAt":"","closesAt":"","eventURL":"https://example.com/same","ticketURL":"","onSaleDate":"","status":"listed"}]}"#
    let modelResult = try await withDependencies {
      $0.modelClient = StubModelClient.constant(duplicate)
    } operation: {
      try await ExtractionEngine().extract(.html("<main>Same show</main>"), sourceURL: sourceURL,
        source: .init(id: "model-source"))
    }
    #expect(modelResult.listings.count == 1)
    #expect(modelResult.listings[0].stableKey == "model-source:https://example.com/same")
  }

  @Test("malformed JSON warns and continues to the model")
  func malformedJSONFallsThrough() async throws {
    let output = #"{"listings":[{"title":"Recovered","performers":[],"room":"Room","startsAt":"2026-12-04T20:00:00","opensAt":"","closesAt":"","eventURL":"","ticketURL":"","onSaleDate":"","status":"listed"}]}"#
    let result = try await withDependencies {
      $0.modelClient = StubModelClient.constant(output)
    } operation: {
      try await ExtractionEngine().extract(.json("{ malformed"), sourceURL: sourceURL,
        source: .init(id: "malformed", adapter: .caveatJSON))
    }
    #expect(result.listings.count == 1)
    #expect(result.listings[0].rung == .model)
    #expect(result.warnings.contains("JSON-LD parsing failed; continuing to the next rung."))
  }

  @Test("model preserves date-only performances")
  func modelAcceptsDateOnlyPerformance() async throws {
    let output = #"{"listings":[{"title":"Missing time","performers":[],"room":"Room","startsAt":"2026-12-04","opensAt":"","closesAt":"","eventURL":"","ticketURL":"","onSaleDate":"","status":"listed"}]}"#
    let result = try await withDependencies {
      $0.modelClient = StubModelClient.constant(output)
    } operation: {
      try await ExtractionEngine().extract(.html("<main>Missing time</main>"), sourceURL: sourceURL,
        source: .init(id: "missing-time"))
    }
    let listing = try #require(result.listings.first)
    let date = try #require(ISO8601DateFormatter().date(from: "2026-12-04T05:00:00Z"))
    #expect(listing.time == .day(date))
    #expect(result.warnings.isEmpty)
  }

  @Test func modelReadsMidnightAsDateOnlyAndKeepsShortHours() async throws {
    let output = #"{"listings":[{"title":"Midnight","startsAt":"2026-12-04T00:00:00"},{"title":"Short hour","startsAt":"2026-12-04T7:30:00"}]}"#
    let result = try await withDependencies {
      $0.modelClient = StubModelClient.constant(output)
    } operation: {
      try await ExtractionEngine().extract(.html("<main>Shows</main>"), sourceURL: sourceURL, source: .init(id: "midnight"))
    }
    let midnight = try #require(ISO8601DateFormatter().date(from: "2026-12-04T05:00:00Z"))
    #expect(result.listings.map(\.time) == [.day(midnight), .performance(midnight.addingTimeInterval(7.5 * 3600))])
  }

  @Test func modelDropsClosedNightsAndClockOnlyStarts() async throws {
    let output = #"{"listings":[{"title":"Closed","startsAt":"2026-12-04"},{"title":"Closed for a Private Event","startsAt":"2026-12-05"},{"title":"Closed Captions Live","startsAt":"2026-12-06"},{"title":"Clock only","startsAt":"7:00 PM"}]}"#
    let result = try await withDependencies {
      $0.modelClient = StubModelClient.constant(output)
    } operation: {
      try await ExtractionEngine().extract(.html("<main>Shows</main>"), sourceURL: sourceURL, source: .init(id: "closed"))
    }
    #expect(result.listings.map(\.title) == ["Closed Captions Live"])
    #expect(result.warnings.contains("Dropped 2 closed nights"))
    #expect(result.warnings.contains("Dropped 1 model listings with invalid dates or times"))
  }

  @Test("artist-only model rows keep the artists as their title")
  func modelArtistOnlyTitles() async throws {
    let output = #"{"listings":[{"title":"","performers":["Band A","Band B"],"startsAt":"2026-12-04T20:00:00","eventURL":"https://example.com/a"},{"title":"","performers":[],"startsAt":"2026-12-04T20:00:00"},{"title":"Named Show","performers":["Band C"],"startsAt":"2026-12-04T20:00:00","eventURL":"https://example.com/c"}]}"#
    let result = try await withDependencies {
      $0.modelClient = StubModelClient.constant(output)
    } operation: {
      try await ExtractionEngine().extract(.html("<main>Shows</main>"), sourceURL: sourceURL,
        source: .init(id: "artists"))
    }
    #expect(result.listings.map(\.title) == ["Band A, Band B", "Named Show"])
    #expect(result.listings[0].performers == ["Band A", "Band B"])
    #expect(result.listings[1].performers == ["Band C"])
    #expect(result.warnings.contains("Dropped 1 model listings with no title"))
  }

  @Test("model rows with no title and invalid times have separate counts")
  func modelDropCounts() async throws {
    let output = #"{"listings":[{"title":"","performers":[],"room":"Room","startsAt":"2026-12-04T20:00:00","opensAt":"","closesAt":"","eventURL":"","ticketURL":"","onSaleDate":"","status":"listed"},{"title":"Invalid date","performers":[],"room":"Room","startsAt":"not a date","opensAt":"","closesAt":"","eventURL":"","ticketURL":"","onSaleDate":"","status":"listed"}] }"#
    let result = try await withDependencies {
      $0.modelClient = StubModelClient.constant(output)
    } operation: {
      try await ExtractionEngine().extract(.html("<main>Shows</main>"), sourceURL: sourceURL,
        source: .init(id: "drop-counts"))
    }
    #expect(result.warnings.contains("Dropped 1 model listings with no title"))
    #expect(result.warnings.contains("Dropped 1 model listings with invalid dates or times"))
  }

  @Test("URL identity canonicalizes host, doubled and trailing slashes, and fragments")
  func canonicalURLIdentity() async throws {
    let events = #"[{"@type":"Event","name":"The Stand Show","startDate":"2026-12-04T20:00:00-05:00","url":"https://TheStandNYC.com//shows/show/14184/performer/#tickets"},{"@type":"Event","name":"The Stand Show","startDate":"2026-12-04T20:00:00-05:00","url":"https://thestandnyc.com/shows/show/14184/performer"}]"#
    let result = try await ExtractionEngine().extract(.json(events), sourceURL: sourceURL,
      source: .init(id: "the-stand"))
    #expect(result.listings.count == 1)
    #expect(result.listings[0].stableKey == "the-stand:https://thestandnyc.com/shows/show/14184/performer")
  }

  @Test("model event URLs resolve relative to the page before canonicalization")
  func modelRelativeURLIdentity() async throws {
    let pageURL = URL(string: "https://thestandnyc.com/events")!
    let relative = #"{"listings":[{"title":"The Stand Show","performers":[],"room":"The Stand","startsAt":"2026-12-04T20:00:00","opensAt":"","closesAt":"","eventURL":"/shows/show/14184/performer/","ticketURL":"","onSaleDate":"","status":"listed"}]}"#
    let absolute = #"{"listings":[{"title":"The Stand Show","performers":[],"room":"The Stand","startsAt":"2026-12-04T20:00:00","opensAt":"","closesAt":"","eventURL":"https://thestandnyc.com//shows/show/14184/performer","ticketURL":"","onSaleDate":"","status":"listed"}]}"#
    let relativeResult = try await withDependencies {
      $0.modelClient = StubModelClient.constant(relative)
    } operation: {
      try await ExtractionEngine().extract(.html("<main>The Stand Show</main>"), sourceURL: pageURL,
        source: .init(id: "the-stand"))
    }
    let absoluteResult = try await withDependencies {
      $0.modelClient = StubModelClient.constant(absolute)
    } operation: {
      try await ExtractionEngine().extract(.html("<main>The Stand Show</main>"), sourceURL: pageURL,
        source: .init(id: "the-stand"))
    }
    #expect(relativeResult.listings.first?.stableKey == "the-stand:https://thestandnyc.com/shows/show/14184/performer")
    #expect(relativeResult.listings.first?.stableKey == absoluteResult.listings.first?.stableKey)
  }

  @Test("numeric HTML entities are decoded in adapter titles")
  func numericEntityDecoding() async throws {
    let html = try fixtureText("bowery-ballroom.html")
      .replacingOccurrences(of: ">Liana Flores</a>", with: ">&amp;#8220;Liana&amp;#038; Flores&amp;#8221;</a>")
    let result = try await ExtractionEngine().extract(.html(html), sourceURL: sourceURL,
      source: .init(id: "bowery-ballroom", adapter: .mercuryEast))
    #expect(result.listings.first?.title == "“Liana& Flores”")
  }

  @Test("visible-text hashing ignores whitespace and script changes")
  func stablePageHash() {
    let first = PageDocument.html("<main>Tonight <b>at Caveat</b></main><script>old()</script>")
    let second = PageDocument.html("<main> Tonight\n<b> at Caveat </b> </main><script>new()</script>")
    #expect(ExtractionEngine.pageHash(for: first) == ExtractionEngine.pageHash(for: second))
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["BRIGHT_LIGHTS_LIVE_MODEL_TEST"] == "1"))
  func liveModelAgainstStandFixture() async throws {
    let result = try await withDependencies {
      $0.modelClient = TieredModelClient.live
    } operation: {
      try await ExtractionEngine().extract(.html(try fixtureText("the-stand.html")),
        sourceURL: URL(string: "https://thestandnyc.com/shows")!,
        source: .init(id: "the-stand", excludedHosts: ["thestandwest.com"]))
    }
    print("Live model extracted \(result.listings.count) listings; warnings: \(result.warnings)")
    for listing in result.listings {
      print("- \(listing.title) | \(listing.room ?? "") | \(startISO(listing.time) ?? "run") | \(listing.stableKey)")
    }
    #expect(!result.listings.isEmpty)
  }

  private func fixtureText(_ name: String) throws -> String {
    let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")!
    return try String(contentsOf: url, encoding: .utf8)
  }

  private func startISO(_ time: ExtractedListing.Time?) -> String? {
    guard case let .performance(date) = time else { return nil }
    return iso(date)
  }

  private func iso(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.string(from: date)
  }
}

private actor ModelRequestRecorder {
  private(set) var request: ModelRequest?
  private(set) var requests: [ModelRequest] = []
  func save(_ request: ModelRequest) { self.request = request; requests.append(request) }
}
