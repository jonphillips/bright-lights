import BookingWindowKit
@testable import BrightLightsPlaces
@testable import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Dependencies
import DependenciesTestSupport
import EventKit
import Foundation
import SQLiteData
import Testing

extension StayRecapTests {

  @Test(.dependencies { try $0.bootstrapBrightLightsDatabase() }) func pastStayKeepsItsShowsInTheRecapAfterThirtyDays() async throws {
    let fixture = TripTestFixture()
    let hall = fixture.source("Orchard Hall")
    let stay = Stay(id: UUID(), householdID: fixture.householdID, arrivesOn: fixture.date(2026, 11, 10), departure: .booked(fixture.date(2026, 11, 14)))
    let show = Listing(id: UUID(), sourceID: hall.id, stableKey: "show", title: "The Invented Few",
      startsAt: fixture.date(2026, 11, 12, 20), rung: .jsonLD, capturedBy: .mac)
    try await fixture.database.write { db in
      try Household.insert { Household.Draft(Household(id: fixture.householdID)) }.execute(db)
      try Source.insert { Source.Draft(hall) }.execute(db)
      try Stay.insert { Stay.Draft(stay) }.execute(db)
      try Listing.insert { Listing.Draft(show) }.execute(db)
      try Reaction.upsertForListing(
        Reaction(id: UUID(), listingID: show.id, kind: .went, updatedAt: fixture.date(2026, 11, 13)), in: db)
    }
    func headline() async throws -> String {
      try await fixture.database.read { db in
        StayRecap.make(stay: stay, listings: try Listing.canonical.fetchAll(db), reactions: try Reaction.fetchAll(db),
          tasteRecords: try TasteRecord.fetchAll(db), sources: try Source.fetchAll(db), visits: [], places: [], facets: [], labels: [], assignments: [], lists: [], entries: [], calendar: fixture.ny).headline
      }
    }
    #expect(try await headline() == "1 show")
    // SourceChecker's nightly prune, on Dec 24.
    let now = fixture.date(2026, 12, 24, 3)
    try await fixture.database.write { db in try Listing.pruneExpired(before: now.addingTimeInterval(-30 * 24 * 60 * 60), in: db) }
    #expect(try await fixture.database.read { db in try TasteRecord.fetchAll(db).map(\.kind) } == [.went])
    #expect(try await headline() == "1 show")
  }

  @Test func archivedDecisionsFillOnlyMissingListings() {
    let f = TripTestFixture()
    let stay = Stay(id: UUID(), householdID: f.householdID, arrivesOn: f.date(2027, 1, 8), departure: .booked(f.date(2027, 1, 12)))
    let source = f.source("Orchard Hall")
    let listing = Listing(id: UUID(), sourceID: source.id, stableKey: "live", title: "Live show",
      startsAt: f.date(2027, 1, 10, 20), rung: .model, capturedBy: .mac)
    let records = ["live", "went", "interested", "kept", "pass"].enumerated().map { index, key in
      TasteRecord(id: UUID(), householdID: f.householdID, sourceRegistryID: source.registryID, sourceName: source.name,
        stableKey: key, title: key, performers: "[]", startsAt: f.date(2027, 1, 10, 20),
        kind: [.went, .went, .interested, .kept, .pass][index], firstDecidedAt: f.date(2027, 1, 8), updatedAt: f.date(2027, 1, 8))
    }
    let result = StayRecap.make(stay: stay, listings: [listing],
      reactions: [Reaction(id: UUID(), listingID: listing.id, kind: .went)], tasteRecords: records, sources: [source],
      visits: [], places: [], facets: [], labels: [], assignments: [], lists: [], entries: [], calendar: f.ny)
    #expect(result.shows.map(\.title) == ["went", "Live show"])
    #expect(result.shows.first?.listing == nil)
    #expect(result.gotAway.map(\.title) == ["interested"])
    #expect(result.gotAway.first?.listing == nil)
  }
}
