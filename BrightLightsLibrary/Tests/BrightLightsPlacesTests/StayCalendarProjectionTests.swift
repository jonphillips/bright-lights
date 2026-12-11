import BrightLightsPlaces
import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Foundation
import Testing

@Suite struct StayCalendarProjectionTests {
  private var ny: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    ny.date(from: DateComponents(year: 2027, month: 2, day: day, hour: hour, minute: minute))!
  }

  private func stay() -> Stay {
    Stay(id: UUID(), householdID: UUID(), arrivesOn: date(1), departure: .booked(date(4)))
  }

  private func event(
    _ id: String, _ title: String, start: Date, end: Date? = nil, location: String? = nil,
    notes: String? = nil, latitude: Double? = nil, longitude: Double? = nil
  ) -> CalendarObservedEvent {
    CalendarObservedEvent(
      id: id, title: title, location: location, notes: notes, latitude: latitude, longitude: longitude,
      temporal: .absolute(start: start, end: end ?? start.addingTimeInterval(3600), timeZone: ny.timeZone),
      calendarTitle: "Shared"
    )
  }

  private func projection(
    _ read: CalendarRead, stay: Stay, places: [Place] = [], listings: [Listing] = [],
    reactions: [Reaction] = [], planItems: [StayPlanItem] = [], dismissed: Set<String> = []
  ) -> StayCalendarProjection {
    let plan = StayPlanProjection(
      stay: stay, stays: [stay], places: places, planItems: planItems, visits: [], listings: listings,
      sources: [], reactions: reactions, now: date(1), calendar: ny
    )
    return StayCalendarProjection(
      read: read, stay: stay, plan: plan, places: places, listings: listings, sources: [],
      reactions: reactions, dismissed: dismissed, calendar: ny
    )
  }

  @Test func projectsAbsoluteEventsOnNewYorkDayAndAllDayEventsAcrossDaysAndDropsBookIt() {
    let currentStay = stay()
    let lateUTC = Calendar(identifier: .gregorian).date(from: DateComponents(
      timeZone: TimeZone(secondsFromGMT: 0), year: 2027, month: 2, day: 2, hour: 4, minute: 30
    ))!
    let timed = event("late", "Late show", start: lateUTC)
    let allDay = CalendarObservedEvent(
      id: "run", title: "Conference", temporal: .allDay(
        start: CalendarCivilDate(year: 2027, month: 2, day: 2)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 2, day: 4)!
      ), calendarTitle: "Shared"
    )
    let own = event("own", "Book-it", start: date(2, 10), notes: "Rule details\n\n\(BookingCalendarPlan.marker)")

    let result = projection(.events([timed, allDay, own]), stay: currentStay)

    #expect(result.days[0].events.map(\.event.id) == ["late"])
    #expect(result.days[1].events.map(\.event.id) == ["run"])
    #expect(result.days[2].events.map(\.event.id) == ["run"])
  }

  @Test func floatingAndRecurringOccurrencesKeepTheirCivilDateAndOccurrenceIdentity() {
    let currentStay = stay()
    let floatingStart = CalendarCivilDateTime(date: CalendarCivilDate(year: 2027, month: 2, day: 3)!, hour: 9, minute: 30)!
    let floatingEnd = CalendarCivilDateTime(date: CalendarCivilDate(year: 2027, month: 2, day: 3)!, hour: 10, minute: 30)!
    let floating = CalendarObservedEvent(
      id: "floating", title: "Floating", temporal: .floating(start: floatingStart, end: floatingEnd),
      calendarTitle: "Shared"
    )
    let recurring = CalendarObservedEvent(
      id: "occurrence", title: "Recurring occurrence", temporal: .absolute(
        start: date(3, 12), end: date(3, 13), timeZone: ny.timeZone
      ), recurrence: CalendarEventRecurrence(originalOccurrence: .absolute(date(3, 12)), isDetached: true),
      calendarTitle: "Shared"
    )

    let result = projection(.events([floating, recurring]), stay: currentStay)

    #expect(result.days[2].events.map(\.event.id) == ["floating", "occurrence"])
    #expect(result.days[2].events.first?.start == date(3, 9, 30))
    #expect(result.days[2].events.last?.event.recurrence?.isDetached == true)
  }

  @Test func uniquelyMatchingKeptListingOffersBookingWithinOneHour() {
    let currentStay = stay()
    let listing = Listing(
      id: UUID(), sourceID: UUID(), stableKey: "show", title: "A little concert", startsAt: date(2, 20),
      rung: .model, capturedBy: .mac
    )
    let kept = Reaction(id: UUID(), listingID: listing.id, kind: .kept)
    let observed = event("show", "A Little Concert at 8", start: date(2, 19, 30))

    let result = projection(.events([observed]), stay: currentStay, listings: [listing], reactions: [kept])

    #expect(result.days[1].events.first?.offer == .markBooked(listing.id))
  }

  @Test func placeNameAndCoordinatesOfferPinWithMealAndAmbiguitySuppressesOffers() {
    let currentStay = stay()
    let lilia = Place(id: UUID(), householdID: currentStay.householdID, name: "Lilia", latitude: 40.7, longitude: -73.95)
    let quiet = Place(id: UUID(), householdID: currentStay.householdID, name: "Cafe", latitude: 40.71, longitude: -73.95)
    let byName = event("name", "Dinner at Lilia", start: date(2, 19))
    let byCoordinate = event("geo", "Reservation", start: date(3, 12), latitude: 40.7001, longitude: -73.95)
    let ambiguous = event("many", "Lilia and Cafe", start: date(3, 20))

    let short = Place(id: UUID(), householdID: currentStay.householdID, name: "Bar", latitude: 0, longitude: 0)
    let shortName = event("short", "Bar", start: date(3, 10))
    let pinned = StayPlanItem(id: UUID(), stayID: currentStay.id, placeID: lilia.id, day: date(3), meal: .lunch)
    let result = projection(.events([byName, byCoordinate, ambiguous, shortName]), stay: currentStay,
      places: [lilia, quiet, short], planItems: [pinned])

    #expect(result.days[1].events.first?.offer == .pinPlace(lilia.id, day: date(2), meal: .dinner))
    #expect(result.days[2].events.first(where: { $0.event.id == "geo" })?.matchedPlaceID == lilia.id)
    #expect(result.days[2].events.first(where: { $0.event.id == "many" })?.offer == nil)
    #expect(result.days[2].events.first(where: { $0.event.id == "short" })?.offer == nil)
  }

  @Test func bookedListingGetsMarkAndDismissalTracksTheMovedStart() {
    let currentStay = stay()
    let listing = Listing(
      id: UUID(), sourceID: UUID(), stableKey: "show", title: "Jazz", startsAt: date(2, 20),
      rung: .model, capturedBy: .mac
    )
    let kept = Reaction(id: UUID(), listingID: listing.id, kind: .kept)
    let observed = event("jazz", "Jazz", start: date(2, 20))
    let dismissal = StayCalendarProjection.dismissalKey(for: observed)

    let offered = projection(.events([observed]), stay: currentStay, listings: [listing], reactions: [kept])
    let dismissed = projection(.events([observed]), stay: currentStay, listings: [listing], reactions: [kept], dismissed: [dismissal])
    let moved = event("jazz", "Jazz", start: date(2, 21))

    #expect(offered.days[1].events.first?.offer == .markBooked(listing.id))
    #expect(dismissed.days[1].events.first?.offer == nil)
    #expect(StayCalendarProjection.dismissalKey(for: moved) != dismissal)
    #expect(projection(.events([moved]), stay: currentStay, listings: [listing], reactions: [kept], dismissed: [dismissal])
      .days[1].events.first?.offer == .markBooked(listing.id))
  }

  @Test func mealBoundariesAndAllDayHasNoMeal() {
    func temporal(_ hour: Int) -> CalendarEventTime {
      let start = CalendarCivilDateTime(date: CalendarCivilDate(year: 2027, month: 2, day: 2)!, hour: hour, minute: 0)!
      let end = CalendarCivilDateTime(date: CalendarCivilDate(year: 2027, month: 2, day: 2)!, hour: hour, minute: 30)!
      return .floating(start: start, end: end)
    }
    #expect(StayCalendarProjection.meal(for: temporal(10), calendar: ny) == .breakfast)
    #expect(StayCalendarProjection.meal(for: temporal(11), calendar: ny) == .lunch)
    #expect(StayCalendarProjection.meal(for: temporal(15), calendar: ny) == .dinner)
    #expect(StayCalendarProjection.meal(for: temporal(22), calendar: ny) == .lateNight)
    let allDay = CalendarEventTime.allDay(
      start: CalendarCivilDate(year: 2027, month: 2, day: 2)!,
      endExclusive: CalendarCivilDate(year: 2027, month: 2, day: 3)!
    )
    #expect(StayCalendarProjection.meal(for: allDay, calendar: ny) == nil)
  }

  @Test func bookedListingGetsMarkAndEventsOutsideTheHourDoNotMatch() {
    let currentStay = stay()
    let listing = Listing(
      id: UUID(), sourceID: UUID(), stableKey: "show", title: "Jazz", startsAt: date(2, 20),
      rung: .model, capturedBy: .mac
    )
    let booked = Reaction(id: UUID(), listingID: listing.id, kind: .booked)
    let close = event("close", "Jazz", start: date(2, 19, 30))
    let far = event("far", "Jazz", start: date(2, 18, 59))

    let result = projection(.events([close, far]), stay: currentStay, listings: [listing], reactions: [booked])

    #expect(result.days[1].events.first(where: { $0.event.id == "close" })?.matchedListingID == listing.id)
    #expect(result.days[1].events.first(where: { $0.event.id == "far" })?.offer == nil)
  }

  @Test func unavailableReadsProduceNoCalendarRows() {
    let currentStay = stay()
    let reasons: [CalendarUnavailable] = [.noAccess, .noCalendarChosen, .calendarMissing, .failed("offline")]
    for reason in reasons {
      let result = projection(.unavailable(reason), stay: currentStay)
      #expect(result.unavailable == reason)
      #expect(result.days.isEmpty)
    }
  }
}
