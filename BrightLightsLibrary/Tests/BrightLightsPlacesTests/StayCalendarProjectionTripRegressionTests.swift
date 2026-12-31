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

extension StayCalendarProjectionTests {

  @Test(arguments: [(ListingStatus.cancelled, "Cancelled"), (.missing, "No longer listed")])
  func bookedShowSaysItWasCancelledOnTheTrip(status: ListingStatus, badge: String) {
    let fixture = TripTestFixture()
    let hall = fixture.source("Orchard Hall")
    let stay = Stay(id: UUID(), householdID: fixture.householdID, arrivesOn: fixture.date(2027, 1, 8), departure: .booked(fixture.date(2027, 1, 12)))
    let show = Listing(id: UUID(), sourceID: hall.id, stableKey: "show", title: "The Invented Few",
      startsAt: fixture.date(2027, 1, 9, 20), status: status, rung: .jsonLD, capturedBy: .mac)
    let reaction = Reaction(id: UUID(), listingID: show.id, kind: .booked, updatedAt: fixture.date(2027, 1, 1))
    let now = fixture.date(2027, 1, 7, 9)
    // Show everything says so.
    let whatsOn = WhatsOnProjection(listings: [show], sources: [hall], stays: [stay], reactions: [reaction], now: now, calendar: fixture.ny)
    #expect(whatsOn.showEverythingByWeek.flatMap(\.days).flatMap(\.items).map(\.badge) == [badge])
    // So does the trip.
    let booking = fixture.plan(stay, listings: [show], sources: [hall], reactions: [reaction], now: now).days[1].bookings
    #expect(booking.map(\.badge) == [badge])
  }


  @Test func dinnerIsNotMistakenForTheShowAfterIt() throws {
    let fixture = TripTestFixture()
    let hall = fixture.source("The Gate")
    let stay = Stay(id: UUID(), householdID: fixture.householdID, arrivesOn: fixture.date(2027, 1, 8), departure: .booked(fixture.date(2027, 1, 12)))
    let show = Listing(id: UUID(), sourceID: hall.id, stableKey: "show", title: "The Invented Few",
      performers: #"["Ona"]"#, startsAt: fixture.date(2027, 1, 9, 20), rung: .jsonLD, capturedBy: .mac)
    let reaction = Reaction(id: UUID(), listingID: show.id, kind: .booked, updatedAt: fixture.date(2027, 1, 1))
    let tavern = Place(id: UUID(), householdID: fixture.householdID, name: "Coronado Tavern", latitude: 40.7, longitude: -73.9, kind: .food)
    let dinner = CalendarObservedEvent(id: "dinner", title: "Dinner at Coronado Tavern",
      temporal: .absolute(start: fixture.date(2027, 1, 9, 19), end: fixture.date(2027, 1, 9, 20), timeZone: fixture.ny.timeZone), calendarTitle: "Shared")
    let trip = fixture.plan(stay, places: [tavern], listings: [show], sources: [hall], reactions: [reaction], now: fixture.date(2027, 1, 7))
    let calendar = StayCalendarProjection(read: .events([dinner]), stay: stay, plan: trip, places: [tavern],
      listings: [show], sources: [hall], reactions: [reaction], dismissed: [], calendar: fixture.ny)
    let day = StayGlance.days(plan: trip, calendar: calendar, newYork: fixture.ny, places: [tavern])[1]
    #expect(day.items == [.event(title: "Coronado Tavern", time: fixture.date(2027, 1, 9, 19), lights: true),
      .booking(title: "The Invented Few", time: fixture.date(2027, 1, 9, 20), lights: true)])
  }


  @Test func bookedRunIsARunNotAMidnightBooking() {
    let fixture = TripTestFixture()
    let hall = fixture.source("Orchard Playhouse")
    let stay = Stay(id: UUID(), householdID: fixture.householdID, arrivesOn: fixture.date(2027, 1, 8), departure: .booked(fixture.date(2027, 1, 14)))
    // The model rung reads a run's dates as New York midnights.
    let play = Listing(id: UUID(), sourceID: hall.id, stableKey: "play", title: "Invented Play",
      startsAt: fixture.date(2027, 1, 9), closesAt: fixture.date(2027, 2, 14), rung: .model, capturedBy: .mac)
    let reaction = Reaction(id: UUID(), listingID: play.id, kind: .booked, updatedAt: fixture.date(2027, 1, 1))
    let trip = fixture.plan(stay, listings: [play], sources: [hall], reactions: [reaction], now: fixture.date(2027, 1, 7))
    #expect(trip.running.map(\.id) == [play.id])
    #expect(trip.days.flatMap(\.bookings).map(\.id) == [])
  }


  @Test func aShowMarkedWentStaysOnItsDay() {
    let fixture = TripTestFixture()
    let hall = fixture.source("Orchard Hall")
    let stay = Stay(id: UUID(), householdID: fixture.householdID, arrivesOn: fixture.date(2027, 1, 8), departure: .booked(fixture.date(2027, 1, 12)))
    let show = Listing(id: UUID(), sourceID: hall.id, stableKey: "show", title: "The Invented Few",
      startsAt: fixture.date(2027, 1, 9, 20), rung: .jsonLD, capturedBy: .mac)
    let now = fixture.date(2027, 1, 9, 22, 30)
    func shown(_ kind: ReactionKind) -> [UUID] {
      let reactions = [Reaction(id: UUID(), listingID: show.id, kind: kind, updatedAt: now)]
      let day = fixture.plan(stay, listings: [show], sources: [hall], reactions: reactions, now: now).days[1]
      // StayPlanView's "So far" runs through yesterday.
      let soFar = StayRecap.make(stay: stay, listings: [show], reactions: reactions, tasteRecords: [], sources: [], visits: [], places: [], facets: [],
        labels: [], assignments: [], lists: [], entries: [], through: fixture.date(2027, 1, 8), calendar: fixture.ny)
      return (day.bookings + day.options).map(\.id) + soFar.shows.compactMap(\.listing?.id)
    }
    #expect(shown(.booked) == [show.id])
    #expect(shown(.went) == [show.id])
  }

  @Test(arguments: [(ListingStatus.soldOut, ReactionKind.booked), (.cancelled, .went)])
  func bookedAndWentBadgesOnlyWarnForCancelledBookings(status: ListingStatus, kind: ReactionKind) {
    let f = TripTestFixture()
    let stay = Stay(id: UUID(), householdID: f.householdID, arrivesOn: f.date(2027, 1, 8), departure: .booked(f.date(2027, 1, 12)))
    let show = Listing(id: UUID(), sourceID: UUID(), stableKey: "show", title: "Invented Matinee",
      startsAt: f.date(2027, 1, 9, 20), status: status, rung: .jsonLD, capturedBy: .mac)
    let reaction = Reaction(id: UUID(), listingID: show.id, kind: kind)
    let trip = f.plan(stay, listings: [show], reactions: [reaction], now: f.date(2027, 1, 7))
    #expect(trip.days[1].bookings.map(\.badge) == [nil])
  }

  @Test func calendarOffersToSetTheNightOfABookedRun() {
    let f = TripTestFixture()
    let stay = Stay(id: UUID(), householdID: f.householdID, arrivesOn: f.date(2027, 1, 8), departure: .booked(f.date(2027, 1, 12)))
    let show = Listing(id: UUID(), sourceID: UUID(), stableKey: "run", title: "Invented Play",
      startsAt: f.date(2027, 1, 9, 20), closesAt: f.date(2027, 2, 14), rung: .model, capturedBy: .mac)
    let reactions = [Reaction(id: UUID(), listingID: show.id, kind: .booked)]
    let trip = f.plan(stay, listings: [show], reactions: reactions, now: f.date(2027, 1, 7))
    let start = f.date(2027, 1, 9, 20)
    let event = CalendarObservedEvent(id: "run", title: "Invented Play",
      temporal: .absolute(start: start, end: start.addingTimeInterval(3600), timeZone: f.ny.timeZone), calendarTitle: "Shared")
    let calendar = StayCalendarProjection(read: .events([event]), stay: stay, plan: trip, places: [],
      listings: [show], sources: [], reactions: reactions, dismissed: [], calendar: f.ny)
    #expect(calendar.days[1].events.first?.matchedListingID == show.id)
    #expect(calendar.days[1].events.first?.offer == .markBooked(show.id))
  }

  @Test(arguments: [ReactionKind.booked, .went])
  func matchingSurvivesWentAndTheEndOfARun(kind: ReactionKind) {
    let f = TripTestFixture()
    let stay = Stay(id: UUID(), householdID: f.householdID, arrivesOn: f.date(2027, 1, 8), departure: .booked(f.date(2027, 1, 12)))
    let show = Listing(id: UUID(), sourceID: UUID(), stableKey: "run", title: "Invented Play",
      startsAt: f.date(2027, 1, 9, 20), closesAt: f.date(2027, 1, 10), rung: .model, capturedBy: .mac)
    let reactions = [Reaction(id: UUID(), listingID: show.id, kind: kind)]
    let trip = f.plan(stay, listings: [show], reactions: reactions, now: f.date(2027, 1, 11))
    let start = f.date(2027, 1, 9, 20)
    let event = CalendarObservedEvent(id: "run", title: "Invented Play",
      temporal: .absolute(start: start, end: start.addingTimeInterval(3600), timeZone: f.ny.timeZone), calendarTitle: "Shared")
    let calendar = StayCalendarProjection(read: .events([event]), stay: stay, plan: trip, places: [],
      listings: [show], sources: [], reactions: reactions, dismissed: [], calendar: f.ny)
    #expect(calendar.days[1].events.first?.matchedListingID == show.id)
    #expect(calendar.days[1].events.first?.offer == (kind == .booked ? .markBooked(show.id) : nil))
  }

  @Test func wentShowKeepsItsCalendarMatchWithoutCountingAsBooked() {
    let f = TripTestFixture()
    let stay = Stay(id: UUID(), householdID: f.householdID, arrivesOn: f.date(2027, 1, 8), departure: .booked(f.date(2027, 1, 12)))
    let start = f.date(2027, 1, 9, 20)
    let show = Listing(id: UUID(), sourceID: UUID(), stableKey: "show", title: "Invented Matinee",
      startsAt: start, rung: .model, capturedBy: .mac)
    let reactions = [Reaction(id: UUID(), listingID: show.id, kind: .went)]
    let trip = f.plan(stay, listings: [show], reactions: reactions, now: f.date(2027, 1, 10))
    let event = CalendarObservedEvent(id: "show", title: show.title,
      temporal: .absolute(start: start, end: start.addingTimeInterval(3600), timeZone: f.ny.timeZone), calendarTitle: "Shared")
    let calendar = StayCalendarProjection(read: .events([event]), stay: stay, plan: trip, places: [],
      listings: [show], sources: [], reactions: reactions, dismissed: [], calendar: f.ny)
    #expect(calendar.days[1].events.first?.matchedListingID == show.id)
    #expect(StayGlance.summary(plan: trip).booked == 0)
  }
}
