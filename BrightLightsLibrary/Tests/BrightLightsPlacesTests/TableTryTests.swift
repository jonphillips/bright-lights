import BookingWindowKit
import BrightLightsPlaces
import BrightLightsSchema
import CalendarKit
import Dependencies
import DependenciesTestSupport
import Foundation
import OpeningHoursKit
import SQLiteData
import Testing

/// Fixture dates: Sunday Mar 14 2027 is the arrival, and clocks go forward that morning.
@Suite struct TableTryTests {
  @Test func nightsRunFromArrivalToTheNightBeforeDeparture() throws {
    let now = date("2027-01-01T12:00:00-05:00")
    let place = place()
    let arrival = date("2027-03-14T00:00:00-05:00")
    let departure = date("2027-03-17T00:00:00-04:00")
    for stayDeparture in [StayDeparture.booked(departure), .tentative(departure)] {
      let tableTry = try #require(TableTry(place: place, stay: stay(departure: stayDeparture), now: now))
      #expect(tableTry.upcomingDays(now: now) == [
        arrival, date("2027-03-15T00:00:00-04:00"), date("2027-03-16T00:00:00-04:00"),
      ])
    }
    let open = try #require(TableTry(place: place, stay: stay(departure: .open), now: now))
    #expect(open.upcomingDays(now: now).count == 7)
    #expect(open.upcomingDays(now: now).last == date("2027-03-20T00:00:00-04:00"))
    let oneNight = try #require(TableTry(place: place, stay: stay(departure: .booked(arrival)), now: now))
    #expect(oneNight.upcomingDays(now: now) == [arrival])
  }

  @Test func aStayKeepsItsTryThroughTheLastNightOnly() {
    let stay = stay(departure: .booked(date("2027-03-16T00:00:00-04:00")))
    #expect(TableTry(place: place(), stay: stay, now: date("2027-03-15T23:00:00-04:00")) != nil)
    #expect(TableTry(place: place(), stay: stay, now: date("2027-03-16T08:00:00-04:00")) == nil)
  }

  @Test func closedWeekdaysAndSeasonsDropNightsAndUnknownHoursDoNot() throws {
    let now = date("2027-01-01T12:00:00-05:00")
    let stay = stay(departure: .booked(date("2027-03-17T00:00:00-04:00")))
    let unknown = try #require(TableTry(place: place(), stay: stay, now: now))
    #expect(unknown.upcomingDays(now: now).count == 3)

    var closedMondays = place()
    closedMondays.hours = PlaceHours(
      hours: WeeklyHours(days: [.closed]), source: .hand, readAt: now)
    let tableTry = try #require(TableTry(place: closedMondays, stay: stay, now: now))
    #expect(tableTry.upcomingDays(now: now) == [
      date("2027-03-14T00:00:00-05:00"), date("2027-03-16T00:00:00-04:00"),
    ])

    var seasonal = place()
    seasonal.when = .yearly(from: MonthDay(month: 3, day: 16), to: MonthDay(month: 9, day: 30))
    let inSeason = try #require(TableTry(place: seasonal, stay: stay, now: now))
    #expect(inSeason.upcomingDays(now: now) == [date("2027-03-16T00:00:00-04:00")])
  }

  @Test func theSwitchHasNoEffectWithoutARuleOrWhenThePlaceIsOut() {
    let now = date("2027-01-01T12:00:00-05:00")
    let stay = stay()
    #expect(TableTry(place: place(rule: nil), stay: stay, now: now) == nil)
    #expect(TableTry(place: place(trying: false), stay: stay, now: now) == nil)
    #expect(TableTry(place: place(standing: .notForUs), stay: stay, now: now) == nil)
    #expect(TableTry(place: place(walkInOnly: true), stay: stay, now: now) == nil)
    #expect(TableTry(place: place(), stay: self.stay(householdID: UUID()), now: now) == nil)
  }

  @Test func daysAheadOpensEachNightAndMonthlyOpensThemTogether() throws {
    let now = date("2027-01-01T12:00:00-05:00")
    let thirtyDays = try #require(TableTry(place: place(), stay: stay(), now: now))
    guard case let .opens(nights) = thirtyDays.booking else { Issue.record("expected moments"); return }
    #expect(nights.map(\.opensAt) == [
      date("2027-02-12T09:00:00-05:00"), date("2027-02-13T09:00:00-05:00"),
    ])
    #expect(thirtyDays.nextOpening(now: now)?.days == [nights[0].day])

    let monthly = try #require(TableTry(
      place: place(rule: .monthly(dayOfMonth: 1, monthsAhead: 1, releaseTime: LocalTime(hour: 10, minute: 0))),
      stay: stay(), now: now))
    let next = try #require(monthly.nextOpening(now: now))
    #expect(next.opensAt == date("2027-02-01T10:00:00-05:00"))
    #expect(next.days.count == 2)
  }

  @Test func aRuleWithoutATimeUsesTheMealThePlaceServes() throws {
    let now = date("2027-01-01T12:00:00-05:00")
    for (meals, hour) in [(Meals([.lunch, .dinner]), "19"), (Meals(), "19"), (Meals([.lunch]), "12")] {
      let tableTry = try #require(TableTry(
        place: place(rule: .daysAhead(30, releaseTime: nil), meals: meals), stay: stay(), now: now))
      #expect(tableTry.nextOpening(now: now)?.opensAt == date("2027-02-12T\(hour):00:00-05:00"))
    }
  }

  @Test func comingUpSaysTheNextNightAndWhatIsAlreadyOpen() throws {
    let now = date("2027-02-12T12:00:00-05:00")
    let locale = Locale(identifier: "en_US_POSIX")
    let newYork = try #require(TimeZone(identifier: "America/New_York"))
    let tableTry = try #require(TableTry(place: place(), stay: stay(), now: now))
    let summary = tableTry.openingSummary(now: now, deviceTimeZone: newYork, locale: locale)
    #expect(summary.hasPrefix("Mon Mar 15 opens Sat, Feb 13"))
    let line = try #require(
      BookingRowText.opening(tableTry, now: now, deviceTimeZone: newYork, locale: locale))
    // Times are set with a narrow no-break space before AM and PM.
    #expect(line.replacingOccurrences(of: "\u{202F}", with: " ") == "Saturday 9:00 AM · for Mon, Mar 15")
    #expect(BookingRowText.openNow(tableTry, now: now) == "Sun Mar 14")
    #expect(tableTry.comingUpDetail(now: now) == "Open now: Sun Mar 14")

    let later = date("2027-02-14T12:00:00-05:00")
    #expect(BookingRowText.openNow(tableTry, now: later) == "Sun Mar 14–Mon Mar 15")
    #expect(tableTry.comingUpDetail(now: later) == "Open now")

    let anyTime = try #require(TableTry(place: place(rule: .anyTime), stay: stay(), now: now))
    #expect(anyTime.nextOpening(now: now) == nil)
    #expect(anyTime.comingUpDetail(now: now) == "Book any time")
  }

  @Test func aTryWithANightOpenIsInOpenNowWhileALaterNightWaits() throws {
    let now = date("2027-02-12T12:00:00-05:00")
    let openings = StayOpenings(places: [place()], stays: [stay()], planItems: [], outcomes: [], now: now)
    let rows = PossibleBookings(ComingUpBookings(openings, now: now),
      deadlines: WhatsOnProjection(listings: [], sources: [], stays: [], reactions: [], now: now,
        calendar: Calendar(identifier: .gregorian)).deadlines, now: now)
    #expect(rows.opening.count == 1)
    #expect(rows.openNow.count == 1)
    guard case let .table(open) = rows.openNow.first else { Issue.record("expected the try"); return }
    #expect(BookingRowText.openNow(open, now: now) == "Sun Mar 14")
  }

  @Test func aReleaseNamesOnlyTheNightsItOpens() throws {
    let now = date("2027-01-01T12:00:00-05:00")
    var closedMondays = place(rule: .monthly(dayOfMonth: 1, monthsAhead: 1, releaseTime: LocalTime(hour: 10, minute: 0)))
    closedMondays.hours = PlaceHours(hours: WeeklyHours(days: [.closed]), source: .hand, readAt: now)
    let tableTry = try #require(TableTry(place: closedMondays,
      stay: stay(departure: .booked(date("2027-03-17T00:00:00-04:00"))), now: now))
    let newYork = try #require(TimeZone(identifier: "America/New_York"))
    let line = try #require(BookingRowText.opening(tableTry, now: now, deviceTimeZone: newYork,
      locale: Locale(identifier: "en_US_POSIX")))
    #expect(line.hasSuffix("· for Sun, Mar 14 and Tue, Mar 16"))
  }

  @Test func oneSourceForEachStayAndPlace() throws {
    let now = date("2027-01-01T12:00:00-05:00")
    let trying = place(), plain = place(trying: false)
    let stay = stay()
    func openings(_ place: Place, pinnedOn day: Date?? = nil, outcome: TableOutcomeKind? = nil) -> StayOpenings {
      let pin = day.map { StayPlanItem(id: UUID(), stayID: stay.id, placeID: place.id, day: $0, meal: .dinner) }
      let row = outcome.map {
        TableOutcome(id: UUID(), stayID: stay.id, placeID: place.id, outcome: $0, createdAt: now, updatedAt: now)
      }
      return StayOpenings(places: [place], stays: [stay], planItems: [pin].compactMap { $0 },
        outcomes: [row].compactMap { $0 }, now: now)
    }
    let day = date("2027-03-15T00:00:00-04:00")

    // An outcome of either kind: nothing.
    for outcome in [TableOutcomeKind.booked, .skipped] {
      let settled = openings(trying, pinnedOn: day, outcome: outcome)
      #expect(settled.pinned.isEmpty && settled.tries.isEmpty)
    }
    // A pin with a day: its own opening, and no try.
    let dated = openings(trying, pinnedOn: day)
    #expect(dated.pinned.map(\.scope) == [.day(day)])
    #expect(dated.tries.isEmpty)
    // The switch: a try, and a pin without a day adds nothing.
    for switched in [openings(trying), openings(trying, pinnedOn: .some(nil))] {
      #expect(switched.pinned.isEmpty)
      #expect(switched.tries.map(\.id) == ["\(trying.id.uuidString):\(stay.id.uuidString)"])
    }
    // A pin without a day and no switch: the onward opening.
    let onward = openings(plain, pinnedOn: .some(nil))
    #expect(onward.tries.isEmpty)
    #expect(onward.pinned.map(\.scope) == [.onward(stay.arrivesOn)])
    #expect(onward.pinned.map(\.id) == ["\(plain.id.uuidString):\(stay.id.uuidString)"])
  }

  @Test func aPinnedDayLeavesTheTriesOnceItHasPassed() {
    let trying = place(), plain = place(trying: false)
    let stay = stay(departure: .booked(date("2027-03-18T00:00:00-04:00")))
    let day = date("2027-03-15T00:00:00-04:00")
    let pins = [trying, plain].map { StayPlanItem(id: UUID(), stayID: stay.id, placeID: $0.id, day: day) }
    func triedPins(_ now: Date) -> [Place.ID] {
      StayOpenings(places: [trying, plain], stays: [stay], planItems: pins, outcomes: [], now: now)
        .triedPins(now: now).map(\.place.id)
    }
    #expect(triedPins(date("2027-03-15T23:00:00-04:00")) == [trying.id])
    #expect(triedPins(date("2027-03-16T08:00:00-04:00")).isEmpty)
  }

  @Test func aStayAddedOrMovedChangesTheTriesWithNothingWritten() {
    let now = date("2027-01-01T12:00:00-05:00")
    let place = place()
    var first = stay()
    func nights(_ stays: [Stay]) -> [[Date]] {
      StayOpenings(places: [place], stays: stays, planItems: [], outcomes: [], now: now).tries
        .map { $0.upcomingDays(now: now) }
    }
    #expect(nights([first]).count == 1)
    let added = stay(arrivesOn: date("2027-04-10T00:00:00-04:00"), departure: .open)
    #expect(nights([first, added]).count == 2)
    first.departure = .booked(date("2027-03-18T00:00:00-04:00"))
    #expect(nights([first])[0].count == 4)
  }

  @Test func theCalendarHasOneEventAtTheFirstNightsOpening() throws {
    let now = date("2027-01-01T12:00:00-05:00")
    let tableTry = try #require(TableTry(place: place(), stay: stay(), now: now))
    let events = BookingCalendarPlan.desired(openings: [], tries: [tableTry], now: now)
    #expect(events.map(\.title) == ["Book Cafe Sample (for Sun Mar 14)"])
    #expect(events.map(\.start) == [date("2027-02-12T09:00:00-05:00")])
    #expect(events.map(\.key) == [tableTry.id])
    #expect(events.first?.notes?.contains("Other nights open after this. See Possible Bookings.") == true)
    #expect(events.first?.notes?.hasSuffix("\n\n\(BookingCalendarPlan.marker)") == true)

    let together = try #require(TableTry(
      place: place(rule: .monthly(dayOfMonth: 1, monthsAhead: 1, releaseTime: nil)), stay: stay(), now: now))
    let one = BookingCalendarPlan.desired(openings: [], tries: [together], now: now)
    #expect(one.first?.notes?.contains("Other nights") == false)

    // The first night's opening has passed, though the next night's hasn't: no event.
    let after = date("2027-02-12T12:00:00-05:00")
    let passed = try #require(TableTry(place: place(), stay: stay(), now: after))
    #expect(passed.nextOpening(now: after) != nil)
    #expect(BookingCalendarPlan.desired(openings: [], tries: [passed], now: after).isEmpty)
  }

  @Test func comingUpChoosesTheFirstWaitingStayAndRevealsTheNext() throws {
    let now = date("2027-01-01T12:00:00-05:00")
    let place = place()
    let stays = [
      stay(),
      stay(arrivesOn: date("2027-03-20T00:00:00-04:00"), departure: .booked(date("2027-03-22T00:00:00-04:00"))),
      stay(arrivesOn: date("2027-03-25T00:00:00-04:00"), departure: .booked(date("2027-03-27T00:00:00-04:00"))),
    ]
    func rows(_ stays: [Stay], at date: Date) -> ComingUpBookings {
      ComingUpBookings(StayOpenings(places: [place], stays: stays, planItems: [], outcomes: [], now: date), now: date)
    }
    #expect(rows(Array(stays.reversed()), at: now).waiting.map(\.arrival) == [stays[0].arrivesOn])
    let settled = TableOutcome(id: UUID(), stayID: stays[0].id, placeID: place.id, outcome: .skipped,
      createdAt: now, updatedAt: now)
    let promoted = ComingUpBookings(StayOpenings(places: [place], stays: stays, planItems: [], outcomes: [settled], now: now), now: now)
    #expect(promoted.waiting.map(\.arrival) == [stays[1].arrivesOn])
    let partial = rows(stays, at: date("2027-02-12T12:00:00-05:00"))
    #expect(partial.waiting.count == 1)
    #expect(partial.openTables.contains { $0.stay.id == stays[0].id } == false)
  }

  @Test func comingUpKeepsOpenPinsAndChoosesEarlierStayForMonthlyTies() throws {
    let now = date("2027-01-01T12:00:00-05:00")
    let plain = place(trying: false)
    let first = stay()
    let second = stay(arrivesOn: date("2027-03-20T00:00:00-04:00"), departure: .open)
    let pins = [first, second].map { StayPlanItem(id: UUID(), stayID: $0.id, placeID: plain.id, day: nil) }
    let afterFirst = date("2027-02-12T12:00:00-05:00")
    let rows = ComingUpBookings(StayOpenings(places: [plain], stays: [first, second], planItems: pins,
      outcomes: [], now: afterFirst), now: afterFirst)
    #expect(rows.openPins.map(\.stay.id) == [first.id])
    #expect(rows.waiting.map(\.arrival) == [second.arrivesOn])

    let monthly = place(rule: .monthly(dayOfMonth: 1, monthsAhead: 1, releaseTime: nil))
    let tied = ComingUpBookings(StayOpenings(places: [monthly], stays: [second, first], planItems: [],
      outcomes: [], now: now), now: now)
    #expect(tied.waiting.map(\.arrival) == [first.arrivesOn])
  }

  @Test func aPinAndTryShareOneWaitingSlotAndTheEarlierStayWinsATie() throws {
    let now = date("2027-01-01T12:00:00-05:00")
    let place = place(rule: .monthly(dayOfMonth: 1, monthsAhead: 1, releaseTime: nil))
    let first = stay()
    let second = stay(arrivesOn: date("2027-03-20T00:00:00-04:00"), departure: .open)
    let pin = StayPlanItem(id: UUID(), stayID: second.id, placeID: place.id, day: second.arrivesOn, meal: .dinner)
    let openings = StayOpenings(places: [place], stays: [second, first], planItems: [pin], outcomes: [], now: now)
    let rows = ComingUpBookings(openings, now: now)
    #expect(rows.waiting.count == 1)
    #expect(rows.waiting.first?.arrival == first.arrivesOn)
    let opening = try #require(openings.pinned.first)
    #expect(BookingCalendarPlan.event(for: opening) == BookingCalendarPlan.desired(openings: [opening], now: now).first)
  }

  @Test func aPartialTryRemainsBookableWhenAnotherStayWinsTheWaitingSlot() throws {
    let now = date("2027-02-12T20:00:00-05:00")
    let place = place(rule: .daysAhead(30, releaseTime: nil))
    let first = stay()
    let second = stay(arrivesOn: date("2027-03-15T00:00:00-04:00"), departure: .open)
    let pin = StayPlanItem(id: UUID(), stayID: second.id, placeID: place.id,
      day: second.arrivesOn, meal: .lunch)
    let rows = ComingUpBookings(StayOpenings(places: [place], stays: [first, second], planItems: [pin],
      outcomes: [], now: now), now: now)
    #expect(rows.waiting.first?.arrival == second.arrivesOn)
    #expect(rows.openTables.map(\.stay.id) == [first.id])
    #expect(rows.openTables.first?.openDays(now: now).count == 1)
  }

  @Test func editorUsesFirstRemainingNightOfMonthlyRelease() throws {
    let now = date("2027-03-15T08:00:00-04:00")
    let release = LocalDateTime(date: LocalDate(year: 2027, month: 3, day: 15),
      time: LocalTime(hour: 9, minute: 0)!)
    let visit = stay(departure: .booked(date("2027-03-17T00:00:00-04:00")))
    let table = try #require(TableTry(place: place(rule: .fixedDate(release)), stay: visit, now: now))
    let next = try #require(table.nextOpening(now: now))
    let event = try #require(BookingCalendarPlan.event(for: table, opensAt: next.opensAt, now: now))
    #expect(event.title == "Book Cafe Sample (for Mon Mar 15)")
  }

  @Test func calendarMarksRequireTheMarkerTitleAndTime() throws {
    let now = date("2027-01-01T12:00:00-05:00")
    let table = try #require(TableTry(place: place(), stay: stay(), now: now))
    let event = try #require(BookingCalendarPlan.desired(openings: [], tries: [table], now: now).first)
    #expect(BookingCalendarPlan.event(for: table, opensAt: event.start, now: now) == event)
    func observed(title: String, start: Date, notes: String?) -> CalendarObservedEvent {
      CalendarObservedEvent(id: "test", title: title, notes: notes, startDate: start, endDate: event.end, isAllDay: false,
        calendarTitle: "Test")
    }
    let valid = observed(title: event.title, start: event.start, notes: event.notes)
    #expect(ComingUpBookings.isOnCalendar(event, among: [valid]))
    #expect(ComingUpBookings.isOnCalendar(event, among: [
      observed(title: event.title, start: event.start, notes: BookingCalendarPlan.marker + "\nExtra notes")
    ]))
    for invalid in [
      observed(title: "Other", start: event.start, notes: event.notes),
      observed(title: event.title, start: event.start.addingTimeInterval(1), notes: event.notes),
      observed(title: event.title, start: event.start, notes: nil),
    ] {
      #expect(!ComingUpBookings.isOnCalendar(event, among: [invalid]))
    }
  }

  private func place(
    rule: BookingWindowRule? = .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)),
    trying: Bool = true, standing: PlaceStanding = .toTry(.normal), meals: Meals = Meals([.dinner]),
    walkInOnly: Bool = false
  ) -> Place {
    tableFixturePlace(rule: rule, trying: trying, standing: standing, meals: meals, walkInOnly: walkInOnly)
  }

  private func stay(
    householdID: UUID = tableFixtureHouseholdID, arrivesOn: Date? = nil, departure: StayDeparture? = nil
  ) -> Stay {
    Stay(id: UUID(), householdID: householdID, arrivesOn: arrivesOn ?? date("2027-03-14T00:00:00-05:00"),
      departure: departure ?? .booked(date("2027-03-16T00:00:00-04:00")))
  }
}

/// Got it and Not this time, from the written outcome to the calendar.
@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct TableSettlementCalendarTests {
  @Dependency(\.defaultDatabase) var database

  @Test(arguments: [TableOutcomeKind.booked, .skipped])
  func settlingAStayRemovesItsFutureEvent(kind: TableOutcomeKind) async throws {
    let now = date("2027-01-01T12:00:00-05:00")
    let household = Household(id: tableFixtureHouseholdID)
    let place = tableFixturePlace()
    let stay = Stay(id: UUID(), householdID: household.id, arrivesOn: date("2027-03-14T00:00:00-05:00"),
      departure: .booked(date("2027-03-16T00:00:00-04:00")))
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Stay.insert { Stay.Draft(stay) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    func desired() async throws -> [AppEvent] {
      try await database.read { db in
        let openings = StayOpenings(
          places: try Place.fetchAll(db), stays: try Stay.fetchAll(db), planItems: try StayPlanItem.fetchAll(db),
          outcomes: try TableOutcome.fetchAll(db), now: now)
        return BookingCalendarPlan.desired(openings: openings.pinned, tries: openings.tries, now: now)
      }
    }
    let event = try #require(try await desired().first)
    try await database.write { db in
      switch kind {
      case .booked:
        try TableOperations.gotIt(placeID: place.id, stayID: stay.id, day: stay.arrivesOn, meal: .dinner,
          now: now, in: db)
      case .skipped:
        try TableOperations.skip(placeID: place.id, stayID: stay.id, now: now, in: db)
      }
    }
    let after = try await desired()
    #expect(after.isEmpty)
    let existing = AppEventStored(identifier: "event", calendarID: "home", title: event.title,
      start: event.start, end: event.end, url: event.url, notes: event.notes, alarmOffsets: event.alarmOffsets)
    let plan = AppEventPlan.make(desired: after, storedIdentifiers: [event.key: "event"],
      observed: ["event": existing], calendarID: "home", now: now)
    #expect(plan.mutations == [.remove(key: event.key, identifier: "event")])
  }

  @Test func gotItStartsOnAPinnedDayElseTheFirstNightThatCanBeBooked() {
    let now = date("2027-02-13T12:00:00-05:00")
    let place = tableFixturePlace(meals: Meals([.lunch, .dinner]))
    let stay = Stay(id: UUID(), householdID: place.householdID, arrivesOn: date("2027-03-14T00:00:00-05:00"),
      departure: .booked(date("2027-03-17T00:00:00-04:00")))
    let draft = GotItDraft(place: place, stay: stay, pin: nil, now: now)
    #expect(draft.nights.count == 3)
    #expect(draft.night == date("2027-03-14T00:00:00-05:00"))
    #expect(draft.meals == [.lunch, .dinner])
    #expect(draft.meal == .dinner)

    let departureDay = date("2027-03-17T00:00:00-04:00")
    let pin = StayPlanItem(id: UUID(), stayID: stay.id, placeID: place.id, day: departureDay, meal: .lunch)
    let pinned = GotItDraft(place: place, stay: stay, pin: pin, now: now)
    #expect(pinned.night == departureDay)
    #expect(pinned.nights.count == 4)
    #expect(pinned.meal == .lunch)

    let latePin = StayPlanItem(id: UUID(), stayID: stay.id, placeID: place.id, day: departureDay, meal: .lateNight)
    let unlisted = GotItDraft(place: place, stay: stay, pin: latePin, now: now)
    #expect(unlisted.meals == [.lunch, .dinner, .lateNight])
    #expect(unlisted.meal == .lateNight)

    let oneMeal = GotItDraft(place: tableFixturePlace(), stay: stay, pin: nil, now: now)
    #expect(oneMeal.meals.isEmpty)
    #expect(oneMeal.meal == .dinner)
  }
}

private let tableFixtureHouseholdID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!

private func tableFixturePlace(
  rule: BookingWindowRule? = .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)),
  trying: Bool = true, standing: PlaceStanding = .toTry(.normal), meals: Meals = Meals([.dinner]),
  walkInOnly: Bool = false
) -> Place {
  let now = date("2027-01-01T12:00:00-05:00")
  let window = rule.map {
    PlaceBookingWindow(rule: $0, timeZoneID: "America/New_York", source: .hand, sourceURL: nil, quote: nil, foundAt: now)
  }
  let facts = PlaceFacts(bookingWindow: window, dossier: PlaceDossier(walkInOnly: walkInOnly))!
  return Place(id: UUID(), householdID: tableFixtureHouseholdID, name: "Cafe Sample", latitude: 40.7,
    longitude: -73.9, kind: .food, meals: meals, standing: standing, facts: facts,
    triesForTableSince: trying ? now : nil)
}

private func date(_ value: String) -> Date {
  ISO8601DateFormatter().date(from: value)!
}
