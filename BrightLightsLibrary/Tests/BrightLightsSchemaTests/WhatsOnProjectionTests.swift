import Foundation
@testable import BrightLightsSchema
import Testing

@Suite
struct WhatsOnProjectionTests {
  private var ny: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
    ny.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
  }

  private func listing(_ title: String, start: Date, close: Date? = nil, sourceID: UUID = UUID(), status: ListingStatus = .listed, onSale: Date? = nil) -> Listing {
    Listing(id: UUID(), sourceID: sourceID, stableKey: title, title: title, onSaleAt: onSale, startsAt: start, closesAt: close, status: status, rung: .model, capturedBy: .mac)
  }

  @Test func dateOnlyShowsLastThroughTheirNewYorkDay() {
    let day = date(2027, 3, 14)
    let sourceID = UUID()
    let unknown = listing("Date only", start: day, sourceID: sourceID)
    let timed = listing("Timed", start: date(2027, 3, 14, 10), sourceID: sourceID)
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: day, departure: .booked(day))
    let source = Source(id: sourceID, householdID: UUID(), registryID: "sample", name: "Venue", type: "venue",
      priority: "", area: "", mode: .manual, method: "", listingURL: "https://example.com", registeredHosts: "[]", cadence: "")
    let late = date(2027, 3, 14, 23)
    let kept = Reaction(id: UUID(), listingID: unknown.id, kind: .kept)
    let projection = WhatsOnProjection(listings: [unknown, timed], sources: [source], stays: [stay], reactions: [kept], now: late, calendar: ny)
    #expect(projection.whileHere.group?.days.flatMap(\.items).map(\.listing.title) == ["Date only"])
    #expect(projection.showEverythingByWeek.flatMap(\.days).flatMap(\.items).map(\.listing.title).contains("Date only"))
    #expect(WhatsOnProjection.isOn(unknown, at: late, calendar: ny))
    #expect(!WhatsOnProjection.isOn(unknown, at: date(2027, 3, 15), calendar: ny))
    let run = listing("Run", start: date(2027, 3, 12), close: day, sourceID: sourceID)
    #expect(WhatsOnProjection.isOn(run, at: late, calendar: ny))
    let review = NewProjection(listings: [unknown, run], sources: [source], reactions: [], tasteRecordIDs: [], now: late)
    #expect(review.total == 2)
    let after = NewProjection(listings: [unknown, run], sources: [source], reactions: [], tasteRecordIDs: [], now: date(2027, 3, 15))
    #expect(after.total == 0)
  }

  @Test func bookedTentativeAndOpenStayBoundaries() {
    let today = date(2027, 3, 10, 12)
    let booked = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 10), departure: .booked(date(2027, 3, 12)))
    let tentative = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 10), departure: .tentative(date(2027, 3, 12)))
    let open = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 10), departure: .open)
    let bookedResult = WhatsOnProjection(listings: [], sources: [], stays: [booked], reactions: [], now: today, calendar: .current)
    let openResult = WhatsOnProjection(listings: [], sources: [], stays: [open], reactions: [], now: today, calendar: .current)
    #expect(bookedResult.whileHere.group?.stay?.departureKind == .booked)
    #expect(openResult.whileHere.group?.stay?.departureKind == .open)
    #expect(StayRules.departureDate(tentative.departure, arrival: tentative.arrivesOn, calendar: ny) == date(2027, 3, 12))
  }

  @Test func coveredAggregatorVenueIsHiddenFromWhatsOn() {
    let now = date(2027, 3, 10, 12)
    let household = UUID()
    let aggregator = Source(id: UUID(), householdID: household, registryID: "omr", name: "OMR", type: "aggregator",
      priority: "core", area: "NYC", mode: .manual, method: "browser", listingURL: "https://example.com",
      registeredHosts: "[]", cadence: "weekly")
    let venue = Source(id: UUID(), householdID: household, registryID: "steel", name: "Brooklyn Steel", type: "venue",
      priority: "core", area: "NYC", mode: .automated, method: "feed", listingURL: "https://steel.example",
      registeredHosts: "[]", cadence: "weekly")
    var covered = listing("Covered", start: date(2027, 3, 12), sourceID: aggregator.id)
    covered.room = "Brooklyn Steel"
    let projection = WhatsOnProjection(listings: [covered], sources: [aggregator, venue], stays: [], reactions: [], now: now, calendar: ny)
    #expect(projection.showEverythingByWeek.isEmpty)
    #expect(projection.deadlines.onSale.isEmpty)
  }

  @Test func outsideVisitsIncludesKeptUpcomingListingsNotShownByAStay() {
    let now = date(2027, 3, 10, 12)
    let household = UUID()
    let source = Source(id: UUID(), householdID: household, registryID: "venue", name: "Imaginary Hall", type: "venue",
      priority: "", area: "", mode: .manual, method: "", listingURL: "https://example.invalid", registeredHosts: "[]", cadence: "")
    let stay = Stay(id: UUID(), householdID: household, arrivesOn: date(2027, 3, 20), departure: .tentative(date(2027, 3, 22)))
    let kept = listing("Kept", start: date(2027, 3, 15), sourceID: source.id)
    let interested = listing("Interested", start: date(2027, 3, 25), sourceID: source.id)
    let booked = listing("Booked", start: date(2027, 7, 1), sourceID: source.id, onSale: date(2027, 3, 11))
    let coveredExtraDay = listing("Extra day", start: date(2027, 3, 23), sourceID: source.id)
    let coveringRun = listing("Covering run", start: date(2027, 3, 1), close: date(2027, 3, 20), sourceID: source.id)
    let noReaction = listing("No reaction", start: date(2027, 3, 16), sourceID: source.id)
    let passed = listing("Passed", start: date(2027, 3, 17), sourceID: source.id)
    let passedFar = listing("Passed far off", start: date(2027, 7, 2), sourceID: source.id)
    let went = listing("Went", start: date(2027, 3, 18), sourceID: source.id)
    let cleared = listing("Cleared", start: date(2027, 3, 19), sourceID: source.id)
    let reactions = [
      Reaction(id: UUID(), listingID: kept.id, kind: .kept),
      Reaction(id: UUID(), listingID: interested.id, kind: .interested),
      Reaction(id: UUID(), listingID: booked.id, kind: .booked),
      Reaction(id: UUID(), listingID: coveredExtraDay.id, kind: .kept),
      Reaction(id: UUID(), listingID: coveringRun.id, kind: .kept),
      Reaction(id: UUID(), listingID: passed.id, kind: .pass),
      Reaction(id: UUID(), listingID: passedFar.id, kind: .pass),
      Reaction(id: UUID(), listingID: went.id, kind: .went),
      Reaction(id: UUID(), listingID: cleared.id, kind: .cleared),
    ]
    let result = WhatsOnProjection(
      listings: [kept, interested, booked, coveredExtraDay, coveringRun, noReaction, passed, passedFar, went, cleared],
      sources: [source], stays: [stay], reactions: reactions, now: now, calendar: ny
    )
    #expect(result.outsideVisits.map(\.listing.title) == ["Kept", "Interested", "Booked"])
    #expect(result.passedItems.map(\.listing.title) == ["Passed"])
    #expect(result.deadlines.onSale.isEmpty)
  }

  @Test func aLatePerformanceStillCountsAsCoveredOnTheFollowingCivilDay() {
    let now = date(2027, 3, 21, 0).addingTimeInterval(30 * 60)
    let arrival = date(2027, 3, 20)
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: arrival, departure: .booked(date(2027, 3, 22)))
    let source = Source(id: UUID(), householdID: UUID(), registryID: "venue", name: "Imaginary Hall", type: "venue",
      priority: "", area: "", mode: .manual, method: "", listingURL: "https://example.invalid", registeredHosts: "[]", cadence: "")
    let late = listing("Late show", start: date(2027, 3, 20, 23) + 30 * 60, sourceID: source.id)
    let kept = Reaction(id: UUID(), listingID: late.id, kind: .kept)
    let projection = WhatsOnProjection(listings: [late], sources: [source], stays: [stay], reactions: [kept], now: now, calendar: ny)
    #expect(projection.whileHere.group?.days.flatMap(\.items).map(\.id) == [late.id])
    #expect(projection.outsideVisits.isEmpty)
  }

  @Test func earliestOverlappingCurrentStayWinsAndNextStayIsSelected() {
    let now = date(2027, 3, 11, 12)
    let later = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 10), departure: .booked(date(2027, 3, 12)))
    let earlier = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 9), departure: .booked(date(2027, 3, 13)))
    let next = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 20), departure: .booked(date(2027, 3, 23)))
    let result = WhatsOnProjection(listings: [], sources: [], stays: [later, next, earlier], reactions: [], now: now, calendar: .current)
    #expect(result.currentStay?.id == earlier.id)
    #expect(result.nextStay?.id == next.id)
  }

  @Test func nextStayStartsAtArrivalAndCountsNewYorkDaysAcrossDaylightSaving() throws {
    let now = date(2027, 3, 10, 12)
    let next = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 20), departure: .booked(date(2027, 3, 23)))
    let arrivalShow = listing("Arrival", start: date(2027, 3, 20))
    let before = listing("Before arrival", start: date(2027, 3, 11, 20))
    let ended = listing("Ended run", start: date(2027, 3, 1), close: date(2027, 3, 19, 23))
    let running = listing("Running during stay", start: date(2027, 3, 1), close: date(2027, 3, 20))
    let after = listing("After departure", start: date(2027, 3, 24))
    let result = WhatsOnProjection(listings: [arrivalShow, before, ended, running, after], sources: [], stays: [next], reactions: [], now: now, calendar: ny)
    guard case let .next(group, daysUntil) = result.whileHere else {
      Issue.record("Expected the next stay")
      return
    }
    #expect(daysUntil == 10)
    #expect(result.whileHere.title == "Next Visit")
    #expect(group.title == StayWindows.title(next, calendar: ny))
    #expect(group.days.map(\.date) == [date(2027, 3, 20)])
    #expect(group.days.flatMap(\.items).map(\.id) == [arrivalShow.id])
    #expect(group.running.map(\.id) == [running.id])
  }

  @Test func tomorrowAndTentativeNextStay() {
    let now = date(2027, 3, 10, 12)
    let next = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 11), departure: .tentative(date(2027, 3, 13)))
    let extra = listing("Extra day", start: date(2027, 3, 14, 19))
    let result = WhatsOnProjection(listings: [extra], sources: [], stays: [next], reactions: [], now: now, calendar: ny)
    guard case let .next(group, daysUntil) = result.whileHere else {
      Issue.record("Expected the next stay")
      return
    }
    #expect(daysUntil == 1)
    #expect(group.extraDay?.items.map(\.id) == [extra.id])
  }

  @Test func currentStayTakesPrecedenceAndPastStaysDoNotAppear() {
    let now = date(2027, 3, 10, 12)
    let past = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 1), departure: .booked(date(2027, 3, 5)))
    let current = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 9), departure: .booked(date(2027, 3, 12)))
    let next = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 20), departure: .open)
    let here = WhatsOnProjection(listings: [], sources: [], stays: [past, next, current], reactions: [], now: now, calendar: ny)
    guard case let .here(group) = here.whileHere else {
      Issue.record("Expected the current stay")
      return
    }
    #expect(group.stay?.id == current.id)
    #expect(group.title == "Current Visit")
    #expect(here.whileHere.title == "Current Visit")
    for stays in [[], [past]] {
      let result = WhatsOnProjection(listings: [], sources: [], stays: stays, reactions: [], now: now, calendar: ny)
      guard case .noStay = result.whileHere else {
        Issue.record("Expected no stay")
        continue
      }
      #expect(result.whileHere.group == nil)
      #expect(result.whileHere.title == "Next Visit")
    }
  }

  @Test func newYorkGroupingSurvivesLosAngelesCalendarAndLateShowBelongsToNextDay() {
    var losAngeles = Calendar(identifier: .gregorian)
    losAngeles.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let now = date(2027, 3, 13, 20)
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 13), departure: .booked(date(2027, 3, 15)))
    let late = listing("Late set", start: date(2027, 3, 14, 0))
    let result = WhatsOnProjection(listings: [late], sources: [], stays: [stay], reactions: [], now: now, calendar: losAngeles)
    #expect(result.whileHere.group?.days.first?.date == date(2027, 3, 14))
    #expect(result.whileHere.group?.days.first?.items.first?.listing.id == late.id)
  }

  @Test func springDstWeekUsesCalendarDays() {
    let arrival = date(2027, 3, 12)
    let openDeparture = StayRules.departureDate(.open, arrival: arrival, calendar: ny)
    #expect(openDeparture == date(2027, 3, 19))
  }

  @Test func performanceRemainsVisibleUntilTwoHoursAfterStart() {
    let start = date(2027, 3, 10, 20)
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 10), departure: .booked(date(2027, 3, 11)))
    let item = listing("Show", start: start)
    let before = WhatsOnProjection(listings: [item], sources: [], stays: [stay], reactions: [], now: date(2027, 3, 10, 21) + 59 * 60, calendar: ny)
    let exact = WhatsOnProjection(listings: [item], sources: [], stays: [stay], reactions: [], now: date(2027, 3, 10, 22), calendar: ny)
    let after = WhatsOnProjection(listings: [item], sources: [], stays: [stay], reactions: [], now: date(2027, 3, 10, 21) + 61 * 60, calendar: ny)
    #expect(before.whileHere.group?.days.flatMap(\.items).contains(where: { $0.id == item.id }) == true)
    #expect(exact.whileHere.group?.days.flatMap(\.items).contains(where: { $0.id == item.id }) == true)
    #expect(after.whileHere.group?.days.flatMap(\.items).contains(where: { $0.id == item.id }) == false)
  }

  @Test func runAppearsOnceAndMissingCancelledRequireReaction() {
    let now = date(2027, 3, 10, 12)
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 10), departure: .tentative(date(2027, 3, 12)))
    let run = listing("Run", start: date(2027, 3, 1), close: date(2027, 3, 20))
    let cancelled = listing("Cancelled", start: date(2027, 3, 11), status: .cancelled)
    let missing = listing("Missing", start: date(2027, 3, 11), status: .missing)
    let missingWithReaction = listing("Missing with reaction", start: date(2027, 3, 11), status: .missing)
    let reactions = [
      Reaction(id: UUID(), listingID: cancelled.id, kind: .booked),
      Reaction(id: UUID(), listingID: missingWithReaction.id, kind: .interested)
    ]
    let result = WhatsOnProjection(listings: [run, cancelled, missing, missingWithReaction], sources: [], stays: [stay], reactions: reactions, now: now, calendar: ny)
    #expect(result.whileHere.group?.running.map(\.id) == [run.id])
    let visibleItems = result.whileHere.group?.days.flatMap(\.items) ?? []
    #expect(Set(visibleItems.map(\.id)) == Set([cancelled.id, missingWithReaction.id]))
    #expect(Dictionary(uniqueKeysWithValues: visibleItems.map { ($0.id, $0.badge) }) == [cancelled.id: "Cancelled", missingWithReaction.id: "No longer listed"])
    #expect(result.whileHere.group?.running.count == 1)
  }

  @Test func futureRunAppearsInItsStayAndRunningGroupBeforeOpening() {
    let now = date(2027, 3, 10, 12)
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 12), departure: .booked(date(2027, 3, 15)))
    let run = listing("Future run", start: date(2027, 3, 12, 19), close: date(2027, 3, 25))
    let result = WhatsOnProjection(listings: [run], sources: [], stays: [stay], reactions: [], now: now, calendar: ny)
    #expect(result.whileHere.group?.running.map(\.id) == [run.id])
    #expect(result.showEverythingByWeek.flatMap(\.days).flatMap(\.items).map(\.id) == [run.id])
  }

  @Test func passesAreHiddenAndLatestDuplicateReactionWins() {
    let now = date(2027, 3, 10, 12)
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 10), departure: .booked(date(2027, 3, 13)))
    let passed = listing("Passed", start: date(2027, 3, 11))
    let duplicate = listing("Duplicate", start: date(2027, 3, 11))
    let reactions = [
      Reaction(id: UUID(), listingID: passed.id, kind: .interested, updatedAt: date(2027, 3, 1)),
      Reaction(id: UUID(), listingID: passed.id, kind: .pass, updatedAt: date(2027, 3, 2)),
      Reaction(id: UUID(), listingID: duplicate.id, kind: .interested, updatedAt: date(2027, 3, 1)),
      Reaction(id: UUID(), listingID: duplicate.id, kind: .booked, updatedAt: date(2027, 3, 2))
    ]
    let result = WhatsOnProjection(listings: [passed, duplicate], sources: [], stays: [stay], reactions: reactions, now: now, calendar: ny)
    #expect(result.passedCount == 1)
    #expect(result.whileHere.group?.days.flatMap(\.items).map(\.id) == [duplicate.id])
    #expect(result.whileHere.group?.days.flatMap(\.items).first?.reaction?.kind == .booked)
  }

  @Test func extraDayOnlyForTentativeOrOpenDeparture() {
    let now = date(2027, 3, 10, 12)
    let tentative = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 10), departure: .tentative(date(2027, 3, 12)))
    let booked = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 10), departure: .booked(date(2027, 3, 12)))
    let extra = listing("Extra", start: date(2027, 3, 13, 19))
    let tentativeResult = WhatsOnProjection(listings: [extra], sources: [], stays: [tentative], reactions: [], now: now, calendar: ny)
    let bookedResult = WhatsOnProjection(listings: [extra], sources: [], stays: [booked], reactions: [], now: now, calendar: ny)
    #expect(tentativeResult.whileHere.group?.extraDay?.items.first?.id == extra.id)
    #expect(tentativeResult.whileHere.group?.days.contains(where: { $0.items.contains(where: { $0.id == extra.id }) }) == false)
    #expect(bookedResult.whileHere.group?.days.isEmpty == true)
    #expect(bookedResult.whileHere.group?.extraDay == nil)
  }

  @Test func showEverythingGroupsOutOfStayListingsByWeek() {
    let now = date(2027, 3, 1, 12)
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 8), departure: .booked(date(2027, 3, 10)))
    let inside = listing("Inside", start: date(2027, 3, 9, 20))
    let outside = listing("Outside", start: date(2027, 3, 18, 20))
    let result = WhatsOnProjection(listings: [inside, outside], sources: [], stays: [stay], reactions: [], now: now, calendar: ny)
    #expect(result.showEverythingByWeek.flatMap(\.days).flatMap(\.items).map(\.id) == [inside.id, outside.id])
  }

  @Test func closingDeadlinesCountFutureStaysAndOnSaleWindowIsFourteenDays() {
    let now = date(2027, 3, 1, 12)
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 8), departure: .booked(date(2027, 3, 10)))
    let closing = listing("Closing", start: date(2027, 2, 1), close: date(2027, 3, 20))
    let saleSoon = listing("Sale", start: date(2027, 4, 1), onSale: date(2027, 3, 14))
    let saleLate = listing("Late sale", start: date(2027, 4, 2), onSale: date(2027, 3, 16))
    let result = WhatsOnProjection(listings: [closing, saleSoon, saleLate], sources: [], stays: [stay], reactions: [], now: now, calendar: ny)
    #expect(result.deadlines.closing.first?.staysBeforeClose == 1)
    #expect(result.deadlines.onSale.map(\.id) == [saleSoon.id])
  }

  @Test func closingCountCoversZeroOneAndTwoFutureStays() {
    let now = date(2027, 3, 1, 12)
    let stays = [
      Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 8), departure: .booked(date(2027, 3, 9))),
      Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 15), departure: .booked(date(2027, 3, 16)))
    ]
    let zero = listing("Zero", start: date(2027, 2, 1), close: date(2027, 3, 5))
    let one = listing("One", start: date(2027, 2, 1), close: date(2027, 3, 10))
    let two = listing("Two", start: date(2027, 2, 1), close: date(2027, 3, 20))
    let result = WhatsOnProjection(listings: [zero, one, two], sources: [], stays: stays, reactions: [], now: now, calendar: ny)
    #expect(result.deadlines.closing.map(\.staysBeforeClose) == [0, 1, 2])
  }

  @Test func endingPlaceDeadlinesUseTheSameStayCountAsClosingListings() {
    let now = date(2026, 11, 26, 12)
    let stays = [
      Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2026, 12, 10), departure: .booked(date(2026, 12, 15))),
      Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 1, 2), departure: .booked(date(2027, 1, 7)))
    ]
    var ending = Place(id: UUID(), householdID: UUID(), name: "Winter Lights", latitude: 40, longitude: -73)
    ending.when = .yearly(from: MonthDay(month: 11, day: 20), to: MonthDay(month: 1, day: 5))
    let tried = Place(id: UUID(), householdID: UUID(), name: "Tried", latitude: 40, longitude: -73, standing: .tried(nil), when: ending.when)
    var outOfSeason = Place(id: UUID(), householdID: UUID(), name: "Summer", latitude: 40, longitude: -73)
    outOfSeason.when = .yearly(from: MonthDay(month: 6, day: 1), to: MonthDay(month: 8, day: 31))
    let always = Place(id: UUID(), householdID: UUID(), name: "Always", latitude: 40, longitude: -73)
    var afterWindow = Place(id: UUID(), householdID: UUID(), name: "Late", latitude: 40, longitude: -73)
    afterWindow.when = .yearly(from: MonthDay(month: 11, day: 1), to: MonthDay(month: 3, day: 31))
    let closing = listing("Closing", start: date(2026, 12, 1), close: date(2027, 1, 5))
    let result = WhatsOnProjection(
      listings: [closing], sources: [], stays: stays, reactions: [], places: [ending, tried, outOfSeason, always, afterWindow],
      now: now, calendar: ny
    )
    #expect(result.deadlines.ending.map(\.place.id) == [ending.id])
    #expect(result.deadlines.ending.first?.endsOn == date(2027, 1, 5))
    #expect(result.deadlines.ending.first?.staysBefore == result.deadlines.closing.first?.staysBeforeClose)
    #expect(result.deadlines.ending.first?.staysBefore == 2)
  }

  @Test func yearlyParkEndingJanuaryFifthAppearsInDeadlinesOnDecemberFifth() {
    let now = date(2026, 12, 5, 12)
    let park = Place(
      id: UUID(), householdID: UUID(), name: "Invented Transmitter Park", latitude: 40.72, longitude: -73.96,
      when: .yearly(from: MonthDay(month: 11, day: 20), to: MonthDay(month: 1, day: 5))
    )
    let projection = WhatsOnProjection(
      listings: [], sources: [], stays: [], reactions: [], places: [park], now: now, calendar: ny
    )

    #expect(projection.deadlines.ending.map(\.place.id) == [park.id])
    #expect(projection.deadlines.ending.first?.endsOn == date(2027, 1, 5))
  }

  @Test func deadlinesHideCancelledAndMissingListingsWithoutAReaction() {
    let now = date(2027, 3, 1, 12)
    let cancelled = listing("Cancelled", start: date(2027, 3, 20), close: date(2027, 3, 25), status: .cancelled, onSale: date(2027, 3, 5))
    let missing = listing("Missing", start: date(2027, 3, 20), close: date(2027, 3, 25), status: .missing, onSale: date(2027, 3, 6))
    let result = WhatsOnProjection(listings: [cancelled, missing], sources: [], stays: [], reactions: [], now: now, calendar: ny)
    #expect(result.deadlines.onSale.isEmpty)
    #expect(result.deadlines.closing.isEmpty)
  }

  @Test func filterOffersPickedInterestedBookedAndEverything() {
    let now = date(2027, 3, 10, 12)
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 10), departure: .booked(date(2027, 3, 13)))
    let interested = listing("Interested", start: date(2027, 3, 11))
    let booked = listing("Booked", start: date(2027, 3, 12))
    let kept = listing("Kept", start: date(2027, 3, 13))
    let untouched = listing("Untouched", start: date(2027, 3, 13))
    let cleared = listing("Cleared", start: date(2027, 3, 15))
    let reactions = [
      Reaction(id: UUID(), listingID: interested.id, kind: .interested),
      Reaction(id: UUID(), listingID: booked.id, kind: .booked),
      Reaction(id: UUID(), listingID: kept.id, kind: .kept),
      Reaction(id: UUID(), listingID: cleared.id, kind: .cleared)
    ]
    let result = WhatsOnProjection(listings: [interested, booked, kept, untouched, cleared], sources: [], stays: [stay], reactions: reactions, now: now, calendar: ny)
    let all = result.showEverythingByWeek.flatMap(\.days).flatMap(\.items)
    #expect(result.filtered(all, by: .picked).count == 3)
    #expect(result.filtered(all, by: .interestedAndBooked).count == 2)
    #expect(result.filtered(all, by: .booked).map(\.id) == [booked.id])
    #expect(result.filtered(all, by: .everything).count == 4)
    #expect(!all.contains { $0.id == cleared.id })
  }

  @Test func sharedVisibilityRuleMatchesWhatsOnPickedAndHiddenCases() {
    let now = date(2027, 3, 10, 12)
    let picked = listing("Picked", start: date(2027, 3, 11))
    let untouched = listing("Untouched", start: date(2027, 3, 11))
    let cancelled = listing("Cancelled", start: date(2027, 3, 11), status: .cancelled)
    let passed = Reaction(id: UUID(), listingID: picked.id, kind: .pass)
    let cleared = Reaction(id: UUID(), listingID: untouched.id, kind: .cleared)
    let booked = Reaction(id: UUID(), listingID: cancelled.id, kind: .booked)
    #expect(WhatsOnProjection.isVisibleInWhatsOn(picked, reaction: nil, now: now, calendar: ny))
    #expect(!WhatsOnProjection.isVisibleInWhatsOn(picked, reaction: passed, now: now, calendar: ny))
    #expect(!WhatsOnProjection.isVisibleInWhatsOn(untouched, reaction: cleared, now: now, calendar: ny))
    #expect(WhatsOnProjection.isVisibleInWhatsOn(cancelled, reaction: booked, now: now, calendar: ny))
  }

  @Test func stayValidationRejectsEarlierDepartureAndNamesOverlap() throws {
    let arrival = date(2027, 3, 10)
    let other = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 12), departure: .booked(date(2027, 3, 14)))
    #expect(throws: StayValidationError.departureBeforeArrival) {
      try StayRules.validate(arrival: arrival, departure: .booked(date(2027, 3, 9)), against: [], calendar: ny)
    }
    #expect(throws: StayValidationError.overlaps(other.id)) {
      try StayRules.validate(arrival: arrival, departure: .tentative(date(2027, 3, 13)), against: [other], calendar: ny)
    }
    #expect(StayRules.normalized(date(2027, 3, 10, 23), calendar: .current) == date(2027, 3, 10))
  }

  @Test func pickerValuesUseTheNewYorkCalendarOnPacificAndLondonDevices() {
    var pacific = Calendar(identifier: .gregorian)
    pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    var london = Calendar(identifier: .gregorian)
    london.timeZone = TimeZone(identifier: "Europe/London")!
    let pacificDevicePickerValue = date(2027, 1, 10, 23)
    let londonDevicePickerValue = ny.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 0, minute: 30))!
    let expected = date(2027, 1, 10)
    #expect(StayRules.normalized(pacificDevicePickerValue, calendar: pacific) == expected)
    #expect(StayRules.normalized(londonDevicePickerValue, calendar: london) == expected)
  }
}
