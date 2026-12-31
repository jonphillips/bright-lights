@testable import BrightLightsChecking
import BrightLightsSchema
import Foundation
import Testing

struct SourceFactsTests {
  private let householdID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  @Test func countsOnlyUpcomingUncoveredListedAndSoldOutShows() throws {
    let now = date(5, hour: 12)
    let aggregator = source("Aggregator", type: "aggregator")
    let venue = source("Invented Hall", type: "venue")
    let current = Stay(id: UUID(), householdID: householdID, arrivesOn: date(5), departure: .booked(date(7)))
    let next = Stay(id: UUID(), householdID: householdID, arrivesOn: date(10), departure: .tentative(date(12)))
    let listings = [
      listing(aggregator, starts: date(4)),
      listing(aggregator, starts: date(5, hour: 9)),
      listing(aggregator, starts: date(7), status: .soldOut),
      listing(aggregator, starts: date(10)),
      listing(aggregator, starts: date(13), status: .cancelled),
      listing(aggregator, starts: date(14), status: .missing),
      listing(aggregator, starts: date(15), room: "Invented Hall"),
      listing(venue, starts: date(11)),
    ]
    let facts = SourceFacts.make(listings: listings, sources: [aggregator, venue], stays: [next, current], now: now)
    let summary = try #require(facts[aggregator.id])
    #expect(summary.upcoming == 3)
    #expect(summary.throughDate == date(10))
    #expect(summary.inStay == .init(stay: current, count: 2))
    #expect(facts[venue.id]?.inStay == .init(stay: current, count: 0))
    #expect(summary.line(source: aggregator, now: now).contains("3 shows through Jan 10 · 2 in Jan 5–7"))
    #expect(!facts[venue.id]!.line(source: venue, now: now).contains(" in Jan"))
  }

  @Test func usesNextStayAndLeavesOutStayWithoutAPlan() throws {
    let now = date(5)
    let item = source("Venue", type: "venue")
    let next = Stay(id: UUID(), householdID: householdID, arrivesOn: date(10), departure: .booked(date(12)))
    let listings = [listing(item, starts: date(11)), listing(item, starts: date(13))]
    let withStay = try #require(SourceFacts.make(listings: listings, sources: [item], stays: [next], now: now)[item.id])
    #expect(withStay.inStay == .init(stay: next, count: 1))
    let withoutStay = try #require(SourceFacts.make(listings: listings, sources: [item], stays: [], now: now)[item.id])
    #expect(withoutStay.inStay == nil)
    #expect(withoutStay.line(source: item, now: now) == "Never read · 2 shows through Jan 13")
  }

  @Test func formatsEmptyAndDistantShowsAndManualCapture() {
    var item = source("Manual", type: "venue")
    item.mode = .manual
    let now = date(5)
    #expect(SourceFacts().line(source: item, now: now) == "Never captured · No upcoming shows")
    item.lastCheckedAt = now.addingTimeInterval(-3 * 3_600)
    let distant = calendar.date(from: DateComponents(year: 2030, month: 10, day: 2))!
    #expect(SourceFacts(upcoming: 1, throughDate: distant).line(source: item, now: now)
      == "Captured 3h ago · 1 show through Oct 2030")
  }

  @Test func aDueSourceSaysItsLastCaptureOnce() {
    var item = source("Manual", type: "venue")
    item.mode = .manual
    let now = date(20)
    item.lastCheckedAt = date(10)
    let due = SourceStatus(source: item, stays: [], now: now)
    #expect(due == .due(lastCapturedAt: date(10)))
    #expect(due.statusLine(source: item, stays: [], now: now).text.hasPrefix("Due · last captured"))
    #expect(!SourceFacts().line(source: item, status: due, now: now).contains("Captured"))

    item.lastCheckedAt = date(20)
    let upToDate = SourceStatus(source: item, stays: [], now: now)
    #expect(SourceFacts().line(source: item, status: upToDate, now: now).contains("Captured"))
  }

  private func date(_ day: Int, hour: Int = 12) -> Date {
    calendar.date(from: DateComponents(year: 2030, month: 1, day: day, hour: hour))!
  }

  private func source(_ name: String, type: String) -> Source {
    Source(id: UUID(), householdID: householdID, registryID: name, name: name, type: type,
      priority: "core", area: "NYC", mode: .automated, method: "fixture",
      listingURL: "https://example.com", registeredHosts: "[]", cadence: "weekly", createdAt: date(1))
  }

  private func listing(
    _ source: Source, starts: Date, status: ListingStatus = .listed, room: String? = nil
  ) -> Listing {
    Listing(id: UUID(), sourceID: source.id, stableKey: "fixture", title: "Invented show", room: room,
      startsAt: starts, status: status, rung: .adapter, capturedBy: .mac, firstSeenAt: starts, updatedAt: starts)
  }
}
