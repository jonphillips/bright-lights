import BrightLightsPlaces
import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import CustomDump
import Foundation
import Testing

@Suite struct StayGlanceTests {
  private var ny: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  private func date(_ day: Int, _ hour: Int = 0) -> Date {
    ny.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour))!
  }

  @Test func selectedRunAppearsInCardAndHasNoClosingDeadline() {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(12), departure: .booked(date(14)))
    let run = Listing(id: UUID(), sourceID: UUID(), stableKey: "run", title: "Invented Run",
      startsAt: date(10), closesAt: date(16), rung: .model, capturedBy: .mac)
    let reactions = [Reaction(id: UUID(), listingID: run.id, kind: .booked, attendsAt: date(13, 19))]
    let plan = StayPlanProjection(stay: stay, stays: [stay], places: [], planItems: [], visits: [],
      listings: [run], sources: [], reactions: reactions, now: date(11), calendar: ny)
    let projection = WhatsOnProjection(listings: [run], sources: [], stays: [stay], reactions: reactions, now: date(11), calendar: ny)
    let calendar = StayCalendarProjection(read: .events([]), stay: stay, plan: plan, places: [], listings: [run],
      sources: [], reactions: reactions, dismissed: [], calendar: ny)
    #expect(projection.deadlines.closing.isEmpty)
    #expect(StayGlance.days(plan: plan, calendar: calendar, newYork: ny)[1].items ==
      [.booking(title: run.title, time: date(13, 19), lights: true)])
  }

  @Test func daysFollowThePlanAndRemoveMatchedEvents() {
    let household = UUID()
    let stay = Stay(id: UUID(), householdID: household, arrivesOn: date(12), departure: .booked(date(13)))
    let listing = Listing(
      id: UUID(), sourceID: UUID(), stableKey: "show", title: "Matinee", startsAt: date(12, 13),
      rung: .model, capturedBy: .mac
    )
    let reaction = Reaction(id: UUID(), listingID: listing.id, kind: .booked)
    let dinner = Place(id: UUID(), householdID: household, name: "Lilia", latitude: 40.7, longitude: -73.95)
    let alpha = Place(id: UUID(), householdID: household, name: "Alpha", latitude: 40.7, longitude: -73.95)
    let zebra = Place(id: UUID(), householdID: household, name: "Zebra", latitude: 40.7, longitude: -73.95)
    let pins = [
      StayPlanItem(id: UUID(), stayID: stay.id, placeID: dinner.id, day: date(12), meal: .dinner),
      StayPlanItem(id: UUID(), stayID: stay.id, placeID: zebra.id, day: date(12)),
      StayPlanItem(id: UUID(), stayID: stay.id, placeID: alpha.id, day: date(12)),
    ]
    let events = [
      CalendarObservedEvent(id: "all", title: "Exhibition", temporal: .allDay(
        start: CalendarCivilDate(year: 2027, month: 1, day: 12)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 1, day: 13)!
      ), calendarTitle: "Shared"),
      CalendarObservedEvent(id: "talk", title: "Talk", temporal: .absolute(
        start: date(12, 10), end: date(12, 11), timeZone: ny.timeZone
      ), calendarTitle: "Shared"),
      CalendarObservedEvent(id: "show", title: "Matinee", temporal: .absolute(
        start: date(12, 13), end: date(12, 14), timeZone: ny.timeZone
      ), calendarTitle: "Shared"),
    ]
    let places = [dinner, alpha, zebra]
    let plan = StayPlanProjection(
      stay: stay, stays: [stay], places: places, planItems: pins, visits: [], listings: [listing],
      sources: [], reactions: [reaction], now: date(10), calendar: ny
    )
    let calendar = StayCalendarProjection(
      read: .events(events), stay: stay, plan: plan, places: places, listings: [listing], sources: [],
      reactions: [reaction], dismissed: [], calendar: ny
    )
    let days = StayGlance.days(plan: plan, calendar: calendar, newYork: ny)
    expectNoDifference(days.map(\.date), [date(12), date(13)])
    expectNoDifference(days.first?.items, [
      .event(title: "Exhibition", time: nil), .event(title: "Talk", time: date(12, 10)),
      .booking(title: "Matinee", time: date(12, 13)), .place(name: "Lilia", meal: .dinner),
      .place(name: "Alpha", meal: nil), .place(name: "Zebra", meal: nil),
    ])
    expectNoDifference(days.last?.items, [])
  }

  @Test func countsOptionsAndSummarizesTheWholeStay() {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(12), departure: .tentative(date(13)))
    let listings = [(12, 19), (13, 20), (13, 16), (14, 19)].enumerated().map { index, dayAndHour in
      Listing(id: UUID(), sourceID: UUID(), stableKey: "show-\(index)", title: "Fictional show \(index)",
        startsAt: date(dayAndHour.0, dayAndHour.1), rung: .model, capturedBy: .mac)
    }
    let dateOnly = Listing(id: UUID(), sourceID: UUID(), stableKey: "date-only", title: "Date only option",
      startsAt: date(13), rung: .model, capturedBy: .mac)
    let booked = Listing(id: UUID(), sourceID: UUID(), stableKey: "booked", title: "Fictional booking",
      startsAt: date(13, 20), rung: .model, capturedBy: .mac)
    let reactions = (listings + [dateOnly]).map { Reaction(id: UUID(), listingID: $0.id, kind: .kept) }
      + [Reaction(id: UUID(), listingID: booked.id, kind: .booked)]
    let places = ["Fictional Day Place", "Fictional Stay Place"].map {
      Place(id: UUID(), householdID: stay.householdID, name: $0, latitude: 40.7, longitude: -73.95)
    }
    let pins = [
      StayPlanItem(id: UUID(), stayID: stay.id, placeID: places[0].id, day: date(12)),
      StayPlanItem(id: UUID(), stayID: stay.id, placeID: places[1].id),
    ]
    let plan = StayPlanProjection(stay: stay, stays: [stay], places: places, planItems: pins, visits: [],
      listings: listings + [dateOnly, booked], sources: [], reactions: reactions, now: date(10), calendar: ny)
    let calendar = StayCalendarProjection(read: .unavailable(.noAccess), stay: stay, plan: plan,
      places: places, listings: listings + [dateOnly, booked], sources: [], reactions: reactions, dismissed: [], calendar: ny)
    let days = StayGlance.days(plan: plan, calendar: calendar, newYork: ny)
    expectNoDifference(days.map { $0.options.map(\.title) }, [["Fictional show 0"], ["Date only option", "Fictional show 2", "Fictional show 1"]])
    expectNoDifference(days[1].options.map(\.time), [nil, date(13, 16), date(13, 20)])
    let summary = StayGlance.summary(plan: plan)
    #expect(summary.options == 5)
    #expect(summary.places == 2)
  }

  @Test func anEmptyPlanCountsNothing() {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(12), departure: .booked(date(13)))
    let plan = StayPlanProjection(stay: stay, stays: [stay], places: [], planItems: [], visits: [],
      listings: [], sources: [], reactions: [], now: date(10), calendar: ny)
    let summary = StayGlance.summary(plan: plan)
    #expect(summary.options == 0 && summary.places == 0)
  }

  @Test func openDepartureIncludesEveryPlanDayWithoutCalendarAccess() {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(12), departure: .open)
    let plan = StayPlanProjection(
      stay: stay, stays: [stay], places: [], planItems: [], visits: [], listings: [], sources: [],
      reactions: [], now: date(12), calendar: ny
    )
    let calendar = StayCalendarProjection(
      read: .unavailable(.noAccess), stay: stay, plan: plan, places: [], listings: [], sources: [],
      reactions: [], dismissed: [], calendar: ny
    )
    let days = StayGlance.days(plan: plan, calendar: calendar, newYork: ny)
    expectNoDifference(days.map(\.date), (12...19).map { date($0) })
    #expect(days.allSatisfy { $0.items.isEmpty })
  }

  @Test(arguments: [Meal?.none, .dinner])
  func aReservationKeepsItsTimeWhenThePlaceIsPinned(meal: Meal?) {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(12), departure: .booked(date(13)))
    let lilia = Place(id: UUID(), householdID: stay.householdID, name: "Lilia", latitude: 40.7, longitude: -73.95)
    let pin = StayPlanItem(id: UUID(), stayID: stay.id, placeID: lilia.id, day: date(12), meal: meal)
    let reservation = date(12, 19).addingTimeInterval(30 * 60)
    let event = CalendarObservedEvent(id: "reservation", title: "Dinner at Lilia", temporal: .absolute(
      start: reservation, end: date(12, 21), timeZone: ny.timeZone
    ), calendarTitle: "Shared")
    let plan = StayPlanProjection(
      stay: stay, stays: [stay], places: [lilia], planItems: [pin], visits: [], listings: [], sources: [],
      reactions: [], now: date(12), calendar: ny
    )
    let calendar = StayCalendarProjection(
      read: .events([event]), stay: stay, plan: plan, places: [lilia], listings: [], sources: [],
      reactions: [], dismissed: [], calendar: ny
    )
    let days = StayGlance.days(plan: plan, calendar: calendar, newYork: ny)
    expectNoDifference(days.first?.items, [.event(title: "Lilia", time: reservation, lights: true)])
  }
  @Test func calendarAndTablesRemoveOptionsAndPlaces() {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(12), departure: .booked(date(15)))
    let listing = Listing(id: UUID(), sourceID: UUID(), stableKey: "option", title: "Invented Show",
      startsAt: date(12, 19), rung: .model, capturedBy: .mac)
    let went = Listing(id: UUID(), sourceID: UUID(), stableKey: "went", title: "Invented Past Show",
      startsAt: date(13, 19), rung: .model, capturedBy: .mac)
    let reactions = [Reaction(id: UUID(), listingID: listing.id, kind: .kept),
      Reaction(id: UUID(), listingID: went.id, kind: .went)]
    let places = ["Invented Cafe", "Invented Table"].map {
      Place(id: UUID(), householdID: stay.householdID, name: $0, latitude: 40.7, longitude: -73.9)
    }
    let pins = places.map { StayPlanItem(id: UUID(), stayID: stay.id, placeID: $0.id, day: date(12)) }
    let outcome = TableOutcome(id: UUID(), stayID: stay.id, placeID: places[1].id, outcome: .booked,
      createdAt: date(10), updatedAt: date(10))
    func event(_ id: String, _ title: String, _ start: Date) -> CalendarObservedEvent {
      CalendarObservedEvent(id: id, title: title, temporal: .absolute(start: start,
        end: start.addingTimeInterval(3600), timeZone: ny.timeZone), calendarTitle: "Shared")
    }
    let events = [event("show", listing.title, date(12, 19)), event("cafe", "Dinner at Invented Cafe", date(12, 18)),
      CalendarObservedEvent(id: "hotel", title: "Invented Hotel", temporal: .absolute(
        start: date(12, 15), end: date(15, 15), timeZone: ny.timeZone), calendarTitle: "Shared"),
      CalendarObservedEvent(id: "trip", title: "NYC", temporal: .allDay(
        start: CalendarCivilDate(year: 2027, month: 1, day: 12)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 1, day: 15)!), calendarTitle: "Shared"),
      CalendarObservedEvent(id: "two", title: "Invented Festival", temporal: .allDay(
        start: CalendarCivilDate(year: 2027, month: 1, day: 14)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 1, day: 16)!), calendarTitle: "Shared")]
    let plan = StayPlanProjection(stay: stay, stays: [stay], places: places, planItems: pins, visits: [],
      listings: [listing, went], sources: [], reactions: reactions, now: date(10), calendar: ny)
    let calendar = StayCalendarProjection(read: .events(events), stay: stay, plan: plan, places: places,
      listings: [listing, went], sources: [], reactions: reactions, dismissed: [], calendar: ny)
    let summary = StayGlance.summary(plan: plan, calendar: calendar, outcomes: [outcome])
    #expect(summary.options == 0)
    #expect(summary.places == 0)
    #expect(StayGlance.days(plan: plan, calendar: calendar, newYork: ny).first?.options.isEmpty == true)
  }
  @Test(arguments: [ReactionKind.booked, .kept])
  func multipleEventsMatchBookedOrKeptListing(kind: ReactionKind) {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(12), departure: .booked(date(13)))
    let listing = Listing(id: UUID(), sourceID: UUID(), stableKey: "show", title: "Invented Show",
      startsAt: date(12, 19), rung: .model, capturedBy: .mac)
    let reactions = [Reaction(id: UUID(), listingID: listing.id, kind: kind)]
    let plan = StayPlanProjection(stay: stay, stays: [stay], places: [], planItems: [], visits: [],
      listings: [listing], sources: [], reactions: reactions, now: date(10), calendar: ny)
    let events = [date(12, 18).addingTimeInterval(2700), date(12, 19)].enumerated().map { index, start in
      CalendarObservedEvent(id: "show-\(index)", title: listing.title, temporal: .absolute(
        start: start, end: start.addingTimeInterval(3600), timeZone: ny.timeZone), calendarTitle: "Shared")
    }
    let calendar = StayCalendarProjection(read: .events(events), stay: stay, plan: plan, places: [],
      listings: [listing], sources: [], reactions: reactions, dismissed: [], calendar: ny)
    let summary = StayGlance.summary(plan: plan, calendar: calendar)
    #expect(summary.options == 0)
  }

  @Test func aDayKeepsEverythingScheduledInTheTripsOrder() {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(12), departure: .booked(date(14)))
    let bar = Place(id: UUID(), householdID: stay.householdID, name: "Invented Bar", latitude: 40.7, longitude: -73.95)
    let pin = StayPlanItem(id: UUID(), stayID: stay.id, placeID: bar.id, day: date(12))
    func event(_ title: String, hour: Int) -> CalendarObservedEvent {
      CalendarObservedEvent(id: title, title: title, temporal: .absolute(
        start: date(12, hour), end: date(12, hour + 1), timeZone: ny.timeZone), calendarTitle: "Shared")
    }
    let hotel = CalendarObservedEvent(id: "hotel", title: "Invented Hotel", temporal: .allDay(
      start: CalendarCivilDate(year: 2027, month: 1, day: 12)!,
      endExclusive: CalendarCivilDate(year: 2027, month: 1, day: 13)!
    ), calendarTitle: "Shared")
    let plan = StayPlanProjection(
      stay: stay, stays: [stay], places: [bar], planItems: [pin], visits: [], listings: [], sources: [],
      reactions: [], now: date(10), calendar: ny
    )
    let calendar = StayCalendarProjection(
      read: .events([event("Invented Dinner", hour: 19), event("Invented Lunch", hour: 12), hotel,
        event("Invented Errand", hour: 8)]),
      stay: stay, plan: plan, places: [bar], listings: [], sources: [], reactions: [], dismissed: [], calendar: ny
    )
    let day = StayGlance.days(plan: plan, calendar: calendar, newYork: ny, places: [bar]).first
    expectNoDifference(day?.items, [
      .event(title: "Invented Hotel", time: nil), .event(title: "Invented Errand", time: date(12, 8)),
      .event(title: "Invented Lunch", time: date(12, 12)),
      .event(title: "Invented Dinner", time: date(12, 19), lights: true), .place(name: "Invented Bar", meal: nil),
    ])
  }

  @Test func aLaterEventForAPinnedPlaceLightsItsOwnRowOnly() {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(12), departure: .booked(date(14)))
    let lilia = Place(id: UUID(), householdID: stay.householdID, name: "Invented Corner", latitude: 40.7,
      longitude: -73.95)
    let pin = StayPlanItem(id: UUID(), stayID: stay.id, placeID: lilia.id, day: date(12))
    func event(_ id: String, hour: Int) -> CalendarObservedEvent {
      CalendarObservedEvent(id: id, title: "Lunch at Invented Corner", temporal: .absolute(
        start: date(12, hour), end: date(12, hour + 1), timeZone: ny.timeZone), calendarTitle: "Shared")
    }
    let plan = StayPlanProjection(stay: stay, stays: [stay], places: [lilia], planItems: [pin], visits: [],
      listings: [], sources: [], reactions: [], now: date(10), calendar: ny)
    let calendar = StayCalendarProjection(read: .events([event("noon", hour: 12), event("seven", hour: 19)]),
      stay: stay, plan: plan, places: [lilia], listings: [], sources: [], reactions: [], dismissed: [], calendar: ny)
    let day = StayGlance.days(plan: plan, calendar: calendar, newYork: ny, places: [lilia]).first
    #expect(day?.isLit == true)
    expectNoDifference(day?.items, [
      .event(title: "Invented Corner", time: date(12, 12)),
      .event(title: "Lunch at Invented Corner", time: date(12, 19), lights: true),
    ])
  }

  /// Widths are the room inside a stay's card: an iPad in landscape, one in portrait beside the sidebar, an iPhone.
  @Test(arguments: [(836.0, 6, 6), (836.0, 8, 8), (428.0, 6, 3), (428.0, 8, 3), (329.0, 6, 2), (329.0, 8, 2)])
  func everyDayGetsAColumnOnlyWhenEachIsWideEnough(width: Double, days: Int, columns: Int) {
    #expect(StayDayGrid.columns(width: width, days: days) == columns)
  }
}
