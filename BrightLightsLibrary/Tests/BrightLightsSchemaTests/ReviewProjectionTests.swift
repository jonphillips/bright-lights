import BrightLightsSchema
import CustomDump
import Foundation
import Testing

@Suite
struct ReviewProjectionTests {
  @Test func groupsByStayAndKeepsSourceAndListingOrder() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    func date(_ day: Int, hour: Int = 12) -> Date {
      calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour))!
    }
    let householdID = UUID()
    func source(_ name: String) -> Source {
      Source(id: UUID(), householdID: householdID, registryID: name, name: name, type: "venue",
        priority: "core", area: "NYC", mode: .manual, method: "fixture",
        listingURL: "https://example.com", registeredHosts: "[]", cadence: "weekly")
    }
    let a = source("Alpha")
    let b = source("Beta")
    let first = Stay(id: UUID(), householdID: householdID, arrivesOn: date(3), departure: .booked(date(5)))
    let second = Stay(id: UUID(), householdID: householdID, arrivesOn: date(10), departure: .tentative(date(12)))
    let empty = Stay(id: UUID(), householdID: householdID, arrivesOn: date(15), departure: .booked(date(16)))
    func listing(_ title: String, source: Source, day: Int, hour: Int = 12) -> Listing {
      Listing(id: UUID(), sourceID: source.id, stableKey: title, title: title, startsAt: date(day, hour: hour),
        rung: .adapter, capturedBy: .browser)
    }
    let lastDay = listing("Last day", source: b, day: 5, hour: 23)
    let early = listing("Early", source: a, day: 3)
    let middle = listing("Middle", source: b, day: 4)
    let tentative = listing("Tentative", source: a, day: 12)
    let between = listing("Between", source: a, day: 7)
    let after = listing("After", source: b, day: 18)
    let projection = NewProjection(listings: [lastDay, after, between, tentative, middle, early],
      sources: [b, a], reactions: [], tasteRecordIDs: [], now: date(1))
    let sections = ReviewProjection.make(groups: projection.groups, stays: [empty, second, first], calendar: calendar)
    expectNoDifference(sections.map(\.id), [.stay(first.id), .stay(second.id), .notDuringAStay])
    expectNoDifference(sections.map(\.title), ["Jan 3–5", "Jan 10–12?", "Not during a stay"])
    expectNoDifference(sections.map { $0.rows.map(\.id) }, [[early.id, middle.id, lastDay.id], [tentative.id], [between.id, after.id]])
    expectNoDifference(sections[0].rows.map(\.source.id), [a.id, b.id, b.id])
    #expect(ReviewProjection.make(groups: [], stays: [first], calendar: calendar).isEmpty)
  }
}
