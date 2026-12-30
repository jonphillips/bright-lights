@testable import BrightLightsPlaces
@testable import BrightLightsSchema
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

  private func source(_ id: UUID, _ name: String) -> Source {
    Source(
      id: id, householdID: UUID(), registryID: id.uuidString, name: name, type: "venue", priority: "",
      area: "", mode: .manual, method: "", listingURL: "https://example.com", registeredHosts: "[]", cadence: ""
    )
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
    reactions: [Reaction] = [], planItems: [StayPlanItem] = [], dismissed: Set<String> = [], sources: [Source] = []
  ) -> StayCalendarProjection {
    let plan = StayPlanProjection(
      stay: stay, stays: [stay], places: places, planItems: planItems, visits: [], listings: listings,
      sources: sources, reactions: reactions, now: date(1), calendar: ny
    )
    return StayCalendarProjection(
      read: read, stay: stay, plan: plan, places: places, listings: listings, sources: sources,
      reactions: reactions, dismissed: dismissed, calendar: ny
    )
  }

  @Test func calendarMatchesRunByNameOnlyInsideItsDates() {
    let hall = source(UUID(), "Invented Hall")
    let run = Listing(id: UUID(), sourceID: hall.id, stableKey: "run", title: "Invented Play",
      performers: "[\"Invented Performer\"]", startsAt: date(1), closesAt: date(3), rung: .model, capturedBy: .mac)
    let events = [event("match", "Invented Performer", start: date(2, 19, 30)),
      event("venue", "Dinner", start: date(2, 19), location: "Invented Hall"),
      event("outside", "Invented Play", start: date(4, 19))]
    let reaction = Reaction(id: UUID(), listingID: run.id, kind: .booked)
    let result = projection(.events(events), stay: stay(), listings: [run], reactions: [reaction], sources: [hall])
    #expect(result.days[1].events.first { $0.event.id == "match" }?.offer == .markBooked(run.id))
    #expect(result.days[1].events.first { $0.event.id == "venue" }?.matchedListingID == nil)
    #expect(result.days[3].events.first?.matchedListingID == nil)
    let linked = Reaction(id: reaction.id, listingID: run.id, kind: .booked, attendsAt: date(2, 19, 30))
    let current = stay()
    let plan = StayPlanProjection(stay: current, stays: [current], places: [], planItems: [], visits: [],
      listings: [run], sources: [hall], reactions: [linked], now: date(1), calendar: ny)
    let calendar = projection(.events([events[0]]), stay: current, listings: [run], reactions: [linked], sources: [hall])
    let rows = calendar.days[1].events
    #expect(rows.first?.offer == nil)
    let timeline = StayCalendarProjection.timelineRows(calendarEvents: rows, bookings: plan.days[1].bookings,
      places: [], on: date(2), calendar: ny)
    #expect(timeline.count == 1)
    #expect(plan.days[1].bookings.first?.listing.startsAt == date(2, 19, 30))
  }

  @Test func dateOnlyListingMatchesTitleButNotVenueAlone() {
    let current = stay()
    let hall = source(UUID(), "Invented Hall")
    let show = Listing(id: UUID(), sourceID: hall.id, stableKey: "show", title: "Invented Play",
      startsAt: date(2), rung: .model, capturedBy: .mac)
    let matching = event("match", "Invented Play", start: date(2, 19), location: "Invented Hall")
    let venueOnly = event("venue", "Dinner", start: date(2, 19), location: "Invented Hall")
    let rows = projection(.events([matching, venueOnly]), stay: current, listings: [show], reactions: [Reaction(id: UUID(), listingID: show.id, kind: .kept)],
      sources: [hall]).days[1].events
    #expect(rows.first { $0.event.id == "match" }?.matchedListingID == show.id)
    #expect(rows.first { $0.event.id == "venue" }?.matchedListingID == nil)
  }

  @Test func shownDatesIncludeOnlyListingsAndUnmatchedCalendarEventsFromStart() {
    func row(_ day: Int, matched: Bool = false) -> StayCalendarProjection.Row {
      StayCalendarProjection.Row(
        event: event("event-\(day)", "Event", start: date(day, 12)), start: date(day, 12),
        isAllDay: false, matchedListingID: matched ? UUID() : nil, matchedPlaceID: nil, offer: nil
      )
    }
    let calendarDays = [
      StayCalendarProjection.Day(date: date(4), events: [row(4, matched: true)]),
      StayCalendarProjection.Day(date: date(3), events: [row(3)]),
      StayCalendarProjection.Day(date: date(2), events: [row(2)]),
      StayCalendarProjection.Day(date: date(1), events: [row(1)]),
    ]
    let dates = StayCalendarProjection.shownDates(
      listingDays: [date(2), date(4)], calendarDays: calendarDays, from: date(2)
    )
    #expect(dates == [date(2), date(3), date(4)])
    #expect(StayCalendarProjection.shownDates(listingDays: [], calendarDays: [calendarDays[0]], from: date(1)).isEmpty)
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

  @Test func listingMatchesVenueRoomAndFirstPerformerAndTakesPrecedenceOverPlace() {
    let currentStay = stay()
    let sourceID = UUID()
    let venue = source(sourceID, "St. Ann's Warehouse")
    let listing = Listing(
      id: UUID(), sourceID: sourceID, stableKey: "show", title: "A little concert",
      performers: "[\"Sufjan Stevens\", \"Guest\"]", room: "Main Room", startsAt: date(2, 20),
      rung: .model, capturedBy: .mac
    )
    let kept = Reaction(id: UUID(), listingID: listing.id, kind: .kept)
    let lilia = Place(id: UUID(), householdID: currentStay.householdID, name: "Lilia", latitude: 40.7, longitude: -73.95)
    let sourceName = event("venue", "Show", start: date(2, 20), location: "St Anns Warehouse")
    let room = event("room", "Show", start: date(2, 20), location: "Main Room")
    let performer = event("performer", "Sufjan Stevens live", start: date(2, 20))
    let atVenuePlace = event("both", "Show at Lilia", start: date(2, 20), location: "St Anns Warehouse")

    let sourceMatched = projection(.events([sourceName]), stay: currentStay, listings: [listing], reactions: [kept], sources: [venue])
    let roomMatched = projection(.events([room]), stay: currentStay, listings: [listing], reactions: [kept])
    let performerMatched = projection(.events([performer]), stay: currentStay, listings: [listing], reactions: [kept])
    let listingWins = projection(
      .events([atVenuePlace]), stay: currentStay, places: [lilia], listings: [listing], reactions: [kept], sources: [venue]
    )

    #expect(sourceMatched.days[1].events.first?.matchedListingID == listing.id)
    #expect(roomMatched.days[1].events.first?.matchedListingID == listing.id)
    #expect(performerMatched.days[1].events.first?.matchedListingID == listing.id)
    #expect(listingWins.days[1].events.first?.offer == .markBooked(listing.id))
    #expect(listingWins.days[1].events.first?.matchedPlaceID == nil)
  }

  @Test func punctuationIsRemovedWhenMatchingPlaceName() {
    let currentStay = stay()
    let warehouse = Place(
      id: UUID(), householdID: currentStay.householdID, name: "St. Ann's Warehouse", latitude: 40.7, longitude: -73.95
    )
    let observed = event("warehouse", "St Anns Warehouse", start: date(2, 20))

    let result = projection(.events([observed]), stay: currentStay, places: [warehouse])

    #expect(result.days[1].events.first?.matchedPlaceID == warehouse.id)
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

    #expect(result.days[1].events.first?.matchedPlaceID == lilia.id)
    #expect(result.days[2].events.first(where: { $0.event.id == "geo" })?.matchedPlaceID == lilia.id)
    let ambiguousRow = result.days[2].events.first(where: { $0.event.id == "many" })
    #expect(ambiguousRow != nil)
    #expect(ambiguousRow?.matchedPlaceID == nil)
    #expect(ambiguousRow?.offer == nil)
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
    #expect(StayCalendarProjection.unavailableMessage(for: .noCalendarChosen) == "Choose a calendar in Settings to see it here")
    #expect(StayCalendarProjection.unavailableMessage(for: .calendarMissing) == "Choose a calendar in Settings to see it here")
    #expect(StayCalendarProjection.unavailableMessage(for: .noAccess) == "Allow calendar access in Settings")
    #expect(StayCalendarProjection.unavailableMessage(for: .failed("offline")) == "Can't read the calendar right now")
  }

  @Test func timelineMergesCalendarBookingsAndMealPlacesAndKeepsAllDayFirst() {
    let stay = stay()
    let sourceID = UUID()
    let lilia = Place(id: UUID(), householdID: stay.householdID, name: "Lilia", latitude: 0, longitude: 0)
    let lunch = StayPlanPlace(
      item: StayPlanItem(id: UUID(), stayID: stay.id, placeID: lilia.id, day: date(2), meal: .lunch),
      place: lilia, day: date(2), visit: nil
    )
    let listing = Listing(id: UUID(), sourceID: sourceID, stableKey: "show", title: "Jazz", startsAt: date(2, 11), rung: .model, capturedBy: .mac)
    let booking = WhatsOnItem(listing: listing, sourceName: "Room", reaction: nil, badge: nil)
    let allDayEvent = CalendarObservedEvent(
      id: "all-day", title: "Conference", temporal: .allDay(
        start: CalendarCivilDate(year: 2027, month: 2, day: 2)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 2, day: 3)!
      ), calendarTitle: "Shared"
    )
    let timedEvent = event("timed", "Lunch", start: date(2, 11))
    let allDayRow = StayCalendarProjection.Row(event: allDayEvent, start: nil, isAllDay: true, matchedListingID: nil, matchedPlaceID: nil, offer: nil)
    let timedRow = StayCalendarProjection.Row(event: timedEvent, start: date(2, 11), isAllDay: false, matchedListingID: nil, matchedPlaceID: nil, offer: nil)

    let timeline = StayCalendarProjection.timelineRows(
      calendarEvents: [timedRow, allDayRow], bookings: [booking], places: [lunch], on: date(2), calendar: ny
    )

    #expect(timeline.map { $0.id } == [
      "calendar|\(allDayRow.id)", "calendar|\(timedRow.id)",
      "booking|\(listing.id.uuidString)", "place|\(lunch.id.uuidString)"
    ])
  }
  @Test func recognizesReservationTitlesAndLocationEvidence() {
    let examples = [
      ("Dinner at Le Lézard for 2", "Le Lézard"), ("Brunch @ Orchard Room, party of 4", "Orchard Room"),
      ("Reservation: Halfmoon Noodle (2)", "Halfmoon Noodle"),
      ("Reservations – Orchard Room - Resy", "Orchard Room"),
      ("OpenTable: Le Lézard", "Le Lézard"), ("Halfmoon Noodle reservation", "Halfmoon Noodle"),
      ("Dinner at Orchard Room for 2 - Resy", "Orchard Room"),
    ]
    for (title, expected) in examples {
      #expect(StayCalendarProjection.reservationVenue(for: event(title, title, start: date(2, 19))) == expected)
    }
    let location = "Orchard Room\n123 Orchard Street"
    #expect(StayCalendarProjection.reservationVenue(for: event("a", "Dinner", start: date(2), location: location, notes: "Tock reservation")) == "Orchard Room")
    #expect(StayCalendarProjection.reservationVenue(for: event("b", "Dinner", start: date(2), location: location)) == nil)
    #expect(StayCalendarProjection.reservationVenue(for: event("c", "Dinner at Lunch", start: date(2))) == nil)
    #expect(StayCalendarProjection.reservationVenue(for: event("d", "Dinner Reservation", start: date(2), location: location)) == "Orchard Room")
    #expect(StayCalendarProjection.reservationVenue(for: event("e", "Drive to Woodstock", start: date(2), location: location)) == nil)
  }

  @Test func reservationMatchingUsesOrderedTiers() {
    let current = stay()
    let named = Place(id: UUID(), householdID: current.householdID, name: "Le Lézard", latitude: 40.7, longitude: -73.95, address: "12 Orchard Street, Brooklyn")
    let neighbor = Place(id: UUID(), householdID: current.householdID, name: "Orchard Room", latitude: 40.70036, longitude: -73.95)
    let longer = Place(id: UUID(), householdID: current.householdID, name: "Le Lézard Lounge", latitude: 40.71, longitude: -73.95)
    let examples = [
      event("named", "Dinner at Le Lézard", start: date(2, 19), location: "Orchard Room", latitude: 40.70036, longitude: -73.95),
      event("long", "Visit Le Lézard Lounge", start: date(2, 18)),
      event("address", "Appointment", start: date(2, 17), location: "12 Orchard St, Brooklyn"),
      event("near", "Appointment", start: date(2, 16), latitude: 40.6999, longitude: -73.95),
      event("far", "Appointment", start: date(2, 15), latitude: 40.70072, longitude: -73.95),
      event("unknown", "Dinner at Halfmoon Noodle", start: date(2, 14), latitude: 40.7, longitude: -73.95),
    ]
    let result = projection(.events(examples), stay: current, places: [named, neighbor, longer]).days[1].events
    func row(_ id: String) -> StayCalendarProjection.Row? { result.first { $0.event.id == id } }
    #expect(row("named")?.matchedPlaceID == named.id)
    #expect(row("long")?.matchedPlaceID == longer.id)
    #expect(row("address")?.matchedPlaceID == named.id)
    #expect(row("near")?.matchedPlaceID == named.id)
    // Test the 80 m boundary without a second nearby venue.
    let far = projection(.events([examples[4]]), stay: current, places: [named]).days[1].events.first
    #expect(far?.matchedPlaceID == nil)
    #expect(row("unknown")?.matchedPlaceID == nil)
    #expect(row("unknown")?.offer == .addPlace(venue: "Halfmoon Noodle"))
  }

  @Test func reservationVenueMatchesLongerPlaceNamesWithoutHidingAmbiguity() {
    let current = stay()
    func place(_ name: String) -> Place {
      Place(id: UUID(), householdID: current.householdID, name: name, latitude: 40.7, longitude: -73.95)
    }
    let noodle = place("Halfmoon Noodle Bar")
    let namedEvent = event("noodle", "Dinner at Halfmoon Noodle", start: date(2, 19))
    let matched = projection(.events([namedEvent]), stay: current, places: [noodle]).days[1].events.first
    #expect(matched?.matchedPlaceID == noodle.id)
    #expect(matched?.offer == nil)
    #expect(StayCalendarProjection.hasMatchingCandidate(event: namedEvent, places: [noodle], listings: [], sources: [], calendar: ny))
    let bothDirections = event("both", "Dinner at Halfmoon Noodle", start: date(2, 19), location: "Halfmoon Noodle Bar")
    let bothRow = projection(.events([bothDirections]), stay: current, places: [noodle]).days[1].events.first
    #expect(bothRow?.matchedPlaceID == noodle.id)

    let lezard = [place("Le Lézard"), place("Lézard Lounge")]
    let ambiguous = event("ambiguous", "Dinner at Lézard", start: date(2, 19))
    let ambiguousRow = projection(.events([ambiguous]), stay: current, places: lezard).days[1].events.first
    #expect(ambiguousRow?.matchedPlaceID == nil)
    #expect(ambiguousRow?.offer == nil)

    let short = event("short-venue", "Dinner at Orb", start: date(2, 19))
    let shortRow = projection(.events([short]), stay: current, places: [place("Orb Lounge")]).days[1].events.first
    #expect(shortRow?.matchedPlaceID == nil)
    #expect(shortRow?.offer == .addPlace(venue: "Orb"))
  }

  @Test func foldsEarliestEventAndLeavesDismissedReservationAsCalendar() {
    let current = stay()
    let place = Place(id: UUID(), householdID: current.householdID, name: "Orchard Room", latitude: 40.7, longitude: -73.95)
    let pin = StayPlanItem(id: UUID(), stayID: current.id, placeID: place.id, day: date(2), meal: .dinner)
    let early = event("early", "Dinner at Orchard Room", start: date(2, 19))
    let late = event("late", "Dinner at Orchard Room", start: date(2, 20))
    let before = event("before", "A walk", start: date(2, 18))
    let plan = StayPlanProjection(stay: current, stays: [current], places: [place], planItems: [pin], visits: [],
      listings: [], sources: [], reactions: [], now: date(1), calendar: ny)
    let projected = projection(.events([late, early, before]), stay: current, places: [place], planItems: [pin])
    let timeline = StayCalendarProjection.timelineRows(calendarEvents: projected.days[1].events, bookings: [],
      places: plan.days[1].places, allPlaces: [place], on: date(2), calendar: ny)
    #expect(timeline.count == 3)
    if case let .calendar(row) = timeline.first { #expect(row.event.id == "before") }
    else { Issue.record("Expected the walk before the reservation time") }
    if case let .place(_, folded) = timeline[1] { #expect(folded?.event.id == "early") }
    else { Issue.record("Expected folded place at the reservation time") }
    if case let .calendar(row) = timeline.last { #expect(row.event.id == "late") }
    else { Issue.record("Expected remaining calendar row") }
    let unpinned = projection(.events([early]), stay: current, places: [place])
    let reservation = StayCalendarProjection.timelineRows(calendarEvents: unpinned.days[1].events, bookings: [],
      places: [], allPlaces: [place], on: date(2), calendar: ny)
    if case .reservation = reservation.first {} else { Issue.record("Expected reservation") }
    let dismissed = projection(.events([early]), stay: current, places: [place],
      dismissed: [StayCalendarProjection.dismissalKey(for: early)])
    let plain = StayCalendarProjection.timelineRows(calendarEvents: dismissed.days[1].events, bookings: [],
      places: [], allPlaces: [place], on: date(2), calendar: ny)
    if case .calendar = plain.first {} else { Issue.record("Expected dismissed calendar event") }
  }

  @Test func foldsUnmealedPinnedPlaceAndLeavesItOutOfUnmealed() {
    let current = stay()
    let place = Place(id: UUID(), householdID: current.householdID, name: "Orchard Room", latitude: 40.7, longitude: -73.95)
    let pin = StayPlanItem(id: UUID(), stayID: current.id, placeID: place.id, day: date(2), meal: nil)
    let dinner = event("dinner", "Dinner at Orchard Room", start: date(2, 19))
    let plan = StayPlanProjection(stay: current, stays: [current], places: [place], planItems: [pin], visits: [],
      listings: [], sources: [], reactions: [], now: date(1), calendar: ny)
    let projected = projection(.events([dinner]), stay: current, places: [place], planItems: [pin])
    let timeline = StayCalendarProjection.timelineRows(calendarEvents: projected.days[1].events, bookings: [],
      places: plan.days[1].places, allPlaces: [place], on: date(2), calendar: ny)
    #expect(timeline.count == 1)
    if case let .place(planned, folded) = timeline.first {
      #expect(planned.place.id == place.id)
      #expect(folded?.event.id == "dinner")
    } else { Issue.record("Expected the unmealed place folded at the reservation time") }
    #expect(StayCalendarProjection.unmealedPlaces(plan.days[1].places, timeline: timeline).isEmpty)

    let alone = StayCalendarProjection.timelineRows(calendarEvents: [], bookings: [],
      places: plan.days[1].places, allPlaces: [place], on: date(2), calendar: ny)
    #expect(alone.isEmpty)
    #expect(StayCalendarProjection.unmealedPlaces(plan.days[1].places, timeline: alone).map(\.place.id) == [place.id])
  }

  @Test func foldsBookedListingIntoOneTimelineRow() {
    let current = stay()
    let listing = Listing(id: UUID(), sourceID: UUID(), stableKey: "show", title: "Orchard Room show",
      startsAt: date(2, 20), rung: .model, capturedBy: .mac)
    let reaction = Reaction(id: UUID(), listingID: listing.id, kind: .booked)
    let observed = event("booked", "Orchard Room show", start: date(2, 20))
    let plan = StayPlanProjection(stay: current, stays: [current], places: [], planItems: [], visits: [],
      listings: [listing], sources: [], reactions: [reaction], now: date(1), calendar: ny)
    let duplicate = event("duplicate", "Orchard Room show", start: date(2, 20))
    let projected = projection(.events([observed, duplicate]), stay: current, listings: [listing], reactions: [reaction])
    let timeline = StayCalendarProjection.timelineRows(calendarEvents: projected.days[1].events,
      bookings: plan.days[1].bookings, places: [], on: date(2), calendar: ny)
    #expect(timeline.count == 1)
    if case let .booking(item, folded) = timeline.first {
      #expect(item.listing.id == listing.id)
      #expect(["booked", "duplicate"].contains(folded?.event.id ?? ""))
    } else { Issue.record("Expected folded booking") }
  }

  @Test func nameSubstringAndStreetNumberRules() {
    let current = stay()
    let short = Place(id: UUID(), householdID: current.householdID, name: "Orchard", latitude: 0, longitude: 0)
    let long = Place(id: UUID(), householdID: current.householdID, name: "Orchardroom", latitude: 0, longitude: 0)
    let street = Place(id: UUID(), householdID: current.householdID, name: "Halfmoon Noodle", latitude: 0, longitude: 0,
      address: "5th Avenue, Brooklyn")
    let names = event("names", "Visit Orchardroom", start: date(2), location: "Orchard, Brooklyn")
    let address = event("address", "Appointment", start: date(2), location: "99 5th Ave, Brooklyn")
    let result = projection(.events([names, address]), stay: current, places: [short, long, street]).days[1].events
    #expect(result.first { $0.event.id == "names" }?.matchedPlaceID == long.id)
    #expect(result.first { $0.event.id == "address" }?.matchedPlaceID == nil)
  }

  @Test func aTimedEventIsAPlainRowAndATwoDayEventLeadsEachOfItsDays() {
    let current = stay()
    let place = Place(id: UUID(), householdID: current.householdID, name: "Orchard Room", latitude: 0, longitude: 0)
    let pins = [2, 3].map { day in
      StayPlanItem(id: UUID(), stayID: current.id, placeID: place.id, day: date(day), meal: .breakfast)
    }
    let dentist = event("dentist", "Dentist", start: date(2, 9))
    let twoDays = CalendarObservedEvent(
      id: "two-days", title: "Conference", temporal: .allDay(
        start: CalendarCivilDate(year: 2027, month: 2, day: 2)!,
        endExclusive: CalendarCivilDate(year: 2027, month: 2, day: 4)!
      ), calendarTitle: "Shared"
    )
    let result = projection(.events([dentist, twoDays]), stay: current, places: [place], planItems: pins)
    let plan = StayPlanProjection(stay: current, stays: [current], places: [place], planItems: pins, visits: [],
      listings: [], sources: [], reactions: [], now: date(1), calendar: ny)

    for index in [1, 2] {
      let timeline = StayCalendarProjection.timelineRows(calendarEvents: result.days[index].events, bookings: [],
        places: plan.days[index].places, allPlaces: [place], on: result.days[index].date, calendar: ny)
      if case let .calendar(row) = timeline.first { #expect(row.event.id == "two-days") }
      else { Issue.record("Expected the all-day event at the top of the day") }
    }
    let row = result.days[1].events.first { $0.event.id == "dentist" }
    #expect(row != nil)
    #expect(row?.matchedPlaceID == nil)
    #expect(row?.matchedListingID == nil)
    #expect(row?.offer == nil)
  }

}
