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
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(3, 20), departure: .booked(date(3, 22)))
    let later = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(3, 26), departure: .booked(date(3, 29)))
    func detail(_ day: Int) -> String {
      let listing = Listing(id: UUID(), sourceID: UUID(), stableKey: "show", title: "Invented Show", startsAt: date(3, day),
        rung: .model, capturedBy: .mac)
      return BookingRowText.outsideVisit(WhatsOnItem(listing: listing, sourceName: "Hall", reaction: nil, badge: nil),
        stays: [stay], now: date(3, 10))
    }
    #expect(detail(19).contains("1 day before"))
    #expect(detail(17).contains("3 days before"))
    #expect(!detail(16).contains("before"))
    #expect(detail(23).contains("1 day after"))
    #expect(detail(25).contains("3 days after"))
    #expect(!detail(26).contains("after"))
    let tie = Listing(id: UUID(), sourceID: UUID(), stableKey: "tie", title: "Tie", startsAt: date(3, 24), rung: .model, capturedBy: .mac)
    let tieDetail = BookingRowText.outsideVisit(WhatsOnItem(listing: tie, sourceName: "Hall", reaction: nil, badge: nil),
      stays: [stay, later], now: date(3, 10))
    #expect(tieDetail.hasSuffix("2 days before \(StayWindows.title(later, calendar: Calendar(identifier: .gregorian)))"))
  }

  @Test func aRunIsMeasuredFromItsNearEndAndAnEndedStayIsNeverNamed() {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(3, 20), departure: .booked(date(3, 22)))
    let run = Listing(id: UUID(), sourceID: UUID(), stableKey: "run", title: "Invented Run", startsAt: date(3, 24),
      closesAt: date(5, 1), rung: .model, capturedBy: .mac)
    let item = WhatsOnItem(listing: run, sourceName: "Hall", reaction: nil, badge: nil)
    #expect(BookingRowText.outsideVisit(item, stays: [stay], now: date(3, 22)).hasSuffix("2 days after Mar 20–22"))
    #expect(BookingRowText.outsideVisit(item, stays: [stay], now: date(3, 23)) == "Hall · through May 1")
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

  @Test func outsideVisitsDoesNotRepeatListingsAlreadyInOpeningOrClosing() {
    let now = date(10, 8)
    let household = UUID()
    let source = Source(id: UUID(), householdID: household, registryID: "venue", name: "Imaginary Hall", type: "venue",
      priority: "", area: "", mode: .manual, method: "", listingURL: "https://example.invalid", registeredHosts: "[]", cadence: "")
    let sale = Listing(id: UUID(), sourceID: source.id, stableKey: "sale", title: "Invented Sale",
      onSaleAt: date(10, 9), startsAt: date(10, 20), rung: .model, capturedBy: .mac)
    let run = Listing(id: UUID(), sourceID: source.id, stableKey: "run", title: "Invented Run",
      startsAt: date(10, 1), closesAt: date(10, 24), rung: .model, capturedBy: .mac)
    let reactions = [sale, run].map { Reaction(id: UUID(), listingID: $0.id, kind: .kept) }
    let projection = WhatsOnProjection(listings: [sale, run], sources: [source], stays: [], reactions: reactions,
      now: now, calendar: Calendar(identifier: .gregorian))
    let openings = StayOpenings(places: [], stays: [], planItems: [], outcomes: [], now: now)
    let bookings = ComingUpBookings(openings, now: now)
    let rows = PossibleBookings(bookings, deadlines: projection.deadlines, outsideVisits: projection.outsideVisits,
      now: now)
    #expect(projection.outsideVisits.map(\.listing.title) == ["Invented Run", "Invented Sale"])
    #expect(rows.opening.contains { if case let .sale(item, _) = $0 { item.id == sale.id } else { false } })
    #expect(rows.closing.contains { if case let .run(item, _, _) = $0 { item.id == run.id } else { false } })
    #expect(rows.outsideVisits.isEmpty)
  }
}
