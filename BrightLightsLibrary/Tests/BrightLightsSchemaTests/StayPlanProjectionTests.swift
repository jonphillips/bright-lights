import Foundation
import BrightLightsSchema
import CustomDump
import Testing

@Suite
struct StayPlanProjectionTests {
  private var ny: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
    ny.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
  }

  @Test func datedErrandsBelongToEachStayDayIncludingArrivalAndDeparture() {
    let stayID = UUID()
    let stay = StayDayRange(stayID: stayID, days: date(2027, 3, 12)...date(2027, 3, 14))
    let stays = [stay]

    expectNoDifference(ErrandPlacement.stayIDs(dueDate: date(2027, 3, 12, 18), among: stays, now: date(2027, 3, 10), calendar: ny), [stayID])
    expectNoDifference(ErrandPlacement.stayIDs(dueDate: date(2027, 3, 14, 18), among: stays, now: date(2027, 3, 10), calendar: ny), [stayID])
    expectNoDifference(ErrandPlacement.stayIDs(dueDate: date(2027, 3, 11), among: stays, now: date(2027, 3, 10), calendar: ny), [])
    expectNoDifference(ErrandPlacement.stayIDs(dueDate: date(2027, 3, 15), among: stays, now: date(2027, 3, 10), calendar: ny), [])
  }

  @Test func undatedErrandsPreferCurrentStayOrOnlyTheNextStay() {
    let past = StayDayRange(stayID: UUID(), days: date(2027, 3, 1)...date(2027, 3, 3))
    let current = StayDayRange(stayID: UUID(), days: date(2027, 3, 10)...date(2027, 3, 12))
    let next = StayDayRange(stayID: UUID(), days: date(2027, 3, 20)...date(2027, 3, 22))
    let later = StayDayRange(stayID: UUID(), days: date(2027, 4, 1)...date(2027, 4, 3))
    let stays = [later, next, past, current]

    expectNoDifference(
      ErrandPlacement.stayIDs(dueDate: nil, among: stays, now: date(2027, 3, 11), calendar: ny),
      [current.stayID]
    )
    expectNoDifference(
      ErrandPlacement.stayIDs(dueDate: nil, among: [past, later, next], now: date(2027, 3, 15), calendar: ny),
      [next.stayID]
    )
    expectNoDifference(
      ErrandPlacement.stayIDs(dueDate: nil, among: [past], now: date(2027, 3, 15), calendar: ny),
      []
    )
  }

  @Test func dateOnlyReminderComponentsUseNewYorkRegardlessOfTheirTimeZone() {
    var components = DateComponents(year: 2027, month: 3, day: 12)
    components.timeZone = TimeZone(secondsFromGMT: 0)
    let dueDate = ErrandPlacement.dateOnly(from: components)
    let stayID = UUID()
    let stay = StayDayRange(stayID: stayID, days: date(2027, 3, 12)...date(2027, 3, 14))

    expectNoDifference(dueDate, date(2027, 3, 12))
    expectNoDifference(
      ErrandPlacement.stayIDs(dueDate: dueDate, among: [stay], now: date(2027, 3, 10), calendar: ny),
      [stayID]
    )
  }

  @Test func projectionPlacesBookingsAndPinnedPlacesIntoDaysAndHidesMissingPlaces() {
    let householdID = UUID()
    let stay = Stay(id: UUID(), householdID: householdID, arrivesOn: date(2027, 3, 10), departure: .booked(date(2027, 3, 12)))
    let cafe = Place(id: UUID(), householdID: householdID, name: "Cafe", latitude: 1, longitude: 2)
    let loose = Place(id: UUID(), householdID: householdID, name: "Loose", latitude: 1, longitude: 2)
    let listing = Listing(id: UUID(), sourceID: UUID(), stableKey: "show", title: "Booked show", startsAt: date(2027, 3, 11, 20), rung: .model, capturedBy: .mac)
    let item = StayPlanItem(id: UUID(), stayID: stay.id, placeID: cafe.id, day: date(2027, 3, 11), meal: .dinner)
    let noDay = StayPlanItem(id: UUID(), stayID: stay.id, placeID: loose.id)
    let missing = StayPlanItem(id: UUID(), stayID: stay.id, placeID: UUID())
    let result = StayPlanProjection(
      stay: stay, stays: [stay], places: [cafe, loose], planItems: [item, noDay, missing], visits: [],
      listings: [listing], sources: [], reactions: [Reaction(id: UUID(), listingID: listing.id, kind: .booked)],
      now: date(2027, 3, 10), calendar: ny
    )
    #expect(result.days.count == 3)
    #expect(result.days[1].places.map(\.place.id) == [cafe.id])
    #expect(result.days[1].bookings.map(\.id) == [listing.id])
    #expect(result.thisStay.map(\.place.id) == [loose.id])
  }

  @Test func oldOutOfStayDayDisplaysUnderThisStayAndMoveOffersOnlyUnvisitedPlaces() {
    let householdID = UUID()
    let old = Stay(id: UUID(), householdID: householdID, arrivesOn: date(2027, 3, 1), departure: .booked(date(2027, 3, 3)))
    let next = Stay(id: UUID(), householdID: householdID, arrivesOn: date(2027, 3, 12), departure: .booked(date(2027, 3, 14)))
    let unvisited = Place(id: UUID(), householdID: householdID, name: "Unvisited", latitude: 1, longitude: 2)
    let visited = Place(id: UUID(), householdID: householdID, name: "Visited", latitude: 1, longitude: 2)
    let items = [
      StayPlanItem(id: UUID(), stayID: old.id, placeID: unvisited.id, day: date(2027, 3, 5)),
      StayPlanItem(id: UUID(), stayID: old.id, placeID: visited.id)
    ]
    let result = StayPlanProjection(
      stay: old, stays: [old, next], places: [unvisited, visited], planItems: items,
      visits: [PlaceVisit(id: UUID(uuidString: "00000000-0000-0000-0000-000000000777")!, placeID: visited.id, day: date(2027, 3, 3, 18))],
      listings: [], sources: [], reactions: [], now: date(2027, 3, 10), calendar: ny
    )
    #expect(result.isEnded)
    #expect(result.nextStay?.id == next.id)
    #expect(Set(result.thisStay.map(\.place.id)) == Set([unvisited.id, visited.id]))
    #expect(result.didntGetTo.map(\.place.id) == [unvisited.id])
    #expect(result.didntGetTo.first?.day == nil)
    #expect(result.thisStay.first(where: { $0.place.id == visited.id })?.visit?.id == UUID(uuidString: "00000000-0000-0000-0000-000000000777")!)
    #expect(result.thisStay.first(where: { $0.place.id == unvisited.id })?.visit == nil)
  }

  @Test func seasonalOffersIncludeOnlyUnpinnedToTryPlacesInSeasonDuringStay() {
    let householdID = UUID()
    let stay = Stay(id: UUID(), householdID: householdID, arrivesOn: date(2027, 3, 10), departure: .booked(date(2027, 3, 12)))
    let inSeason = Place(
      id: UUID(), householdID: householdID, name: "Pop-up", latitude: 1, longitude: 2,
      when: .once(from: date(2027, 3, 11), to: date(2027, 3, 20))
    )
    let always = Place(id: UUID(), householdID: householdID, name: "Always", latitude: 1, longitude: 2)
    let outOfSeason = Place(
      id: UUID(), householdID: householdID, name: "Later", latitude: 1, longitude: 2,
      when: .once(from: date(2027, 4, 1), to: date(2027, 4, 20))
    )
    var tried = Place(id: UUID(), householdID: householdID, name: "Tried", latitude: 1, longitude: 2)
    tried.standing = .tried(.wouldReturn)
    let result = StayPlanProjection(
      stay: stay, stays: [stay], places: [inSeason, always, outOfSeason, tried], planItems: [], visits: [],
      listings: [], sources: [], reactions: [], now: date(2027, 3, 10), calendar: ny
    )
    #expect(result.onOnlyNow.map(\.place.id) == [inSeason.id])
    #expect(result.onOnlyNow.first?.endsOn == date(2027, 3, 20))
  }
  @Test func nextStaySeparatesOptionsBookingsAndHiddenListings() {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 20), departure: .booked(date(2027, 3, 23)))
    func listing(_ title: String, day: Int) -> Listing {
      Listing(id: UUID(), sourceID: UUID(), stableKey: title, title: title, startsAt: date(2027, 3, day, 19), rung: .model, capturedBy: .mac)
    }
    let kept = listing("Fictional matinee", day: 21)
    let interested = listing("Fictional evening", day: 21)
    let booked = listing("Fictional booking", day: 21)
    let cleared = listing("Fictional cleared", day: 21)
    let passed = listing("Fictional pass", day: 21)
    let unreacted = listing("Fictional unreacted", day: 21)
    let before = listing("Fictional before", day: 19)
    let reactions = [(kept, ReactionKind.kept), (interested, .interested), (booked, .booked),
      (cleared, .cleared), (passed, .pass), (before, .kept)].map {
      Reaction(id: UUID(), listingID: $0.0.id, kind: $0.1)
    }
    let plan = StayPlanProjection(
      stay: stay, stays: [stay], places: [], planItems: [], visits: [],
      listings: [kept, interested, booked, cleared, passed, unreacted, before], sources: [], reactions: reactions,
      now: date(2027, 3, 10, 12), calendar: ny
    )
    expectNoDifference(plan.days[1].options.map(\.id).sorted { $0.uuidString < $1.uuidString },
      [kept.id, interested.id].sorted { $0.uuidString < $1.uuidString })
    #expect(plan.days[1].bookings.map(\.id) == [booked.id])
    #expect(plan.days.flatMap(\.options).count == 2)
  }

  @Test func currentStayHonorsTwoHourWindowAndEndedStayHasNoListings() {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 10), departure: .booked(date(2027, 3, 12)))
    func listing(_ title: String, at start: Date, close: Date? = nil) -> Listing {
      Listing(id: UUID(), sourceID: UUID(), stableKey: title, title: title, startsAt: start, closesAt: close, rung: .model, capturedBy: .mac)
    }
    let yesterday = listing("Fictional yesterday", at: date(2027, 3, 10, 19))
    let recent = listing("Fictional recent", at: date(2027, 3, 12, 18) + 30 * 60)
    let old = listing("Fictional old", at: date(2027, 3, 12, 17) + 30 * 60)
    let run = listing("Fictional run", at: date(2027, 3, 9), close: date(2027, 3, 12, 23))
    let listings = [yesterday, recent, old, run]
    let reactions = listings.map { Reaction(id: UUID(), listingID: $0.id, kind: .kept) }
    func plan(at now: Date) -> StayPlanProjection {
      StayPlanProjection(stay: stay, stays: [stay], places: [], planItems: [], visits: [], listings: listings,
        sources: [], reactions: reactions, now: now, calendar: ny)
    }
    let current = plan(at: date(2027, 3, 12, 20))
    #expect(current.days.flatMap(\.options).map(\.id) == [recent.id])
    #expect(current.running.map(\.id) == [run.id])
    let ended = plan(at: date(2027, 3, 13))
    #expect(ended.days.flatMap(\.options).isEmpty)
    #expect(ended.running.isEmpty)
  }

  @Test func tentativeExtraDayAndRunsRespectTheStayWindow() {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 3, 20), departure: .tentative(date(2027, 3, 22)))
    func listing(_ title: String, start: Date, close: Date? = nil) -> Listing {
      Listing(id: UUID(), sourceID: UUID(), stableKey: title, title: title, startsAt: start, closesAt: close, rung: .model, capturedBy: .mac)
    }
    let extra = listing("Fictional extra", start: date(2027, 3, 23, 19))
    let run = listing("Fictional run", start: date(2027, 3, 1), close: date(2027, 3, 20))
    let before = listing("Fictional earlier run", start: date(2027, 3, 1), close: date(2027, 3, 19, 23))
    let unpicked = listing("Fictional unpicked run", start: date(2027, 3, 19), close: date(2027, 3, 21))
    let plan = StayPlanProjection(
      stay: stay, stays: [stay], places: [], planItems: [], visits: [], listings: [extra, run, before, unpicked],
      sources: [], reactions: [extra, run, before].map { Reaction(id: UUID(), listingID: $0.id, kind: .interested) },
      now: date(2027, 3, 10), calendar: ny
    )
    #expect(plan.extraDay?.items.map(\.id) == [extra.id])
    #expect(plan.running.map(\.id) == [run.id])
  }

}
