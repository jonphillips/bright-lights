@testable import BrightLightsChecking
import BrightLightsExtraction
import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import OpeningHoursKit
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct PlaceHoursReaderTests {
  @Dependency(\.defaultDatabase) var database

  @Test func queueFiltersAndOrdersPlacesAndCapsTheNightlyLimit() {
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    let householdID = UUID()
    let neverChecked = [0, 1].map { index in
      Place(id: UUID(), householdID: householdID, name: "Never \(index)", latitude: 0, longitude: 0,
        websiteURL: "https://invented\(index).example", kind: .food,
        createdAt: now.addingTimeInterval(Double(index)))
    }
    let overdue = Place(id: UUID(), householdID: householdID, name: "Overdue", latitude: 0, longitude: 0,
      websiteURL: "https://overdue.example", kind: .coffee, hoursCheckedAt: now.addingTimeInterval(-31 * 86_400))
    let recent = Place(id: UUID(), householdID: householdID, name: "Recent", latitude: 0, longitude: 0,
      websiteURL: "https://recent.example", kind: .drink, hoursCheckedAt: now.addingTimeInterval(-30 * 86_400))
    let hand = Place(id: UUID(), householdID: householdID, name: "Hand", latitude: 0, longitude: 0,
      websiteURL: "https://hand.example", kind: .food,
      hours: PlaceHours(hours: WeeklyHours(days: [.closed]), source: .hand, readAt: now))
    let excluded = [PlaceKind.park, .shop, .sight, .activity, .other].map { kind in
      Place(id: UUID(), householdID: householdID, name: kind.rawValue, latitude: 0, longitude: 0,
        websiteURL: "https://excluded.example", kind: kind)
    }
    let notForUs = Place(id: UUID(), householdID: householdID, name: "Pass", latitude: 0, longitude: 0,
      websiteURL: "https://pass.example", kind: .food, standing: .notForUs)
    let noWebsite = Place(id: UUID(), householdID: householdID, name: "No site", latitude: 0, longitude: 0,
      kind: .food)

    let result = PlaceHoursQueue.next(
      places: neverChecked + [overdue, recent, hand, notForUs, noWebsite] + excluded, now: now
    )
    #expect(result.map(\.name) == ["Never 0", "Never 1", "Overdue"])

    let many = (0..<30).map { index in
      Place(id: UUID(), householdID: householdID, name: "Place \(index)", latitude: 0, longitude: 0,
        websiteURL: "https://p\(index).example", kind: .food)
    }
    #expect(PlaceHoursQueue.next(places: many, now: now, limit: 100).count == 25)
    let alreadyRead = (0..<24).map { index in
      Place(id: UUID(), householdID: householdID, name: "Read \(index)", latitude: 0, longitude: 0,
        websiteURL: "https://read\(index).example", kind: .food, hoursCheckedAt: now)
    }
    #expect(PlaceHoursQueue.next(places: alreadyRead + many, now: now).count == 1)
  }

  @Test func bestLinkRanksTermsAndIgnoresOffHostLinks() {
    let home = URL(string: "https://hours.example/restaurant/")!
    let html = """
      <a href="/about">About</a>
      <a href="https://elsewhere.example/hours">Hours</a>
      <a href="/visit">Plan your visit</a>
      <a href="/hours-and-location">Hours &amp; Location</a>
      """
    #expect(HoursPageLink.best(in: html, pageURL: home)?.path == "/hours-and-location")
    #expect(HoursPageLink.best(in: #"<a href="/menu">Menu</a>"#, pageURL: home) == nil)
  }

  @Test func readerParsesStructuredHoursAndLeavesTextOnlyPagesUnchanged() async throws {
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    let household = Household(id: UUID())
    let structured = Place(id: UUID(), householdID: household.id, name: "Invented Cafe", latitude: 0, longitude: 0,
      websiteURL: "https://cafe.example", kind: .coffee)
    let textOnly = Place(id: UUID(), householdID: household.id, name: "Invented Bistro", latitude: 0, longitude: 0,
      websiteURL: "https://bistro.example", kind: .food,
      hours: PlaceHours(hours: WeeklyHours(days: [.closed]), source: .website,
        sourceURL: "https://bistro.example/old", asPrinted: "Monday closed", readAt: now.addingTimeInterval(-10)))
    let strings = Place(id: UUID(), householdID: household.id, name: "Invented Bakery", latitude: 0, longitude: 0,
      websiteURL: "https://bakery.example", kind: .food)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(structured) }.execute(db)
      try Place.insert { Place.Draft(textOnly) }.execute(db)
      try Place.insert { Place.Draft(strings) }.execute(db)
    }
    let client = SourceCheckClient(fetch: { url, rendered in
      #expect(!rendered)
      if url.path == "/robots.txt" {
        return FetchedPage(document: "User-agent: *", statusCode: 200, effectiveURL: url)
      }
      if url.host == "bistro.example", url.path == "/hours" {
        return FetchedPage(document: "Monday hours: 11 until 10", statusCode: 200, effectiveURL: url)
      }
      let body = url.host == "cafe.example"
        ? #"<script type="application/ld+json">{"@graph":[{"@type":"Restaurant","openingHoursSpecification":[{"@type":"OpeningHoursSpecification","dayOfWeek":"https://schema.org/Monday","opens":"11:00","closes":"22:00"}]}]}</script>"#
        : url.host == "bakery.example"
          ? #"<script type="application/ld+json">{"@type":"LocalBusiness","openingHours":["Tu-Sa 08:00-17:00"]}</script>"#
          : #"<a href="/hours">Hours &amp; location</a><p>Monday through Friday 11 to 10</p>"#
      return FetchedPage(document: body, statusCode: 200, effectiveURL: url, contentType: "text/html")
    }, wait: { _ in })
    let report = await withDependencies { $0.sourceCheckClient = client } operation: {
      await PlaceHoursReader().read(in: database, now: now, using: PassPacer())
    }
    #expect(report.tried == 3)
    #expect(report.found == 2)
    #expect(report.nothingFound == 1)
    #expect(report.blockedByRobots == 0)
    let saved = try await database.read { db in
      (try Place.find(structured.id).fetchOne(db), try Place.find(textOnly.id).fetchOne(db),
        try Place.find(strings.id).fetchOne(db))
    }
    #expect(saved.0?.hours?.hours[.monday] == .open([ServicePeriod(interval: OpenInterval(open: 660, close: 1320))]))
    #expect(saved.0?.hours?.sourceURL == "https://cafe.example")
    #expect(saved.0?.hours?.asPrinted == "Monday 11:00-22:00")
    #expect(saved.1?.hours?.sourceURL == "https://bistro.example/old")
    #expect(saved.1?.hoursCheckedAt == now)
    #expect(saved.2?.hours?.hours[.tuesday] == .open([ServicePeriod(interval: OpenInterval(open: 480, close: 1020))]))
    #expect(saved.2?.hours?.sourceURL == "https://bakery.example")
  }

  @Test func handEditMadeDuringFetchWinsAndRobotsDisallowIsCounted() async throws {
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    let household = Household(id: UUID())
    let handDuringRead = Place(id: UUID(), householdID: household.id, name: "Invented Diner", latitude: 0, longitude: 0,
      websiteURL: "https://diner.example", kind: .food)
    let disallowed = Place(id: UUID(), householdID: household.id, name: "Invented Bar", latitude: 0, longitude: 0,
      websiteURL: "https://bar.example", kind: .drink)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(handDuringRead) }.execute(db)
      try Place.insert { Place.Draft(disallowed) }.execute(db)
    }
    let recorder = FetchURLRecorder()
    let client = SourceCheckClient(fetch: { url, _ in
      await recorder.record(url)
      if url.host == "bar.example", url.path == "/robots.txt" {
        return FetchedPage(document: "User-agent: *\nDisallow: /", statusCode: 200, effectiveURL: url)
      }
      if url.host == "diner.example", url.path != "/robots.txt" {
        try await database.write { db in
          try PlaceOperations.setHours(WeeklyHours(days: [.closed]), for: handDuringRead.id, now: now,
            in: db)
        }
      }
      let html = #"<script type="application/ld+json">{"@type":"Restaurant","openingHours":"Mo-Fr 10:00-18:00"}</script>"#
      return FetchedPage(document: html, statusCode: 200, effectiveURL: url)
    }, wait: { _ in })
    let report = await withDependencies { $0.sourceCheckClient = client } operation: {
      await PlaceHoursReader().read(in: database, now: now, using: PassPacer())
    }
    #expect(report.tried == 2)
    #expect(report.found == 0)
    #expect(report.blockedByRobots == 1)
    #expect(report.nothingFound == 1)
    let saved = try await database.read { db in
      (try Place.find(handDuringRead.id).fetchOne(db), try Place.find(disallowed.id).fetchOne(db))
    }
    #expect(saved.0?.hours?.source == .hand)
    #expect(saved.0?.hoursCheckedAt == nil)
    #expect(saved.1?.hoursCheckedAt == now)
    #expect(!(await recorder.urls()).contains { $0.host == "bar.example" && $0.path != "/robots.txt" })
  }
}

private actor FetchURLRecorder {
  private var values: [URL] = []
  func record(_ url: URL) { values.append(url) }
  func urls() -> [URL] { values }
}
