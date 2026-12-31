@testable import BrightLightsPlaces
import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Foundation
import Testing

@Suite struct StayTripMapTests {
  @Test func dayCodesNameTheWeekdayAndAddTheDateInALongStay() {
    var ny = Calendar(identifier: .gregorian)
    ny.timeZone = TimeZone(identifier: "America/New_York")!
    let monday = ny.date(from: DateComponents(year: 2027, month: 2, day: 1, hour: 23))!
    let dates = (0..<7).map { ny.date(byAdding: .day, value: $0, to: monday)! }
    #expect(dates.prefix(6).map { StayTripMap.dayCode(for: $0, dayCount: 6) }
      == ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat"])
    #expect(dates.map { StayTripMap.dayCode(for: $0, dayCount: 8) }
      == ["Mon 1", "Tue 2", "Wed 3", "Thu 4", "Fri 5", "Sat 6", "Sun 7"])
  }

  @Test func projectsLocatedRowsInDayAndListOrder() {
    var ny = Calendar(identifier: .gregorian)
    ny.timeZone = TimeZone(identifier: "America/New_York")!
    func date(_ day: Int, _ hour: Int = 0) -> Date {
      ny.date(from: DateComponents(year: 2027, month: 2, day: day, hour: hour))!
    }
    let household = UUID()
    let stay = Stay(id: UUID(), householdID: household, arrivesOn: date(1), departure: .booked(date(3)))
    let planned = Place(id: UUID(), householdID: household, name: "Orchid Cafe", latitude: 40.7, longitude: -73.9)
    let neutral = Place(id: UUID(), householdID: household, name: "Cloud Bakery", latitude: 40.71, longitude: -73.91)
    let matched = Place(id: UUID(), householdID: household, name: "Willow Garden", latitude: 40.72, longitude: -73.92)
    let places = [planned, neutral, matched]
    let items = [
      StayPlanItem(id: UUID(), stayID: stay.id, placeID: planned.id, day: date(2)),
      StayPlanItem(id: UUID(), stayID: stay.id, placeID: neutral.id),
    ]
    let plan = StayPlanProjection(stay: stay, stays: [stay], places: places, planItems: items, visits: [],
      listings: [], sources: [], reactions: [], now: date(1), calendar: ny)
    func event(_ id: String, _ title: String, _ day: Int, lat: Double? = nil, lon: Double? = nil) -> CalendarObservedEvent {
      CalendarObservedEvent(id: id, title: title, latitude: lat, longitude: lon,
        temporal: .absolute(start: date(day, 12), end: date(day, 13), timeZone: ny.timeZone), calendarTitle: "Shared")
    }
    let read = CalendarRead.events([
      event("located", "A gathering", 1, lat: 40.75, lon: -73.95),
      event("matched", "Willow Garden lunch", 1),
      event("duplicate", "Orchid Cafe lunch", 2),
      event("unlocated", "A call", 2),
    ])
    let calendar = StayCalendarProjection(read: read, stay: stay, plan: plan, places: places,
      listings: [], sources: [], reactions: [], dismissed: [], calendar: ny)
    #expect(calendar.days[0].events.map(\.event.title) == ["A gathering", "Willow Garden lunch"])
    #expect(calendar.days[0].events.first(where: { $0.event.id == "matched" })?.matchedPlaceID == matched.id)
    let pins = StayTripMap.pins(plan: plan, calendar: calendar, places: places)
    #expect(pins.map(\.dayIndex) == [0, 0, 1, nil])
    #expect(pins.map(\.dayCode) == ["Mon", "Mon", "Tue", nil])
    #expect(pins.first(where: { $0.title == "A gathering" })?.latitude == 40.75)
    #expect(pins.first(where: { $0.title == "Willow Garden" })?.latitude == matched.latitude)
    #expect(pins.filter { $0.target == .place(planned.id) }.count == 1)
    #expect(!pins.contains { $0.title == "Orchid Cafe lunch" || $0.title == "A call" })
    #expect(pins.last?.target == .place(neutral.id))
  }

  @Test func pinsAMultiDayEventOnceOnItsFirstDay() {
    var ny = Calendar(identifier: .gregorian)
    ny.timeZone = TimeZone(identifier: "America/New_York")!
    let arrival = ny.date(from: DateComponents(year: 2027, month: 2, day: 1))!
    let departure = ny.date(from: DateComponents(year: 2027, month: 2, day: 3))!
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: arrival, departure: .booked(departure))
    let plan = StayPlanProjection(stay: stay, stays: [stay], places: [], planItems: [], visits: [],
      listings: [], sources: [], reactions: [], now: arrival, calendar: ny)
    let fair = CalendarObservedEvent(id: "fair", title: "A street fair", latitude: 40.71, longitude: -73.96,
      temporal: .allDay(
        start: CalendarCivilDate(year: 2027, month: 2, day: 1)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 2, day: 4)!
      ), calendarTitle: "Shared")
    let calendar = StayCalendarProjection(read: .events([fair]), stay: stay, plan: plan, places: [],
      listings: [], sources: [], reactions: [], dismissed: [], calendar: ny)
    #expect(calendar.days.map(\.events.count) == [1, 1, 1])

    let pins = StayTripMap.pins(plan: plan, calendar: calendar, places: [])

    #expect(pins.map(\.dayIndex) == [0])
  }
  @Test func keepsLocatedCalendarEventPinWhenBookingFolds() {
    var ny = Calendar(identifier: .gregorian)
    ny.timeZone = TimeZone(identifier: "America/New_York")!
    let day = ny.date(from: DateComponents(year: 2027, month: 2, day: 1))!
    let start = ny.date(byAdding: .hour, value: 20, to: day)!
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: day, departure: .booked(day))
    let listing = Listing(id: UUID(), sourceID: UUID(), stableKey: "show", title: "Orchard Room show",
      startsAt: start, rung: .model, capturedBy: .mac)
    let reaction = Reaction(id: UUID(), listingID: listing.id, kind: .booked)
    let event = CalendarObservedEvent(id: "event", title: "Orchard Room show", latitude: 40.7, longitude: -73.95,
      temporal: .absolute(start: start, end: start.addingTimeInterval(3600), timeZone: ny.timeZone), calendarTitle: "Shared")
    let plan = StayPlanProjection(stay: stay, stays: [stay], places: [], planItems: [], visits: [],
      listings: [listing], sources: [], reactions: [reaction], now: day, calendar: ny)
    let calendar = StayCalendarProjection(read: .events([event]), stay: stay, plan: plan, places: [],
      listings: [listing], sources: [], reactions: [reaction], dismissed: [], calendar: ny)
    let pins = StayTripMap.pins(plan: plan, calendar: calendar, places: [])
    #expect(pins.count == 1)
    #expect(pins.first?.target == .event(calendar.days[0].events[0].id))
  }

}
