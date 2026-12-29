@testable import BrightLightsChecking
import BrightLightsExtraction
import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct EventPageCheckingTests {
  @Dependency(\.defaultDatabase) var database
  private let now = ISO8601DateFormatter().date(from: "2026-12-15T17:00:00Z")!

  @Test("New pages precede changed days and near shows, with a cap")
  func selection() {
    let day = { (value: String) in ISO8601DateFormatter().date(from: value)! }
    let links = [
      link("far", day: day("2027-03-04T05:00:00Z")),
      link("near", day: day("2026-12-17T05:00:00Z")),
      link("changed", day: day("2026-12-18T05:00:00Z")),
      link("new-later", day: day("2027-02-01T05:00:00Z")),
      link("new-sooner", day: day("2026-12-20T05:00:00Z"))
    ]
    let known = [links[0].stableKey(sourceID: "union-hall"): links[0].day,
      links[1].stableKey(sourceID: "union-hall"): links[1].day,
      links[2].stableKey(sourceID: "union-hall"): now]
    let selected = SourceChecker.selectedEventPages(links, knownDays: known, sourceID: "union-hall", now: now, limit: 3)
    #expect(selected.map(\.title) == ["new-sooner", "new-later", "changed"])
    #expect(SourceChecker.selectedEventPages(links, knownDays: known, sourceID: "union-hall", now: now, limit: 9).map(\.title)
      == ["new-sooner", "new-later", "changed", "near"])
  }

  @Test("Unread calendar links retain listings and old keys retain reactions")
  func preservesIdentityAndMissing() async throws {
    let source = try await insertSource()
    let changedKey = "union-hall:https://www.eventbrite.com/e/changed?aff=old"
    let farKey = "union-hall:https://www.eventbrite.com/e/far"
    let absentKey = "union-hall:https://www.eventbrite.com/e/absent"
    let changedID = UUID(); let farID = UUID()
    try await database.write { db in
      for (id, key, date) in [(changedID, changedKey, "2026-12-19T01:00:00Z"),
        (farID, farKey, "2027-03-05T01:00:00Z"), (UUID(), absentKey, "2027-02-04T01:00:00Z")] {
        let row = Listing(id: id, sourceID: source.id, stableKey: key, title: "Old", startsAt: ISO8601DateFormatter().date(from: date)!,
          rung: .adapter, capturedBy: .mac)
        try Listing.insert { Listing.Draft(row) }.execute(db)
      }
      try Reaction.insert { Reaction.Draft(Reaction(id: UUID(), listingID: changedID, kind: .booked)) }.execute(db)
      try Reaction.insert { Reaction.Draft(Reaction(id: UUID(), listingID: farID, kind: .interested)) }.execute(db)
    }
    let html = Self.card("Dec", 16, "new") + Self.card("Dec", 17, "changed") + Self.card("Mar", 4, "far")
    let recorder = EventFetchRecorder()
    let client = Self.client(html: html, stop: "done", items: 3, recorder: recorder)
    let report = try #require(await run(client).first)
    #expect(report.outcome == .succeeded)
    #expect(report.complete)
    #expect(report.pagesRead == 3)
    #expect(report.markedMissing == 1)
    #expect(await recorder.paths() == ["/e/new", "/e/changed"])
    let rows = try await database.read { db in try Listing.fetchAll(db) }
    let reactions = try await database.read { db in try Reaction.fetchAll(db) }
    #expect(rows.first { $0.id == changedID }?.stableKey == changedKey)
    #expect(rows.first { $0.id == changedID }?.title == "changed")
    #expect(rows.first { $0.id == farID }?.status == .listed)
    #expect(rows.first { $0.stableKey == absentKey }?.status == .missing)
    #expect(reactions.first { $0.listingID == changedID }?.kind == .booked)
    #expect(reactions.first { $0.listingID == farID }?.kind == .interested)
  }

  @Test("A plain ATG calendar reads old model rows and preserves run dates and reactions")
  func atgCalendar() async throws {
    let id = UUID()
    let singleID = UUID()
    let start = ISO8601DateFormatter().date(from: "2027-05-07T04:00:00Z")!
    let source = try await database.write { db in
      let household = try Household.ensureDefault(in: db, sharing: { _ in .private })
      let source = Source(id: UUID(), householdID: household.id, registryID: "kings-theatre", name: "Kings Theatre",
        type: "venue", priority: "secondary", area: "Flatbush", mode: .automated, method: "structured_html",
        adapter: "atgWhatsOn", listingURL: "https://us.atgtickets.com/venues/kings-theatre-brooklyn/whats-on/",
        registeredHosts: "[\"us.atgtickets.com\"]", cadence: "weekly")
      try Source.insert { Source.Draft(source) }.execute(db)
      let row = Listing(id: id, sourceID: source.id, stableKey: "kings-theatre:https://us.atgtickets.com/events/run",
        title: "Run", startsAt: start, rung: .model, capturedBy: .browser)
      try Listing.insert { Listing.Draft(row) }.execute(db)
      let single = Listing(id: singleID, sourceID: source.id, stableKey: "kings-theatre:https://us.atgtickets.com/events/single?ref=calendar",
        title: "Single", startsAt: start, rung: .model, capturedBy: .browser)
      try Listing.insert { Listing.Draft(single) }.execute(db)
      try Reaction.insert { Reaction.Draft(Reaction(id: UUID(), listingID: id, kind: .booked)) }.execute(db)
      try Reaction.insert { Reaction.Draft(Reaction(id: UUID(), listingID: singleID, kind: .interested)) }.execute(db)
      return source
    }
    let html = """
      <div data-testid="showCard"><h2>Run</h2><p>Fri, May 7 - Sat, May 8, 2027</p>
      <a href="/events/run/">More info</a></div>
      <div data-testid="showCard"><h2>Single</h2><p>Fri, May 7, 2027</p>
      <a href="/events/single/">More info</a></div>
      """
    let recorder = EventFetchRecorder()
    let client = SourceCheckClient(fetch: { url, rendered in
      if url.path == "/robots.txt" { return FetchedPage(document: "User-agent: *", statusCode: 200, effectiveURL: url) }
      #expect(!rendered)
      await recorder.record(url.path)
      if url.path.contains("whats-on") { return FetchedPage(document: html, statusCode: 200, effectiveURL: url) }
      let name = url.path.contains("single") ? "Single" : "Run"
      let slug = name.lowercased()
      let page = """
        <script type="application/ld+json">{"@type":"Event","name":"\(name)","startDate":"2027-05-07T20:00:00-04:00","url":"https://us.atgtickets.com/events/\(slug)/?ref=calendar"}</script>
        """
      return FetchedPage(document: page, statusCode: 200, effectiveURL: url)
    }, fetchWithScript: { _, _ in throw SourceCheckError.fetchFailed("Unexpected render") }, wait: { _ in })
    let report = try #require(await run(client).first)
    #expect(report.sourceID == source.id)
    #expect(report.complete)
    #expect(await recorder.paths().count == 3)
    let stored = try await database.read { db in
      (try Listing.find(id).fetchOne(db), try Reaction.fetchAll(db))
    }
    let single = try await database.read { db in try Listing.find(singleID).fetchOne(db) }
    #expect(single?.startsAt == start.addingTimeInterval(20 * 3600))
    #expect(single?.rung == .jsonLD)
    #expect(stored.1.first { $0.listingID == singleID }?.kind == .interested)
    #expect(stored.0?.startsAt == start)
    #expect(stored.0?.closesAt == start.addingTimeInterval(86_400))
    #expect(stored.0?.rung == .jsonLD)
    #expect(stored.1.first { $0.listingID == id }?.kind == .booked)
    try await database.write { db in
      try Listing.find(id).update { $0.rung = #bind(ExtractionRung.model) }.execute(db)
    }
    _ = await run(client)
    let promoted = try await database.read { db in try Listing.find(id).fetchOne(db) }
    #expect(promoted?.rung == .jsonLD)
    let browserListing = ExtractedListing(stableKey: "kings-theatre:https://us.atgtickets.com/events/run",
      title: "Run", time: .performance(start.addingTimeInterval(20 * 3600)), rung: .jsonLD)
    try await database.write { db in
      _ = try Listing.reconcile([browserListing], sourceID: source.id, capturedBy: .browser,
        complete: false, now: now, makeID: UUID.init, in: db)
    }
    let shorterRun = ExtractedListing(stableKey: "kings-theatre:https://us.atgtickets.com/events/run",
      title: "Run", time: .run(opens: start.addingTimeInterval(86_400), closes: start.addingTimeInterval(90_000)), rung: .jsonLD)
    let recapture = ExtractedListing(stableKey: "kings-theatre:https://us.atgtickets.com/events/single",
      title: "Single", time: .performance(start.addingTimeInterval(20 * 3600)), rung: .jsonLD)
    try await database.write { db in
      let twin = Listing(id: UUID(), sourceID: source.id, stableKey: recapture.stableKey, title: "Single",
        startsAt: start, rung: .model, capturedBy: .browser)
      try Listing.insert { Listing.Draft(twin) }.execute(db)
      _ = try Listing.reconcile([shorterRun, recapture], sourceID: source.id, capturedBy: .browser,
        complete: false, now: now, makeID: UUID.init, in: db)
    }
    let singles = try await database.read { db in
      try Listing.where { $0.sourceID.eq(source.id) }.fetchAll(db)
    }
    #expect(singles.count == 2)
    #expect(singles.contains { $0.id == singleID && $0.capturedBy == .mac })
    let afterCapture = try await database.read { db in try Listing.find(id).fetchOne(db) }
    #expect(afterCapture?.startsAt == start)
    #expect(afterCapture?.closesAt == start.addingTimeInterval(86_400))
  }

  @Test func browserCanCorrectNonCalendarRun() async throws {
    let source = try await insertSource()
    let start = now.addingTimeInterval(86_400)
    let row = Listing(id: UUID(), sourceID: source.id, stableKey: "union-hall:https://www.eventbrite.com/e/run",
      title: "Run", startsAt: start, closesAt: start.addingTimeInterval(86_400), rung: .jsonLD, capturedBy: .mac)
    try await database.write { db in try Listing.insert { Listing.Draft(row) }.execute(db) }
    let corrected = ExtractedListing(stableKey: row.stableKey, title: "Run", time: .performance(start), rung: .jsonLD)
    try await database.write { db in
      _ = try Listing.reconcile([corrected], sourceID: source.id, capturedBy: .browser,
        complete: false, now: now, makeID: UUID.init, in: db)
    }
    let stored = try await database.read { db in try Listing.find(row.id).fetchOne(db) }
    #expect(stored?.closesAt == nil)
  }

  @Test func changedRunEndIsSelected() {
    let start = ISO8601DateFormatter().date(from: "2027-05-07T04:00:00Z")!
    let link = EventPageLink(url: URL(string: "https://us.atgtickets.com/events/run/")!, day: start, title: "Run",
      lastDay: start.addingTimeInterval(2 * 86_400))
    let key = link.stableKey(sourceID: "kings-theatre")
    let selected = SourceChecker.selectedEventPages([link], knownDays: [key: start],
      knownEnds: [key: start.addingTimeInterval(86_400)], sourceID: "kings-theatre", now: now, limit: 1)
    #expect(selected == [link])
  }

  @Test("An older browser alias never takes a read from the canonical row")
  func canonicalRowWinsOverOlderAlias() async throws {
    let source = try await insertSource()
    let canonicalID = UUID(); let aliasID = UUID()
    let startsAt = ISO8601DateFormatter().date(from: "2026-12-17T01:00:00Z")!
    try await database.write { db in
      let alias = Listing(id: aliasID, sourceID: source.id, stableKey: "union-hall:https://www.eventbrite.com/e/new?aff=calendar",
        title: "Alias", startsAt: startsAt, status: .missing, rung: .model, capturedBy: .browser,
        firstSeenAt: now.addingTimeInterval(-86_400 * 7))
      let canonical = Listing(id: canonicalID, sourceID: source.id, stableKey: "union-hall:https://www.eventbrite.com/e/new",
        title: "Canonical", startsAt: startsAt, rung: .adapter, capturedBy: .mac, firstSeenAt: now.addingTimeInterval(-86_400))
      try Listing.insert { Listing.Draft(alias) }.execute(db)
      try Listing.insert { Listing.Draft(canonical) }.execute(db)
      try Reaction.insert { Reaction.Draft(Reaction(id: UUID(), listingID: canonicalID, kind: .interested)) }.execute(db)
    }
    let recorder = EventFetchRecorder()
    let report = try #require(await run(Self.client(html: Self.card("Dec", 16, "new"), stop: "done", items: 1,
      recorder: recorder)).first)
    #expect(report.outcome == .succeeded)
    #expect(await recorder.paths() == ["/e/new"])
    let rows = try await database.read { db in try Listing.fetchAll(db) }
    #expect(rows.first { $0.id == canonicalID }?.title == "new")
    #expect(rows.first { $0.id == aliasID }?.title == "Alias")
    #expect(rows.first { $0.id == aliasID }?.status == .missing)
  }

  @Test func completeCalendarHoldsBackMassMissing() async throws {
    let source = try await insertSource()
    let start = now.addingTimeInterval(86_400)
    try await database.write { db in
      for index in 0..<46 {
        let row = Listing(id: UUID(), sourceID: source.id, stableKey: "union-hall:old-\(index)",
          title: "Old \(index)", startsAt: start, rung: .adapter, capturedBy: .mac)
        try Listing.insert { Listing.Draft(row) }.execute(db)
      }
    }
    let html = Self.card("Dec", 16, "one") + Self.card("Dec", 17, "two")
    let report = try #require(await run(Self.client(html: html, stop: "done", items: 2, recorder: EventFetchRecorder())).first)
    #expect(report.outcome == .succeeded)
    #expect(report.complete)
    #expect(report.markedMissing == 0)
    #expect(report.heldBack == 46)
    #expect(report.note?.hasPrefix("Found 2 of about 48 known shows; none marked missing") == true)
  }

  @Test func calendarLinkPromotesBrowserRowWithoutReadingItsPage() async throws {
    let source = try await insertSource()
    let start = ISO8601DateFormatter().date(from: "2027-03-04T05:00:00Z")!
    let row = Listing(id: UUID(), sourceID: source.id, stableKey: "union-hall:https://www.eventbrite.com/e/far",
      title: "far", startsAt: start, rung: .model, capturedBy: .browser)
    try await database.write { db in try Listing.insert { Listing.Draft(row) }.execute(db) }
    let recorder = EventFetchRecorder()
    let report = try #require(await run(Self.client(html: Self.card("Mar", 4, "far"), stop: "done",
      items: 1, recorder: recorder)).first)
    #expect(report.complete)
    #expect(await recorder.paths().isEmpty)
    let stored = try await database.read { db in try Listing.find(row.id).fetchOne(db) }
    #expect(stored?.capturedBy == .mac)
  }

  @Test("A capped pass warns and an incomplete calendar never marks missing")
  func cappedAndIncomplete() async throws {
    let source = try await insertSource()
    let absent = Listing(id: UUID(), sourceID: source.id, stableKey: "union-hall:https://www.eventbrite.com/e/absent",
      title: "Absent", startsAt: now.addingTimeInterval(86_400), rung: .adapter, capturedBy: .mac)
    try await database.write { db in try Listing.insert { Listing.Draft(absent) }.execute(db) }
    let html = (0..<31).map { Self.card("Dec", 20, "show-\($0)") }.joined()
      + Self.card("Dec", 20, "outside", host: "untrusted.example")
    let recorder = EventFetchRecorder()
    let report = try #require(await run(Self.client(html: html, stop: "limit", items: 32, recorder: recorder)).first)
    #expect(report.outcome == .succeeded)
    #expect(!report.complete)
    #expect(report.pagesRead == 31)
    #expect(report.note?.contains("1 event pages left for the next pass") == true)
    #expect(report.note?.contains("undeclared hosts") == true)
    #expect(await recorder.paths().count == 30)
    let stored = try await database.read { db in try Listing.find(absent.id).fetchOne(db) }
    #expect(stored?.status == .listed)
  }

  @Test("A challenge fails the check and a missing helper result stays incomplete")
  func helperFailure() async throws {
    _ = try await insertSource()
    let html = Self.card("Dec", 16, "new")
    let challenged = try #require(await run(Self.client(html: html, stop: "challenge", items: 1, recorder: EventFetchRecorder())).first)
    #expect(challenged.outcome == .failed)
    let fallback = try #require(await run(Self.client(html: html, stop: nil, items: 1, recorder: EventFetchRecorder())).first)
    #expect(fallback.outcome == .succeeded)
    #expect(!fallback.complete)
    #expect(fallback.note?.contains("using the rendered page") == true)
  }

  @Test("Calendar checks stop when robots cannot be read")
  func unavailableRobots() async throws {
    _ = try await insertSource()
    let recorder = EventFetchRecorder()
    let client = SourceCheckClient(fetch: { url, _ in
      if url.path == "/robots.txt" { throw SourceCheckError.fetchFailed("robots unavailable") }
      await recorder.record(url.path)
      return FetchedPage(document: "", statusCode: 200, effectiveURL: url)
    }, fetchWithScript: { url, _ in
      await recorder.record(url.path)
      return FetchedPage(document: "", statusCode: 200, effectiveURL: url)
    }, wait: { _ in })
    let report = try #require(await run(client).first)
    #expect(report.outcome == .failed)
    #expect(await recorder.paths().isEmpty)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["BRIGHT_LIGHTS_LIVE_UNION_HALL"] == "1"))
  func liveUnionHall() async throws {
    _ = try await insertSource()
    let report = try #require(await run(.live, at: .now).first)
    let rows = try await database.read { db in try Listing.fetchAll(db) }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let furthest = rows.map(\.startsAt).max()
    let horizon = furthest.flatMap { calendar.dateComponents([.day], from: calendar.startOfDay(for: .now),
      to: calendar.startOfDay(for: $0)).day }
    print("LIVE_UNION_HALL outcome=\(report.outcome.rawValue) note=\(report.note ?? "none") detailPages=\(max(0, report.pagesRead - 1)) furthest=\(furthest?.ISO8601Format() ?? "none") horizonDays=\(horizon.map(String.init) ?? "unknown") listings=\(report.listingCount)")
    #expect(report.outcome == .succeeded)
  }

  private func insertSource() async throws -> Source {
    try await database.write { db in
      let household = try Household.ensureDefault(in: db, sharing: { _ in .private })
      let source = Source(id: UUID(), householdID: household.id, registryID: "union-hall", name: "Union Hall", type: "venue",
        priority: "core", area: "Park Slope", mode: .automated, method: "rendered_scrape", adapter: "spacecraftEvents",
        listingURL: "https://unionhallny.com/calendar", registeredHosts: "[\"unionhallny.com\"]", cadence: "nightly")
      try Source.insert { Source.Draft(source) }.execute(db)
      return source
    }
  }

  private func run(_ client: SourceCheckClient, at date: Date? = nil) async -> [SourceCheckReport] {
    let date = date ?? now
    return await withDependencies {
      $0.sourceCheckClient = client
      $0.date.now = date
    } operation: {
      await SourceChecker().runPass(in: database, checkAll: true, now: date)
    }
  }

  private func link(_ name: String, day: Date) -> EventPageLink {
    .init(url: URL(string: "https://www.eventbrite.com/e/\(name)")!, day: day, title: name)
  }

  private static func card(_ month: String, _ day: Int, _ name: String, host: String = "www.eventbrite.com") -> String {
    """
    <div class="eventColl-item"><span class="eventColl-month">\(month)</span><span class="eventColl-date">\(day)</span>
    <h2 class="eventColl-eventInfo"><a href="https://\(host)/e/\(name)?aff=calendar">\(name)</a></h2></div>
    """
  }

  private static func client(html: String, stop: String?, items: Int, recorder: EventFetchRecorder) -> SourceCheckClient {
    SourceCheckClient(fetch: { url, _ in
      if url.path == "/robots.txt" {
        return FetchedPage(document: "User-agent: *", statusCode: 200, effectiveURL: url)
      }
      await recorder.record(url.path)
      let name = url.lastPathComponent
      let start = name == "changed" ? "2026-12-17T20:00:00-05:00" : "2026-12-16T20:00:00-05:00"
      let page = """
      <script type="application/ld+json">{"@type":"Event","name":"\(name)","startDate":"\(start)","url":"\(url.absoluteString)"}</script>
      """
      return FetchedPage(document: page, statusCode: 200, effectiveURL: url)
    }, fetchWithScript: { url, _ in
      let result = stop.map { #"{"stop":"\#($0)","steps":1,"items":\#(items)}"# }
      return FetchedPage(document: html, statusCode: 200, effectiveURL: url, scriptResult: result)
    }, wait: { _ in })
  }
}

private actor EventFetchRecorder {
  private var recorded: [String] = []
  func record(_ path: String) { recorded.append(path) }
  func paths() -> [String] { recorded }
}
