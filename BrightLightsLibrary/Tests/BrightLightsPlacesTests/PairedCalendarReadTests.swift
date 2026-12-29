import BrightLightsPlaces
import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Foundation
import Testing

@Suite struct PairedCalendarReadTests {
  private var ny: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  private func event(_ id: String, title: String, days: Int = 1) -> CalendarObservedEvent {
    CalendarObservedEvent(
      id: id, title: title,
      temporal: .allDay(start: CalendarCivilDate(year: 2027, month: 3, day: 12)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 3, day: 12 + days)!),
      availability: .busy, calendarTitle: "Invented"
    )
  }

  @Test func combinesReadsAndPreservesSharedIdentityAndColor() {
    let shared = event("same", title: "Shared")
    let duplicate = event("same", title: "Other title")
    let personal = event("personal", title: "Personal")
    let pair = PairedCalendarRead(shared: .events([shared]), newYork: .events([duplicate, personal]),
      sharedColor: "#112233", newYorkColor: "#445566")
    #expect(pair.all == .events([shared, personal]))
    #expect(pair.shared == .events([shared]))
    #expect(pair.color(for: duplicate) == "#112233")
    #expect(pair.color(for: personal) == "#445566")
    #expect(pair.problems.isEmpty)
  }

  @Test func handlesEitherNeitherAndFailures() {
    let item = event("one", title: "One")
    let off = CalendarRead.unavailable(.noCalendarChosen)
    let failed = CalendarRead.unavailable(.noAccess)
    #expect(PairedCalendarRead(shared: .events([item]), newYork: off).all == .events([item]))
    #expect(PairedCalendarRead(shared: off, newYork: .events([item])).all == .events([item]))
    #expect(PairedCalendarRead(shared: off, newYork: off).all == off)
    #expect(PairedCalendarRead(shared: off, newYork: off).problems.isEmpty)
    let pair = PairedCalendarRead(shared: failed, newYork: .events([item]))
    #expect(pair.all == .events([item]))
    #expect(pair.problems == ["Read from: Allow calendar access in Settings"])
    #expect(PairedCalendarRead(shared: .events([item]), newYork: failed).problems ==
      ["My New York calendar: Allow calendar access in Settings"])
  }

  @Test func personalBusyEventsNeverBlockOrBecomeTripsAndOfferSpansWithoutPlaceNames() {
    let busy = event("busy", title: "Dentist", days: 3)
    let pair = PairedCalendarRead(shared: .events([]), newYork: .events([busy]))
    #expect(HomeCommitments.blockedDays(from: pair.shared, listings: [], places: [], sources: [], calendar: ny).isEmpty)
    let arrival = ny.date(byAdding: .day, value: 6, to: busy.startDate)!
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: arrival, departure: .booked(arrival))
    #expect(AwayTrips.trips(from: pair.shared, stays: [stay], today: busy.startDate, calendar: ny).isEmpty)
    #expect(AwayTrips.trips(from: .events([busy]), stays: [stay], today: busy.startDate, calendar: ny).map(\.title) == ["Dentist"])
    #expect(!HomeCommitments.blockedDays(from: .events([busy]), listings: [], places: [], sources: [], calendar: ny).isEmpty)
    #expect(StayCalendarSuggestions.suggestions(from: .events([busy]), stays: [], dismissed: [], calendar: ny).isEmpty)
    #expect(StayCalendarSuggestions.suggestions(from: pair.all, stays: [], dismissed: [], calendar: ny,
      newYorkEventKeys: Set(pair.newYorkOnly.map { StayCalendarProjection.dismissalKey(for: $0) })).count == 1)
  }
}
