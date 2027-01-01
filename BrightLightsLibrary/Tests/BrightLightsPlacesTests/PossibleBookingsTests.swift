import BookingWindowKit
import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct PossibleBookingsTests {
  private let newYork = TimeZone(identifier: "America/New_York")!

  private func date(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = newYork
    return calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour))!
  }

  @Test func aSaleNamesItsNewYorkWeekdayAndVenue() {
    let locale = Locale(identifier: "en_US_POSIX")
    // 11 PM on Wednesday in New York is already Thursday in London.
    #expect(BookingRowText.onSale(date(10, 20, 23), venue: "Pretend Ballroom", locale: locale)
      == "On sale Wednesday · Pretend Ballroom")
  }

  @Test func aClosingRunCountsTheVisitsBeforeIt() {
    #expect(BookingRowText.closing(venue: "Pretend Cinema", visitsBefore: 0)
      == "Pretend Cinema · before your next visit")
    #expect(BookingRowText.closing(venue: "Pretend Cinema", visitsBefore: 1)
      == "Pretend Cinema · your last visit before it closes")
    #expect(BookingRowText.closing(venue: "Pretend Cinema", visitsBefore: 3)
      == "Pretend Cinema · 3 visits before it closes")
  }

  @Test func anEndingPlaceHasNoVenueToName() {
    #expect(BookingRowText.closing(venue: nil, visitsBefore: 0, ends: "ends") == "Before your next visit")
    #expect(BookingRowText.closing(venue: nil, visitsBefore: 1, ends: "ends") == "Your last visit before it ends")
    #expect(BookingRowText.closing(venue: nil, visitsBefore: 3, ends: "ends") == "3 visits before it ends")
  }

  @Test func outsideVisitDetailNamesBookingBadgeVenueRunAndNearbyStay() {
    let sourceID = UUID()
    let source = Source(id: sourceID, householdID: UUID(), registryID: "venue", name: "Imaginary Hall", type: "venue",
      priority: "", area: "", mode: .manual, method: "", listingURL: "https://example.invalid", registeredHosts: "[]", cadence: "")
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(3, 20), departure: .tentative(date(3, 22)))
    let run = Listing(id: UUID(), sourceID: sourceID, stableKey: "run", title: "Invented Run", startsAt: date(3, 15),
      closesAt: date(3, 18), status: .soldOut, rung: .model, capturedBy: .mac)
    let item = WhatsOnItem(listing: run, sourceName: source.name, reaction: Reaction(id: UUID(), listingID: run.id, kind: .booked),
      badge: "Sold out")
    #expect(BookingRowText.outsideVisit(item, stays: [stay], now: date(3, 10))
      == "Booked · Sold out · Imaginary Hall · through Mar 18 · 2 days before \(StayWindows.title(stay, calendar: Calendar(identifier: .gregorian)))")
  }

  @Test func outsideVisitProximityStopsAtThreeDaysAndLaterStayWinsTies() {
    let listing = Listing(id: UUID(), sourceID: UUID(), stableKey: "show", title: "Invented Show", startsAt: date(3, 25),
      rung: .model, capturedBy: .mac)
    let item = WhatsOnItem(listing: listing, sourceName: "Imaginary Hall", reaction: nil, badge: nil)
    let first = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(3, 20), departure: .tentative(date(3, 22)))
    let later = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(3, 27), departure: .booked(date(3, 29)))
    #expect(BookingRowText.outsideVisit(item, stays: [first, later], now: date(3, 10))
      .hasSuffix("2 days before \(StayWindows.title(later, calendar: Calendar(identifier: .gregorian)))"))
    let before = Listing(id: UUID(), sourceID: UUID(), stableKey: "before", title: "Before", startsAt: date(3, 19), rung: .model, capturedBy: .mac)
    let after = Listing(id: UUID(), sourceID: UUID(), stableKey: "after", title: "After", startsAt: date(3, 27), rung: .model, capturedBy: .mac)
    #expect(BookingRowText.outsideVisit(WhatsOnItem(listing: before, sourceName: "Hall", reaction: nil, badge: nil), stays: [first], now: date(3, 10)).contains("1 day before"))
    #expect(!BookingRowText.outsideVisit(WhatsOnItem(listing: after, sourceName: "Hall", reaction: nil, badge: nil), stays: [first], now: date(3, 10)).contains("after"))
  }

  @Test func eachGroupInterleavesItsKindsByDate() throws {
    let householdID = UUID()
    let source = Source(id: UUID(), householdID: householdID, registryID: "invented", name: "Pretend Ballroom",
      type: "venue", priority: "normal", area: "Brooklyn", mode: .automated, method: "test",
      listingURL: "https://example.invalid", registeredHosts: "[]", cadence: "weekly")
    func listing(_ title: String, onSale: Date? = nil, closes: Date? = nil) -> Listing {
      Listing(id: UUID(), sourceID: source.id, stableKey: title, title: title, onSaleAt: onSale,
        startsAt: date(10, 1), closesAt: closes, rung: .model, capturedBy: .mac)
    }
    let listings = [
      listing("Invented Later Sale", onSale: date(10, 14)), listing("Invented Sale", onSale: date(10, 9)),
      listing("Invented Long Run", closes: date(11, 20)), listing("Invented Short Run", closes: date(10, 24)),
    ]
    // Booking opens 35 days ahead of Nov 15: between the two sales.
    let window = PlaceBookingWindow(rule: .daysAhead(35, releaseTime: nil), timeZoneID: "America/New_York",
      source: .hand, foundAt: date(10, 1))
    let bar = Place(id: UUID(), householdID: householdID, name: "Invented Bar", latitude: 40.7, longitude: -73.9,
      facts: PlaceFacts(bookingWindow: window) ?? .empty)
    // Ends between the two runs.
    let garden = Place(id: UUID(), householdID: householdID, name: "Invented Garden", latitude: 40.7,
      longitude: -73.9, when: .yearly(from: MonthDay(month: 10, day: 1), to: MonthDay(month: 11, day: 1)))
    let stay = Stay(id: UUID(), householdID: householdID, arrivesOn: date(11, 15), departure: .booked(date(11, 18)))
    let pin = StayPlanItem(id: UUID(), stayID: stay.id, placeID: bar.id, day: date(11, 15))
    let now = date(10, 8)
    let projection = WhatsOnProjection(listings: listings, sources: [source], stays: [stay], reactions: [],
      places: [bar, garden], now: now, calendar: Calendar(identifier: .gregorian))
    let bookings = ComingUpBookings(
      StayOpenings(places: [bar, garden], stays: [stay], planItems: [pin], outcomes: [], now: now), now: now)
    let rows = PossibleBookings(bookings, deadlines: projection.deadlines, now: now)
    #expect(rows.openNow.isEmpty)
    #expect(rows.opening.map { $0.id.prefix { $0 != ":" } } == ["sale", "pin", "sale"])
    #expect(rows.opening.map(\.date) == rows.opening.map(\.date).sorted())
    #expect(rows.closing.map { $0.id.prefix { $0 != ":" } } == ["run", "place", "run"])
    #expect(rows.closing.map(\.date) == [date(10, 24), date(11, 1), date(11, 20)])
  }
}
