import Dependencies
import Foundation
import LLMClientKit
import Testing
@testable import BrightLightsExtraction

@Suite struct SharedEventPageTests {
  private let pageURL = URL(string: "https://museum.example/exhibition/invented-show/")!
  private let now = ISO8601DateFormatter().date(from: "2027-01-02T17:00:00Z")!

  private func page(jsonLD: String = "", body: String = "<main><h1>Invented Show</h1></main>") -> String {
    "<html><head>\(jsonLD.isEmpty ? "" : "<script type=\"application/ld+json\">\(jsonLD)</script>")</head><body>\(body)</body></html>"
  }

  private func read(_ html: String, model: StubModelClient = StubModelClient { _ in
    Issue.record("unexpected model call")
    return ModelResponse(text: #"{"events":[]}"#)
  }) async throws -> SharedEventReading {
    try await withDependencies { $0.modelClient = model } operation: {
      try await ExtractionEngine().readEventPage(html: html, url: pageURL, now: now)
    }
  }

  private func nyDate(_ value: String) -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "America/New_York")
    formatter.dateFormat = value.contains("T") ? "yyyy-MM-dd'T'HH:mm" : "yyyy-MM-dd"
    return formatter.date(from: value)!
  }

  @Test("JSON-LD gives the title, venue, ticket link and a dated run without a model call")
  func jsonLDWithVenue() async throws {
    let html = page(jsonLD: """
      {"@type":"ExhibitionEvent","name":"Invented Show","url":"https://museum.example/exhibition/invented-show",
       "startDate":"2027-02-01","endDate":"2027-05-01",
       "location":{"@type":"Place","name":"Invented Museum"},
       "offers":{"url":"/tickets/invented"}}
      """)
    let reading = try await read(html)
    #expect(reading.rung == .jsonLD)
    #expect(reading.candidates == [SharedEventCandidate(
      title: "Invented Show", venueName: "Invented Museum",
      ticketURL: URL(string: "https://museum.example/tickets/invented"),
      dates: .run(opens: nyDate("2027-02-01"), closes: nyDate("2027-05-01")))])
  }

  @Test("a single JSON-LD date reports whether it has a clock time")
  func singleDates() async throws {
    let timed = page(jsonLD: #"{"@type":"Event","name":"Night","startDate":"2027-02-01T19:30:00"}"#)
    let untimed = page(jsonLD: #"{"@type":"Event","name":"Day","startDate":"2027-02-01"}"#)
    #expect(try await read(timed).candidates.first?.dates == .single(nyDate("2027-02-01T19:30"), hasTime: true))
    #expect(try await read(untimed).candidates.first?.dates == .single(nyDate("2027-02-01"), hasTime: false))
  }

  @Test("the page's own event comes ahead of a related one")
  func ownEventFirst() async throws {
    let html = page(jsonLD: """
      [{"@type":"Event","name":"Related Show","url":"https://museum.example/exhibition/other/","startDate":"2027-03-01"},
       {"@type":"Event","name":"Invented Show","url":"https://MUSEUM.example/exhibition/invented-show?utm_source=x","startDate":"2027-02-01"}]
      """)
    let reading = try await read(html)
    #expect(reading.candidates.map(\.title) == ["Invented Show", "Related Show"])
  }

  @Test("no JSON-LD goes to the model, once, with New York today")
  func modelRung() async throws {
    let recorder = Recorder()
    let output = #"{"events":[{"title":"Invented Show","venue":"Invented Museum","startsAt":"2027-02-01T19:00:00","opensAt":"","closesAt":"","ticketURL":"https://museum.example/buy"}]}"#
    let reading = try await read(page(), model: StubModelClient { request in
      await recorder.save(request)
      return ModelResponse(text: output)
    })
    #expect(await recorder.requests.count == 1)
    #expect(await recorder.requests.first?.messages.first?.text.hasPrefix("Today is 2027-01-02 in New York.") == true)
    #expect(reading.rung == .model)
    #expect(reading.candidates == [SharedEventCandidate(
      title: "Invented Show", venueName: "Invented Museum", ticketURL: URL(string: "https://museum.example/buy"),
      dates: .single(nyDate("2027-02-01T19:00"), hasTime: true))])
  }

  @Test("\"Through March 14\" gives closes only")
  func closesOnly() async throws {
    let output = #"{"events":[{"title":"Invented Show","venue":"","startsAt":"","opensAt":"","closesAt":"2027-03-14","ticketURL":""}]}"#
    let reading = try await read(page(body: "<p>Through March 14</p>"), model: .constant(output))
    #expect(reading.candidates.first?.dates == .closesOnly(nyDate("2027-03-14")))
    #expect(reading.candidates.first?.venueName == nil)
  }

  @Test("a bad date leaves the title and venue")
  func badDate() async throws {
    let output = #"{"events":[{"title":"Invented Show","venue":"Invented Museum","startsAt":"7:00 PM","opensAt":"","closesAt":"","ticketURL":""}]}"#
    let fromModel = try await read(page(), model: .constant(output))
    #expect(fromModel.candidates == [SharedEventCandidate(title: "Invented Show", venueName: "Invented Museum", dates: .unknown)])

    let html = page(jsonLD: #"{"@type":"Event","name":"Invented Show","startDate":"soon","location":{"name":"Invented Museum"}}"#)
    let fromJSONLD = try await read(html, model: .constant(#"{"events":[]}"#))
    #expect(fromJSONLD.candidates == [SharedEventCandidate(title: "Invented Show", venueName: "Invented Museum", dates: .unknown)])
  }

  @Test("a long page is one model call over the first 30,000 characters")
  func longPage() async throws {
    let recorder = Recorder()
    let body = "<main>" + (1...3000).map { "<p>Paragraph number \($0) of the invented page.</p>" }.joined() + "</main>"
    _ = try await read(page(body: body), model: StubModelClient { request in
      await recorder.save(request)
      return ModelResponse(text: #"{"events":[]}"#)
    })
    let requests = await recorder.requests
    #expect(requests.count == 1)
    let text = try #require(requests.first?.messages.first?.text)
    let visible = try #require(text.components(separatedBy: "Visible page text:\n").last?.components(separatedBy: "\n\nPage links:").first)
    #expect(visible.count == 30_000)
  }

  @Test("JSON-LD with no usable title falls through to the model")
  func unusableJSONLD() async throws {
    let html = page(jsonLD: #"{"@type":"Event","startDate":"2027-02-01"}"#)
    let output = #"{"events":[{"title":"Invented Show","venue":"","startsAt":"2027-02-01","opensAt":"","closesAt":"","ticketURL":""}]}"#
    let reading = try await read(html, model: .constant(output))
    #expect(reading.rung == .model)
    #expect(reading.candidates.count == 1)
  }

  @Test("a query that identifies the event keeps the page's own event first; overnight is one performance; inverted runs are unknown")
  func queryOvernightInverted() async throws {
    let pageURL = URL(string: "https://museum.example/show?id=2")!
    let html = page(jsonLD: """
      [{"@type":"Event","name":"One","url":"https://museum.example/show?id=1"},
       {"@type":"Event","name":"Two","url":"https://museum.example/show?id=2&utm_source=x",
        "startDate":"2027-02-01T23:00:00","endDate":"2027-02-02T01:00:00"}]
      """)
    let reading = try await withDependencies { $0.modelClient = StubModelClient.constant("") } operation: {
      try await ExtractionEngine().readEventPage(html: html, url: pageURL, now: now)
    }
    #expect(reading.candidates.map(\.title) == ["Two", "One"])
    #expect(reading.candidates.first?.dates == .single(nyDate("2027-02-01T23:00"), hasTime: true))
    let inverted = #"{"events":[{"title":"T","venue":"V","startsAt":"","opensAt":"2027-05-01","closesAt":"2027-02-01","ticketURL":""}]}"#
    #expect(try await read(page(), model: .constant(inverted)).candidates == [SharedEventCandidate(title: "T", venueName: "V")])
  }

  @Test("JSON-LD about only a related page falls to the model; script type with spaces is read")
  func relatedOnlyAndSpacedType() async throws {
    let related = page(jsonLD: #"{"@type":"Event","name":"Related","url":"https://museum.example/other/"}"#)
    let output = #"{"events":[{"title":"Main","venue":"","startsAt":"2027-02-01","opensAt":"","closesAt":"","ticketURL":""}]}"#
    #expect(try await read(related, model: .constant(output)).candidates.map(\.title) == ["Main"])
    let spaced = #"<script type = "application/ld+json">{"@type":"Event","name":"Spaced","startDate":"2027-02-01"}</script>"#
    #expect(try await read(spaced).candidates.map(\.title) == ["Spaced"])
  }

  @Test("undated JSON-LD asks the model for the date, and survives a model that can't be reached")
  func undatedJSONLD() async throws {
    let html = page(jsonLD: #"{"@type":"Event","name":"Invented Show"}"#)
    let output = #"{"events":[{"title":"Invented Show","venue":"","startsAt":"2027-02-01","opensAt":"","closesAt":"","ticketURL":""}]}"#
    let dated = try await read(html, model: .constant(output))
    #expect(dated.rung == .model)
    #expect(dated.candidates.first?.dates == .single(nyDate("2027-02-01"), hasTime: false))
    let offline = try await read(html, model: StubModelClient { _ in throw URLError(.notConnectedToInternet) })
    #expect(offline.rung == .jsonLD)
    #expect(offline.candidates == [SharedEventCandidate(title: "Invented Show")])
  }

  @Test("commented-out and noscript text never reaches the model")
  func hiddenText() async throws {
    let recorder = Recorder()
    let body = "<main><!-- <p>Old dates: May 3</p> --><noscript><p>Enable scripts</p></noscript><p>Invented Show</p></main>"
    _ = try await read(page(body: body), model: StubModelClient { request in
      await recorder.save(request)
      return ModelResponse(text: #"{"events":[]}"#)
    })
    let text = try #require(await recorder.requests.first?.messages.first?.text)
    #expect(!text.contains("Old dates"))
    #expect(!text.contains("Enable scripts"))
    #expect(text.contains("Invented Show"))
  }

  @Test("a saved page's address comes from its canonical or Open Graph tag, in either attribute order")
  func savedPageAddress() {
    let address = "https://museum.example/show"
    for tag in [
      #"<link rel="canonical" href="https://museum.example/show">"#,
      #"<link href='https://museum.example/show' rel='canonical'>"#,
      #"<meta content="https://museum.example/show" property="og:url">"#,
    ] { #expect(Self.savedAddress(in: tag) == address) }
    #expect(Self.savedAddress(in: #"<link rel="icon" href="/x.png">"#) == nil)
  }

  private static func savedAddress(in html: String) -> String? {
    for (marker, attribute) in [(#"rel=["']canonical["']"#, "href"), (#"property=["']og:url["']"#, "content")] {
      guard let tag = html.range(of: "(?is)<(link|meta)\\b[^>]*\(marker)[^>]*>", options: .regularExpression)
        .map({ String(html[$0]) }),
        let value = tag.range(of: "(?i)\\s\(attribute)=[\"'][^\"']+", options: .regularExpression)
      else { continue }
      return String(tag[value].drop { $0 != "=" }.dropFirst(2))
    }
    return nil
  }

  /// Reads every `.html` file in the folder named by `BRIGHT_LIGHTS_SHARED_PAGES` with the live model, using the key in
  /// `ANTHROPIC_API_KEY`. Neither the pages nor the key are committed. Each page's URL is its `.url` sibling's text, else its
  /// canonical or Open Graph address, else `https://shared.invalid/<name>`.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["BRIGHT_LIGHTS_SHARED_PAGES"] != nil))
  func probeSharedPages() async throws {
    let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BRIGHT_LIGHTS_SHARED_PAGES"]))
    let key = try #require(ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], "Set ANTHROPIC_API_KEY.")
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "html" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    #expect(!files.isEmpty)
    for file in files {
      let html = try String(contentsOf: file, encoding: .utf8)
      let name = file.deletingPathExtension().lastPathComponent
      let urlText = (try? String(contentsOf: file.deletingPathExtension().appendingPathExtension("url"), encoding: .utf8))?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let canonical = Self.savedAddress(in: html)
      let url = (urlText ?? canonical).flatMap(URL.init(string:)) ?? URL(string: "https://shared.invalid/\(name)")!
      let reading = try await withDependencies {
        $0.modelClient = AnthropicModelClient(apiKey: key)
      } operation: {
        try await ExtractionEngine().readEventPage(html: html, url: url)
      }
      print("== \(file.lastPathComponent) — rung: \(reading.rung.rawValue); warnings: \(reading.warnings)")
      for candidate in reading.candidates {
        print("- \(candidate.title) | \(candidate.venueName ?? "(no venue)") | \(candidate.dates) | \(candidate.ticketURL?.absoluteString ?? "")")
      }
    }
  }
}

private actor Recorder {
  private(set) var requests: [ModelRequest] = []
  func save(_ request: ModelRequest) { requests.append(request) }
}
