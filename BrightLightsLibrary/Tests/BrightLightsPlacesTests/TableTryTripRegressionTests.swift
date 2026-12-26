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

extension TableTryTests {

  @Test(.dependencies { try $0.bootstrapBrightLightsDatabase() }) func movedStayStillTriesForATableOnItsNewNights() async throws {
    let fixture = TripTestFixture()
    let now = fixture.date(2027, 1, 2, 12)
    let window = PlaceBookingWindow(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)),
      timeZoneID: "America/New_York", source: .hand, foundAt: now)
    let place = Place(id: UUID(), householdID: fixture.householdID, name: "Halfmoon Noodle", latitude: 40.7, longitude: -73.9,
      kind: .food, meals: Meals([.dinner]), facts: PlaceFacts(bookingWindow: window)!, triesForTableSince: now)
    var stay = Stay(id: UUID(), householdID: fixture.householdID, arrivesOn: fixture.date(2027, 3, 1), departure: .tentative(fixture.date(2027, 3, 5)))
    try await fixture.database.write { [stay] db in
      try Household.insert { Household.Draft(Household(id: fixture.householdID)) }.execute(db)
      try Stay.insert { Stay.Draft(stay) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      try StayPlanOperations.pin(placeID: place.id, to: stay.id, day: fixture.date(2027, 3, 3), meal: .dinner, now: now, in: db)
    }
    // The editor's own write: the same stay, two weeks later.
    stay.arrivesOn = fixture.date(2027, 3, 15)
    stay.departure = .tentative(fixture.date(2027, 3, 19))
    try await fixture.database.write { [stay] db in try Stay.upsert { Stay.Draft(stay) }.execute(db) }

    let (places, stays, items, outcomes) = try await fixture.database.read { db in
      (try Place.fetchAll(db), try Stay.fetchAll(db), try StayPlanItem.fetchAll(db), try TableOutcome.fetchAll(db))
    }
    // The fixture.plan already treats the pin as having no day (ADR-0008 D4).
    #expect(fixture.plan(stay, places: places, items: items, now: now).thisStay.map(\.place.id) == [place.id])

    let openings = StayOpenings(places: places, stays: stays, planItems: items, outcomes: outcomes, now: now)
    #expect(openings.pinned.map(\.targetDescription) == [])
    #expect(openings.tries.flatMap { $0.upcomingDays(now: now) } == [
      fixture.date(2027, 3, 15), fixture.date(2027, 3, 16), fixture.date(2027, 3, 17), fixture.date(2027, 3, 18)])
    let events = BookingCalendarPlan.desired(openings: openings.pinned, tries: openings.tries, now: now)
    #expect(events.map(\.title) == ["Book Halfmoon Noodle (for Mon Mar 15)"])
  }

  @Test func movedStayOpensAPlainPinForItsNewDays() {
    let fixture = TripTestFixture()
    let now = fixture.date(2027, 1, 2, 12)
    let window = PlaceBookingWindow(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)),
      timeZoneID: "America/New_York", source: .hand, foundAt: now)
    let place = Place(id: UUID(), householdID: fixture.householdID, name: "Orchard Room", latitude: 40.7, longitude: -73.9,
      kind: .food, facts: PlaceFacts(bookingWindow: window)!)
    let moved = Stay(id: UUID(), householdID: fixture.householdID, arrivesOn: fixture.date(2027, 3, 15), departure: .booked(fixture.date(2027, 3, 19)))
    let item = StayPlanItem(id: UUID(), stayID: moved.id, placeID: place.id, day: fixture.date(2027, 3, 3), meal: .dinner)
    let openings = StayOpenings(places: [place], stays: [moved], planItems: [item], outcomes: [], now: now)
    #expect(openings.pinned.map(\.targetDescription) == ["for the 15th onward"])
  }


  @Test(.dependencies { try $0.bootstrapBrightLightsDatabase() }) func didntGetToMovesToAStayThatIsStillAhead() async throws {
    let fixture = TripTestFixture()
    let old = Stay(id: UUID(), householdID: fixture.householdID, arrivesOn: fixture.date(2026, 10, 5), departure: .booked(fixture.date(2026, 10, 9)))
    let ended = Stay(id: UUID(), householdID: fixture.householdID, arrivesOn: fixture.date(2026, 11, 10), departure: .booked(fixture.date(2026, 11, 14)))
    let ahead = Stay(id: UUID(), householdID: fixture.householdID, arrivesOn: fixture.date(2027, 1, 8), departure: .booked(fixture.date(2027, 1, 12)))
    let place = Place(id: UUID(), householdID: fixture.householdID, name: "Halfmoon Noodle", latitude: 40.7, longitude: -73.9)
    let now = fixture.date(2026, 12, 24, 12)
    try await fixture.database.write { db in
      try Household.insert { Household.Draft(Household(id: fixture.householdID)) }.execute(db)
      try Stay.insert { Stay.Draft(old); Stay.Draft(ended); Stay.Draft(ahead) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      try StayPlanOperations.pin(placeID: place.id, to: old.id, now: fixture.date(2026, 10, 1), in: db)
      #expect(try StayPlanOperations.moveNotGotToNextStay(from: old.id, visits: [], authorID: nil, now: now, in: db) == 1)
    }
    let pinnedTo = try await fixture.database.read { db in try StayPlanItem.fetchAll(db).map(\.stayID).filter { $0 != old.id } }
    #expect(pinnedTo == [ahead.id])
  }

  @Test func movedPinDoesNotExtendTheGotItNights() {
    let f = TripTestFixture()
    let stay = Stay(id: UUID(), householdID: f.householdID, arrivesOn: f.date(2027, 3, 15), departure: .booked(f.date(2027, 3, 19)))
    let place = Place(id: UUID(), householdID: f.householdID, name: "Orchard Room", latitude: 40.7, longitude: -73.9)
    let pin = StayPlanItem(id: UUID(), stayID: stay.id, placeID: place.id, day: f.date(2027, 3, 3))
    let draft = GotItDraft(place: place, stay: stay, pin: pin, now: f.date(2027, 1, 2))
    #expect(draft.night == f.date(2027, 3, 15))
    #expect(!draft.nights.contains(f.date(2027, 3, 3)))
  }

  @Test(.dependencies { try $0.bootstrapBrightLightsDatabase() }) func noFutureStayLeavesThePlaceOnItsOldStay() async throws {
    let f = TripTestFixture()
    let old = Stay(id: UUID(), householdID: f.householdID, arrivesOn: f.date(2026, 10, 5), departure: .booked(f.date(2026, 10, 9)))
    let ended = Stay(id: UUID(), householdID: f.householdID, arrivesOn: f.date(2026, 11, 10), departure: .booked(f.date(2026, 11, 14)))
    let now = f.date(2026, 12, 24)
    #expect(Stay.next(after: old, in: [old, ended], now: now, calendar: f.ny) == nil)
    let projection = StayPlanProjection(stay: old, stays: [old, ended], places: [], planItems: [], visits: [],
      listings: [], sources: [], reactions: [], now: now, calendar: f.ny)
    #expect(projection.nextStay == nil)
    let place = Place(id: UUID(), householdID: f.householdID, name: "Invented Cafe", latitude: 40.7, longitude: -73.9)
    try await f.database.write { db in
      try Household.insert { Household.Draft(Household(id: f.householdID)) }.execute(db)
      try Stay.insert { Stay.Draft(old); Stay.Draft(ended) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      try StayPlanOperations.pin(placeID: place.id, to: old.id, now: now, in: db)
      #expect(try StayPlanOperations.moveNotGotToNextStay(from: old.id, visits: [], authorID: nil, now: now, in: db) == 0)
    }
    #expect(try await f.database.read { db in try StayPlanItem.fetchAll(db).map(\.stayID) } == [old.id])
  }
}
