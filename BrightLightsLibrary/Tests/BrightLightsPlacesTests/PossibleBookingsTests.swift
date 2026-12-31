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

  @Test func salesAndRunsGoInTheirGroupsByDate() {
    let source = Source(id: UUID(), householdID: UUID(), registryID: "invented", name: "Pretend Ballroom",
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
    let now = date(10, 8)
    let projection = WhatsOnProjection(listings: listings, sources: [source], stays: [], reactions: [], now: now,
      calendar: Calendar(identifier: .gregorian))
    let bookings = ComingUpBookings(
      StayOpenings(places: [], stays: [], planItems: [], outcomes: [], now: now), now: now)
    let rows = PossibleBookings(bookings, deadlines: projection.deadlines, now: now)
    #expect(rows.openNow.isEmpty)
    #expect(rows.opening.map(\.date) == [date(10, 9), date(10, 14)])
    #expect(rows.closing.map(\.date) == [date(10, 24), date(11, 20)])
  }
}
