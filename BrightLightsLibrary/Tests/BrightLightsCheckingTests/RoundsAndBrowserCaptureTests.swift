@testable import BrightLightsChecking
import BrightLightsExtraction
import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import LLMClientKit
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct RoundsAndBrowserCaptureTests {
  @Dependency(\.defaultDatabase) var database

  @Test func calendarReadByMacNeedsNoKeyAndLeavesSourceUntouched() async throws {
    let householdID = try await database.write { try Household.ensureDefault(in: $0, sharing: { _ in .private }).id }
    let priorCheck = Date(timeIntervalSince1970: 1_899_000_000)
    let source = Source(id: UUID(), householdID: householdID, registryID: "invented-calendar", name: "Invented Hall",
      type: "venue", priority: "core", area: "NYC", mode: .automated, method: "rendered_scrape",
      adapter: "spacecraftEvents", listingURL: "https://hall.example/calendar",
      registeredHosts: "[\"hall.example\"]", cadence: "weekly", lastCheckedAt: priorCheck,
      lastCheckOutcome: .failed, consecutiveFailures: 3, lastCheckNote: "prior failure")
    try await database.write { db in try Source.insert { Source.Draft(source) }.execute(db) }
    let html = """
      <div class="eventColl-item"><span class="eventColl-month">Mar</span><span class="eventColl-date">4</span>
      <h2 class="eventColl-eventInfo"><a href="https://tickets.example/e/show">Invented Show</a></h2></div>
      """
    let calls = CaptureModelCallCounter()
    let report = try await withDependencies {
      $0.apiKeyStore = APIKeyStore(read: { _ in nil }, write: { _, _ in })
      $0.modelClient = StubModelClient { _ in
        await calls.increment()
        return ModelResponse(text: #"{"listings":[]}"#)
      }
    } operation: {
      try await BrowserCapture().capture(source: source, pageURL: URL(string: source.listingURL)!,
        html: html, in: database, now: Date(timeIntervalSince1970: 1_900_000_000))
    }
    #expect(report.readByMac)
    #expect(report.listings.isEmpty)
    #expect(report.modelCalls == 0)
    #expect(report.rowsWritten == 0)
    #expect(await calls.count() == 0)
    let stored = try await database.read { db in
      (try Source.find(source.id).fetchOne(db), try Listing.where { $0.sourceID.eq(source.id) }.fetchAll(db))
    }
    #expect(stored.0?.lastCheckedAt == priorCheck)
    #expect(stored.0?.lastCheckOutcome == .failed)
    #expect(stored.0?.consecutiveFailures == 3)
    #expect(stored.0?.lastCheckNote == "prior failure")
    #expect(stored.1.isEmpty)
  }

  @Test func browserCaptureJoinsHashAndLinkedEventOnOnePage() async throws {
    let householdID = try await database.write { try Household.ensureDefault(in: $0, sharing: { _ in .private }).id }
    let source = Source(id: UUID(), householdID: householdID, registryID: "invented-twins", name: "Invented Hall",
      type: "venue", priority: "", area: "", mode: .manual, method: "browser",
      listingURL: "https://hall.example/calendar", registeredHosts: "[]", cadence: "weekly")
    try await database.write { db in try Source.insert { Source.Draft(source) }.execute(db) }
    let html = """
      <script type="application/ld+json">
      [{"@type":"Event","name":"Invented Show","startDate":"2027-02-04T19:00:00-05:00","url":"https://hall.example/show"},
       {"@type":"Event","name":"Invented Show","startDate":"2027-02-04T19:00:00-05:00"}]
      </script>
      """
    let report = try await BrowserCapture().capture(source: source, pageURL: URL(string: source.listingURL)!,
      html: html, in: database, now: Date(timeIntervalSince1970: 1_800_000_000))
    #expect(report.newListings == 1)
    let rows = try await database.read { db in try Listing.where { $0.sourceID.eq(source.id) }.fetchAll(db) }
    #expect(rows.count == 1)
  }

  @Test func browserRecaptureFoldsStoredTwinAndKeepsReaction() async throws {
    let householdID = try await database.write { try Household.ensureDefault(in: $0, sharing: { _ in .private }).id }
    let source = Source(id: UUID(), householdID: householdID, registryID: "invented-recapture", name: "Invented Hall",
      type: "venue", priority: "", area: "", mode: .manual, method: "browser",
      listingURL: "https://hall.example/calendar", registeredHosts: "[]", cadence: "weekly")
    try await database.write { db in try Source.insert { Source.Draft(source) }.execute(db) }
    let pageURL = URL(string: source.listingURL)!
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func page(_ events: String) -> String { "<script type=\"application/ld+json\">[\(events)]</script>" }
    let hash = #"{"@type":"Event","name":"Invented Show","startDate":"2027-02-04T19:00:00-05:00"}"#
    let linked = #"{"@type":"Event","name":"Invented Show","startDate":"2027-02-04T19:00:00-05:00","url":"https://hall.example/show"}"#
    let capture = BrowserCapture()
    let first = try await capture.capture(source: source, pageURL: pageURL, html: page(hash), in: database, now: now)
    #expect(first.newListings == 1)
    let hashRow = try await database.read { db in try #require(try Listing.where { $0.sourceID.eq(source.id) }.fetchOne(db)) }
    let keyed = Listing(id: UUID(), sourceID: source.id, stableKey: source.registryID + ":https://hall.example/show",
      title: hashRow.title, startsAt: hashRow.startsAt, rung: .jsonLD, capturedBy: .browser)
    let reaction = Reaction(id: UUID(), listingID: hashRow.id, kind: .booked, updatedAt: now)
    try await database.write { db in
      try Listing.insert { Listing.Draft(keyed) }.execute(db)
      try Reaction.insert { Reaction.Draft(reaction) }.execute(db)
    }
    _ = try await capture.capture(source: source, pageURL: pageURL, html: page(linked), in: database, now: now, refreshCompleted: true)
    let stored = try await database.read { db in
      (try Listing.where { $0.sourceID.eq(source.id) }.fetchAll(db), try Reaction.find(reaction.id).fetchOne(db))
    }
    #expect(stored.0.count == 1)
    #expect(stored.1?.listingID == keyed.id)
  }

  @Test func browserCaptureKeepsAmbiguousAndDistinctLinks() async throws {
    let householdID = try await database.write { try Household.ensureDefault(in: $0, sharing: { _ in .private }).id }
    let source = Source(id: UUID(), householdID: householdID, registryID: "invented-ambiguous", name: "Invented Hall",
      type: "venue", priority: "", area: "", mode: .manual, method: "browser",
      listingURL: "https://hall.example/calendar", registeredHosts: "[]", cadence: "weekly")
    try await database.write { db in try Source.insert { Source.Draft(source) }.execute(db) }
    let html = """
      <script type="application/ld+json">
      [{"@type":"Event","name":"Show","startDate":"2027-02-04T19:00:00-05:00","url":"https://hall.example/a"},
       {"@type":"Event","name":"Show","startDate":"2027-02-04T19:00:00-05:00","url":"https://hall.example/b"},
       {"@type":"Event","name":"Show","startDate":"2027-02-04T19:00:00-05:00"}]
      </script>
      """
    let report = try await BrowserCapture().capture(source: source, pageURL: URL(string: source.listingURL)!,
      html: html, in: database, now: Date(timeIntervalSince1970: 1_800_000_000))
    #expect(report.newListings == 3)
  }

  @Test func atgCalendarIsReadByMac() async throws {
    let householdID = try await database.write { try Household.ensureDefault(in: $0, sharing: { _ in .private }).id }
    let source = Source(id: UUID(), householdID: householdID, registryID: "kings-theatre", name: "Kings Theatre",
      type: "venue", priority: "secondary", area: "Flatbush", mode: .automated, method: "structured_html",
      adapter: "atgWhatsOn", listingURL: "https://us.atgtickets.com/venues/kings-theatre-brooklyn/whats-on/",
      registeredHosts: "[\"us.atgtickets.com\"]", cadence: "weekly")
    try await database.write { db in try Source.insert { Source.Draft(source) }.execute(db) }
    let html = """
      <div data-testid="showCard"><h2>Example</h2><p>Fri, Feb 19, 2027</p>
      <a href="/events/example/">More info</a></div>
      """
    let report = try await BrowserCapture().capture(source: source, pageURL: URL(string: source.listingURL)!,
      html: html, in: database, now: Date(timeIntervalSince1970: 1_800_000_000))
    #expect(report.readByMac)
    #expect(report.rowsWritten == 0)
    #expect(report.modelCalls == 0)
  }

  @Test func roundsSortEqualDueDatesByFiledName() {
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    let sources = ["Gage & Tollner", "The Four Horsemen", "Eataly"].map { source($0, mode: .manual) }
    #expect(RoundsProjection(sources: sources, stays: [], now: now).due.map(\.name)
      == ["Eataly", "The Four Horsemen", "Gage & Tollner"])
  }

  @Test func roundsOrderNeverCheckedOverdueAndUpToDateSources() {
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    let never = source("Never", mode: .manual)
    let overdue = source("Overdue", mode: .manual, lastCheckedAt: now.addingTimeInterval(-20 * 24 * 60 * 60))
    let recent = source("Recent", mode: .manual, lastCheckedAt: now.addingTimeInterval(-60))
    var failing = source("Failing", mode: .automated)
    failing.consecutiveFailures = 4
    let result = RoundsProjection(sources: [recent, overdue, never, failing], stays: [], now: now)
    #expect(result.due.map(\.name) == ["Never", "Overdue"])
    #expect(result.notReadingAutomatically.map(\.name) == ["Failing"])
    #expect(result.upToDate.map(\.name) == ["Recent"])
    #expect(result.badgeCount == 3)
  }

  @Test func onlyDueManualSourcesAreMarkedWhenLeft() {
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    let due = source("Due", mode: .manual)
    let recent = source("Recent", mode: .manual, lastCheckedAt: now)
    var failing = source("Failing", mode: .automated)
    failing.consecutiveFailures = Source.manualLookFailureThreshold
    let round = RoundsProjection(sources: [due, recent, failing], stays: [], now: now)
    #expect(round.marksWhenLeft(due))
    #expect(!round.marksWhenLeft(recent))
    #expect(!round.marksWhenLeft(failing))
  }

  @Test func nextWalksDueSourcesOnceThenChecksFailedSources() {
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    let first = source("Alpha", mode: .manual)
    let second = source("Beta", mode: .manual)
    let third = source("Gamma", mode: .manual)
    var failed = source("Failed", mode: .automated)
    failed.consecutiveFailures = Source.manualLookFailureThreshold
    let round = RoundsProjection(sources: [third, failed, second, first], stays: [], now: now)
    var opened: Set<Source.ID> = []
    #expect(round.next(after: nil, opened: opened)?.id == first.id)
    opened.insert(first.id)
    #expect(round.next(after: first.id, opened: opened)?.id == second.id)
    opened.insert(second.id)
    #expect(round.next(after: second.id, opened: opened)?.id == third.id)
    opened.insert(third.id)
    #expect(round.next(after: third.id, opened: opened)?.id == failed.id)
    opened.insert(failed.id)
    #expect(round.next(after: failed.id, opened: opened) == nil)
  }

  @Test func nextSkipsSourcesOpenedFromTheListAndSourcesCheckedMidRound() {
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    let first = source("Alpha", mode: .manual)
    let second = source("Beta", mode: .manual)
    let third = source("Gamma", mode: .manual)
    let checked = source("Beta", mode: .manual, lastCheckedAt: now)
    let round = RoundsProjection(sources: [first, second, third], stays: [], now: now)
    #expect(round.next(after: first.id, opened: [first.id, second.id])?.id == third.id)
    let updated = RoundsProjection(sources: [first, checked, third], stays: [], now: now)
    #expect(updated.next(after: first.id, opened: [first.id])?.id == third.id)
    #expect(updated.next(after: third.id, opened: [first.id, third.id]) == nil)
    #expect(RoundsProjection(sources: [], stays: [], now: now).next(after: nil, opened: []) == nil)
  }

  @Test func manualWeeklySourcesUseNightlyCadenceDuringStay() {
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    let checked = now.addingTimeInterval(-24 * 60 * 60)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let arrival = calendar.startOfDay(for: now)
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: arrival, departure: .open)
    let manual = source("Manual", mode: .manual, cadence: "weekly", lastCheckedAt: checked)
    #expect(RoundsProjection(sources: [manual], stays: [], now: now).due.isEmpty)
    #expect(RoundsProjection(sources: [manual], stays: [stay], now: now).due.count == 1)
  }

  @Test func pageMatchingUsesHostCurrentSourceThenListingPrefix() {
    let first = source("A", mode: .manual, listingURL: "https://www.example.com/a", hosts: "[\"www.example.com\"]")
    let second = source("B", mode: .manual, listingURL: "https://example.com/b", hosts: "[\"example.com\"]")
    let page = URL(string: "https://www.example.com/b/show?utm_source=x")!
    #expect(SourcePageMatcher.source(for: page, among: [first, second])?.id == second.id)
    #expect(SourcePageMatcher.source(for: page, among: [first, second], currentSource: first)?.id == first.id)
    #expect(SourcePageMatcher.source(for: URL(string: "https://elsewhere.test/events")!, among: [first, second]) == nil)
  }

  @Test func pageCandidatesIncludeEveryActiveSourceOnASharedHost() {
    let bowery = source("Bowery Ballroom", mode: .manual, listingURL: "https://mercuryeastpresents.com/bowery-ballroom/",
      hosts: "[\"mercuryeastpresents.com\"]")
    let mercury = source("Mercury Lounge", mode: .manual, listingURL: "https://mercuryeastpresents.com/mercury-lounge/",
      hosts: "[\"mercuryeastpresents.com\"]")
    var retired = source("Retired", mode: .manual, listingURL: "https://mercuryeastpresents.com/retired/",
      hosts: "[\"mercuryeastpresents.com\"]")
    retired.retiredAt = .now
    let page = URL(string: "https://mercuryeastpresents.com/calendar/real-monthly-page")!
    #expect(SourcePageMatcher.candidates(for: page, among: [bowery, mercury, retired]).map(\.id) == [bowery.id, mercury.id])
  }

  @Test func listingPageIgnoresTrailingSlashQueryAndFragment() {
    let venue = source("Venue", mode: .manual, listingURL: "https://example.com/events/", hosts: "[\"example.com\"]")
    #expect(SourcePageMatcher.isListingPage(URL(string: "https://www.example.com/events?month=2#top")!, for: venue))
    #expect(!SourcePageMatcher.isListingPage(URL(string: "https://example.com/events/artist")!, for: venue))
  }

  @Test func listingMatchAndTieBreakUseAnAppSetStartPage() {
    let source = Source(
      id: UUID(), householdID: UUID(), registryID: "test", name: "Test", type: "venue",
      priority: "core", area: "NYC", mode: .manual, method: "manual",
      listingURL: "https://example.com/home", startPageURL: "https://example.com/events/calendar",
      registeredHosts: "[\"example.com\"]", cadence: "weekly"
    )
    #expect(SourcePageMatcher.isListingPage(URL(string: "https://example.com/events/calendar?month=2")!, for: source))
    #expect(!SourcePageMatcher.isListingPage(URL(string: source.listingURL)!, for: source))
    let other = Source(
      id: UUID(), householdID: source.householdID, registryID: "other", name: "A Other", type: "venue",
      priority: "core", area: "NYC", mode: .manual, method: "manual",
      listingURL: "https://example.com/events/archive", registeredHosts: source.registeredHosts, cadence: "weekly"
    )
    #expect(SourcePageMatcher.source(
      for: URL(string: "https://example.com/events/calendar/tonight")!, among: [other, source]
    )?.id == source.id)
    #expect(SourcePageMatcher.canUseAsStartPage(URL(string: "https://sub.example.com/events")!, for: source))
    #expect(!SourcePageMatcher.canUseAsStartPage(URL(string: "https://other.test/events")!, for: source))
  }

  @Test func browserCaptureWritesBrowserRowsAndRecordsOnlyNonemptyListingPage() async throws {
    let fixtureURL = try #require(Bundle.module.url(forResource: "bowery-ballroom", withExtension: "html", subdirectory: "Fixtures"))
    let html = try String(contentsOf: fixtureURL, encoding: .utf8)
    let householdID = try await database.write { try Household.ensureDefault(in: $0, sharing: { _ in .private }).id }
    let venue = Source(id: UUID(), householdID: householdID, registryID: "bowery-ballroom", name: "Bowery Ballroom",
      type: "venue", priority: "core", area: "NYC", mode: .manual, method: "structured_html",
      adapter: "mercuryEast", adapterVenue: "Bowery Ballroom", listingURL: "https://mercuryeastpresents.com/bowery-ballroom/",
      registeredHosts: "[\"mercuryeastpresents.com\"]", cadence: "weekly")
    let absent = Listing(id: UUID(), sourceID: venue.id, stableKey: "not-on-page", title: "Still listed",
      startsAt: Date(timeIntervalSince1970: 2_100_000_000), rung: .adapter, capturedBy: .mac)
    try await database.write { db in try Source.insert { Source.Draft(venue) }.execute(db) }
    try await database.write { db in try Listing.insert { Listing.Draft(absent) }.execute(db) }
    let time = Date(timeIntervalSince1970: 1_900_000_000)
    let engine = BrowserCapture()
    let report = try await withDependencies {
      $0.apiKeyStore = APIKeyStore(read: { _ in nil }, write: { _, _ in })
      $0.modelClient = StubModelClient.constant(#"{"listings":[]}"#)
    } operation: {
      try await engine.capture(source: venue,
        pageURL: URL(string: "https://mercuryeastpresents.com/bowery-ballroom/?view=all")!, html: html,
        in: database, now: time)
    }
    #expect(!report.listings.isEmpty)
    #expect(report.newListings == report.listings.count)
    #expect(try await database.read { db in
      try Listing.where { $0.sourceID.eq(venue.id) }.fetchAll(db).filter { $0.id != absent.id }
        .allSatisfy { $0.capturedBy == .browser }
    })
    let updated = try await database.read { try Source.find(venue.id).fetchOne($0) }
    #expect(updated?.lastCheckedAt == time)
    #expect(updated?.lastCheckNote?.hasPrefix("Captured in the browser") == true)
    #expect(updated?.lastContentHash == nil)
    #expect(try await database.read { try Listing.find(absent.id).fetchOne($0)?.status == .listed })

    let repeatReport = try await engine.capture(source: venue,
      pageURL: URL(string: "https://mercuryeastpresents.com/bowery-ballroom/?view=all")!, html: html,
      in: database, now: time.addingTimeInterval(10))
    #expect(repeatReport.rowsWritten == 0)
    #expect(repeatReport.newListings == 0)

    try await database.write { db in
      try Listing.where { $0.sourceID.eq(venue.id) }.update { $0.capturedBy = #bind(ListingCaptureSource.mac) }.execute(db)
    }
    let macOverlap = try await engine.capture(source: venue,
      pageURL: URL(string: "https://mercuryeastpresents.com/bowery-ballroom/?mac-copy=1")!, html: html,
      in: database, now: time.addingTimeInterval(20))
    #expect(macOverlap.rowsWritten == 0)
    #expect(macOverlap.newListings == 0)
  }

  @Test func browserCaptureOnAnotherPageAndWithNoListingsDoesNotRecordACheck() async throws {
    let fixtureURL = try #require(Bundle.module.url(forResource: "bowery-ballroom", withExtension: "html", subdirectory: "Fixtures"))
    let html = try String(contentsOf: fixtureURL, encoding: .utf8)
    let householdID = try await database.write { try Household.ensureDefault(in: $0, sharing: { _ in .private }).id }
    let priorCheck = Date(timeIntervalSince1970: 1_899_000_000)
    let venue = Source(id: UUID(), householdID: householdID, registryID: "bowery-other-page", name: "Bowery Ballroom",
      type: "venue", priority: "core", area: "NYC", mode: .automated, method: "structured_html",
      adapter: "mercuryEast", adapterVenue: "Bowery Ballroom", listingURL: "https://mercuryeastpresents.com/bowery-ballroom/",
      registeredHosts: "[\"mercuryeastpresents.com\"]", cadence: "weekly", lastCheckedAt: priorCheck,
      lastCheckOutcome: .failed, consecutiveFailures: 3, lastCheckNote: "challenge")
    try await database.write { db in try Source.insert { Source.Draft(venue) }.execute(db) }
    let engine = BrowserCapture()
    let result = try await withDependencies {
      $0.apiKeyStore = APIKeyStore(read: { _ in "test-key" }, write: { _, _ in })
      $0.modelClient = StubModelClient.constant(#"{"listings":[]}"#)
    } operation: {
      let otherPage = try await engine.capture(source: venue,
        pageURL: URL(string: "https://mercuryeastpresents.com/artist/liana-flores")!, html: html, in: database)
      let emptyPage = try await engine.capture(source: venue,
        pageURL: URL(string: "https://mercuryeastpresents.com/bowery-ballroom/")!, html: "<html><body>Nothing</body></html>", in: database)
      return (otherPage, emptyPage)
    }
    #expect(!result.0.listings.isEmpty)
    #expect(result.1.listings.isEmpty)
    let updated = try await database.read { try Source.find(venue.id).fetchOne($0) }
    #expect(updated?.lastCheckedAt == priorCheck)
    #expect(updated?.lastCheckOutcome == .failed)
    #expect(updated?.consecutiveFailures == 0)
    #expect(updated?.needsManualLook == false)
  }

  @Test func browserCaptureCachesModelRungBySourceURLAndPageHash() async throws {
    let source = self.source("Model source", mode: .manual)
    let pageURL = URL(string: source.listingURL)!
    let calls = CaptureModelCallCounter()
    let engine = BrowserCapture()
    let reports = try await withDependencies {
      $0.apiKeyStore = APIKeyStore(read: { _ in "test-key" }, write: { _, _ in })
      $0.modelClient = StubModelClient { _ in
        await calls.increment()
        return ModelResponse(text: #"{"listings":[]}"#)
      }
    } operation: {
      let first = try await engine.capture(source: source, pageURL: pageURL, html: "<main>New show</main>", in: database)
      let repeated = try await engine.capture(source: source, pageURL: pageURL, html: "<main>New show</main>", in: database)
      let refreshed = try await engine.capture(source: source, pageURL: pageURL, html: "<main>New show</main>",
        in: database, refreshCompleted: true)
      let changed = try await engine.capture(source: source, pageURL: pageURL, html: "<main>Changed show</main>", in: database)
      return (first, repeated, changed, refreshed)
    }
    #expect(reports.0.modelCalls == 1)
    #expect(reports.1.modelCalls == 1)
    #expect(reports.1.rowsWritten == 0)
    #expect(reports.2.modelCalls == 1)
    #expect(reports.3.modelCalls == 1)
    #expect(await calls.count() == 3)
  }

  @Test func concurrentBrowserCapturesSurviveCallerCancellation() async throws {
    let householdID = try await database.write { try Household.ensureDefault(in: $0, sharing: { _ in .private }).id }
    let source = Source(id: UUID(), householdID: householdID, registryID: "concurrent", name: "Test",
      type: "venue", priority: "core", area: "NYC", mode: .manual, method: "structured_html",
      listingURL: "https://example.com/events", registeredHosts: "[\"example.com\"]", cadence: "weekly")
    try await database.write { db in try Source.insert { Source.Draft(source) }.execute(db) }
    let gate = CaptureModelGate()
    let calls = CaptureModelCallCounter()
    let engine = BrowserCapture()
    let output = #"{"listings":[{"title":"Invented Show","performers":[],"room":"Hall","startsAt":"2030-03-12T20:00:00","opensAt":"","closesAt":"","eventURL":"https://example.com/show","ticketURL":"","onSaleDate":"","status":"listed"}]}"#
    try await withDependencies {
      $0.apiKeyStore = APIKeyStore(read: { _ in "test-key" }, write: { _, _ in })
      $0.modelClient = StubModelClient { _ in
        await calls.increment()
        await gate.hold()
        return ModelResponse(text: output)
      }
    } operation: {
      let url = URL(string: source.listingURL)!
      let first = Task { try await engine.capture(source: source, pageURL: url, html: "<main>Show</main>", in: database) }
      await gate.waitUntilStarted()
      let second = Task { try await engine.capture(source: source, pageURL: url, html: "<main>Show</main>", in: database) }
      for _ in 0..<10_000 {
        if await engine.coalescedRequests > 0 { break }
        await Task.yield()
      }
      #expect(await engine.coalescedRequests == 1)
      first.cancel()
      await gate.release()
      let reports = try await (first.value, second.value)
      #expect(reports.0.listings.map(\.title) == ["Invented Show"])
      #expect(reports.1.listings.map(\.title) == ["Invented Show"])
    }
    #expect(await calls.count() == 1)
    let titles = try await database.read { db in try Listing.where { $0.sourceID.eq(source.id) }.fetchAll(db).map(\.title) }
    #expect(titles == ["Invented Show"])
  }

  @Test func failedBrowserCaptureIsNotCached() async throws {
    let source = self.source("Retry", mode: .manual)
    let calls = CaptureModelCallCounter()
    let engine = BrowserCapture()
    try await withDependencies {
      $0.apiKeyStore = APIKeyStore(read: { _ in "test-key" }, write: { _, _ in })
      $0.modelClient = StubModelClient { _ in
        await calls.increment()
        if await calls.count() == 1 { throw CaptureTestError.failed }
        return ModelResponse(text: #"{"listings":[]}"#)
      }
    } operation: {
      let url = URL(string: source.listingURL)!
      do {
        _ = try await engine.capture(source: source, pageURL: url, html: "<main>Shows</main>", in: database)
        Issue.record("Expected the first read to fail")
      } catch CaptureTestError.failed {}
      _ = try await engine.capture(source: source, pageURL: url, html: "<main>Shows</main>", in: database)
    }
    #expect(await calls.count() == 2)
  }

  @Test func passiveCaptureRulesAllowVenuesAndPresentersButNotAggregators() async throws {
    let fixtureURL = try #require(Bundle.module.url(forResource: "bowery-ballroom", withExtension: "html", subdirectory: "Fixtures"))
    let html = try String(contentsOf: fixtureURL, encoding: .utf8)
    let venue = source("Venue", mode: .manual)
    let presenter = Source(id: UUID(), householdID: UUID(), registryID: "presenter", name: "Presenter",
      type: "presenter", priority: "core", area: "NYC", mode: .manual, method: "structured_html",
      listingURL: "https://example.com/events", registeredHosts: "[\"example.com\"]", cadence: "weekly")
    let householdID = try await database.write { try Household.ensureDefault(in: $0, sharing: { _ in .private }).id }
    let aggregator = Source(id: UUID(), householdID: householdID, registryID: "aggregator", name: "Aggregator",
      type: "aggregator", priority: "core", area: "NYC", mode: .manual, method: "structured_html",
      adapter: "mercuryEast", adapterVenue: "Bowery Ballroom",
      listingURL: "https://mercuryeastpresents.com/bowery-ballroom/",
      registeredHosts: "[\"mercuryeastpresents.com\"]", cadence: "weekly")
    #expect(SourcePageMatcher.allowsPassiveCapture(venue))
    #expect(SourcePageMatcher.allowsPassiveCapture(presenter))
    #expect(!SourcePageMatcher.allowsPassiveCapture(aggregator))
    try await database.write { db in try Source.insert { Source.Draft(aggregator) }.execute(db) }
    let requested = try await BrowserCapture().capture(source: aggregator,
      pageURL: URL(string: aggregator.listingURL)!, html: html, in: database)
    #expect(!requested.listings.isEmpty)
  }

  @Test func aggregatorCaptureSkipsListingsAtAVenueTheMiniReads() async throws {
    let householdID = try await database.write { try Household.ensureDefault(in: $0, sharing: { _ in .private }).id }
    let aggregator = Source(id: UUID(), householdID: householdID, registryID: "invented-aggregator",
      name: "Invented Aggregator", type: "aggregator", priority: "core", area: "NYC", mode: .manual,
      method: "browser", listingURL: "https://aggregator.example/shows",
      registeredHosts: "[\"aggregator.example\"]", cadence: "weekly")
    let venue = Source(id: UUID(), householdID: householdID, registryID: "invented-hall", name: "Invented Hall",
      type: "venue", priority: "core", area: "NYC", mode: .automated, method: "structured_html",
      listingURL: "https://hall.example/events", registeredHosts: "[\"hall.example\"]", cadence: "weekly")
    try await database.write { db in
      try Source.insert { Source.Draft(aggregator) }.execute(db)
      try Source.insert { Source.Draft(venue) }.execute(db)
    }
    func show(_ slug: String, room: String) -> String {
      #"{"title":"\#(slug)","performers":[],"room":"\#(room)","startsAt":"2030-03-12T20:00:00","opensAt":"","closesAt":"","eventURL":"https://aggregator.example/\#(slug)","ticketURL":"","onSaleDate":"","status":"listed"}"#
    }
    let output = #"{"listings":["# + [show("covered", room: "invented hall"), show("kept", room: "Elsewhere")]
      .joined(separator: ",") + "]}"
    let report = try await withDependencies {
      $0.apiKeyStore = APIKeyStore(read: { _ in "test-key" }, write: { _, _ in })
      $0.modelClient = StubModelClient.constant(output)
    } operation: {
      try await BrowserCapture().capture(source: aggregator,
        pageURL: URL(string: aggregator.listingURL)!, html: "<main>Invented shows</main>", in: database)
    }
    #expect(report.listings.map(\.title) == ["kept"])
    #expect(report.skippedCovered == 1)
    #expect(report.skippedCoveredVenueNames == ["Invented Hall"])
    let stored = try await database.read { db in
      try Listing.where { $0.sourceID.eq(aggregator.id) }.fetchAll(db).map(\.title)
    }
    #expect(stored == ["kept"])
  }

  @Test func feedSourceCapturesItsHTMLListingPageAsHTML() async throws {
    let fixtureURL = try #require(Bundle.module.url(forResource: "bowery-ballroom", withExtension: "html", subdirectory: "Fixtures"))
    let html = try String(contentsOf: fixtureURL, encoding: .utf8)
    let householdID = try await database.write { try Household.ensureDefault(in: $0, sharing: { _ in .private }).id }
    let webSource = Source(id: UUID(), householdID: householdID, registryID: "html-with-feed", name: "Venue with feed",
      type: "venue", priority: "core", area: "NYC", mode: .manual, method: "platform_feed",
      adapter: "mercuryEast", adapterVenue: "Bowery Ballroom",
      listingURL: "https://mercuryeastpresents.com/bowery-ballroom/",
      feedURL: "https://mercuryeastpresents.com/api/events.json",
      registeredHosts: "[\"mercuryeastpresents.com\"]", cadence: "weekly")
    try await database.write { db in try Source.insert { Source.Draft(webSource) }.execute(db) }
    let report = try await BrowserCapture().capture(source: webSource,
      pageURL: URL(string: webSource.listingURL)!, html: html, in: database)
    #expect(!report.listings.isEmpty)
  }

  @Test func sourceExtractionDescriptorPreservesTheCheckersAdapterKeys() throws {
    let fixtureURL = try #require(Bundle.module.url(forResource: "bowery-ballroom", withExtension: "html", subdirectory: "Fixtures"))
    let html = try String(contentsOf: fixtureURL, encoding: .utf8)
    let source = Source(id: UUID(), householdID: UUID(), registryID: "bowery-ballroom", name: "Bowery Ballroom",
      type: "venue", priority: "core", area: "NYC", mode: .automated, method: "structured_html",
      adapter: "mercuryEast", listingURL: "https://mercuryeastpresents.com/boweryballroom/",
      registeredHosts: "[\"mercuryeastpresents.com\"]", cadence: "weekly")
    let listings = ExtractionEngine().deterministicListings(.html(html),
      sourceURL: URL(string: source.listingURL)!, source: source.extractionDescriptor)
    #expect(listings.count == 20)
    #expect(listings.first?.stableKey == "bowery-ballroom:https://mercuryeastpresents.com/tm-event/liana-flores")
  }

  private func source(_ name: String, mode: SourceMode, cadence: String = "weekly",
    lastCheckedAt: Date? = nil, listingURL: String = "https://example.com/events", hosts: String = "[\"example.com\"]") -> Source {
    Source(id: UUID(), householdID: UUID(), registryID: name, name: name, type: "venue", priority: "core",
      area: "NYC", mode: mode, method: "structured_html", listingURL: listingURL,
      registeredHosts: hosts, cadence: cadence, lastCheckedAt: lastCheckedAt)
  }
}

private actor CaptureModelCallCounter {
  private var value = 0
  func increment() { value += 1 }
  func count() -> Int { value }
}

private enum CaptureTestError: Error { case failed }

private actor CaptureModelGate {
  private var started = false
  private var continuation: CheckedContinuation<Void, Never>?
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func hold() async {
    started = true
    waiters.forEach { $0.resume() }
    waiters.removeAll()
    await withCheckedContinuation { continuation = $0 }
  }

  func waitUntilStarted() async {
    guard !started else { return }
    await withCheckedContinuation { waiters.append($0) }
  }

  func release() { continuation?.resume(); continuation = nil }
}
