import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct PlaceRefreshQueueTests {
  @Test func partialLookupsStayDueAndBookingPriorityExpires() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = UUID()
    let stay = Stay(id: UUID(), householdID: household, arrivesOn: now, departure: .open)
    let recent = now.addingTimeInterval(-13 * 86_400)
    let facts = try #require(PlaceFacts(dossier: .init(lookedUp: [.hours: now, .booking: recent]), refreshedAt: now))
    let place = Place(id: UUID(), householdID: household, name: "Cafe Invented", latitude: 0, longitude: 0, kind: .food, facts: facts)
    let plan = [PlaceRefreshQueue.Plan(item: StayPlanItem(id: UUID(), stayID: stay.id, placeID: place.id), stay: stay)]
    #expect(PlaceRefreshQueue.due(places: [place], plan: [], now: now).count == 1)
    #expect(!PlaceRefreshQueue.lookFor(place, now: now).contains(.hours))
    #expect(!PlaceRefreshQueue.lookFor(place, now: now).contains(.booking))
    let day13 = try #require(PlaceRefreshQueue.due(places: [place], plan: plan, now: now).first)
    if case .pinned = day13.reason { Issue.record("Booking should not be prioritized on day 13") }
    #expect(!PlaceRefreshQueue.lookFor(day13, now: now).contains(.booking))
    let pinned = try #require(PlaceRefreshQueue.due(places: [place], plan: plan, now: now.addingTimeInterval(86_400)).first)
    if case .pinned = pinned.reason {} else { Issue.record("Booking should be prioritized on day 14") }
    #expect(PlaceRefreshQueue.lookFor(pinned, now: now.addingTimeInterval(86_400)).contains(.booking))
    var complete = place
    complete.facts = try #require(PlaceFacts(dossier: .init(lookedUp: [.status: now, .hours: now, .booking: now]), refreshedAt: now))
    #expect(PlaceRefreshQueue.due(places: [complete], plan: [], now: now.addingTimeInterval(59 * 86_400)).isEmpty)
    #expect(PlaceRefreshQueue.due(places: [complete], plan: [], now: now.addingTimeInterval(60 * 86_400)).count == 1)
    var museum = complete
    museum.kind = .sight
    museum.facts = try #require(PlaceFacts(dossier: .init(lookedUp: [.status: now, .hours: now]), refreshedAt: now))
    #expect(PlaceRefreshQueue.due(places: [museum], plan: [], now: now).isEmpty)
    #expect(!PlaceRefreshQueue.lookFor(museum, now: now).contains(.booking))
    let trying = Place(id: UUID(), householdID: household, name: "Trying", latitude: 0, longitude: 0, kind: .food,
      facts: try #require(PlaceFacts(dossier: .init(lookedUp: [.hours: now]), refreshedAt: now)), triesForTableSince: now)
    let candidate = try #require(PlaceRefreshQueue.due(places: [trying], plan: [], now: now).first)
    #expect(candidate.reason == .trying)
    #expect(PlaceRefreshQueue.lookFor(candidate, now: now).contains(.booking))
  }

  @Test func latestValueDateWinsOverLookupDate() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let source = PlaceSource(url: "https://example.test", at: now)
    let facts = try #require(PlaceFacts(businessStatus: .open,
      dossier: .init(sources: .init(businessStatus: source), lookedUp: [.status: now.addingTimeInterval(-60), .price: now])))
    let place = Place(id: UUID(), householdID: UUID(), name: "Invented", latitude: 0, longitude: 0, facts: facts)
    #expect(PlaceRefreshQueue.lastLookedUp(.status, in: place) == now)
    #expect(PlaceRefreshQueue.lastLookedUp(.price, in: place) == now)
  }
  @Test func ordersTiersSkipsRecentAndKeepsPinnedException() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let householdID = UUID()
    let stay = Stay(id: UUID(), householdID: householdID, arrivesOn: now.addingTimeInterval(86_400),
      departure: .booked(now.addingTimeInterval(4 * 86_400)))
    func place(_ name: String, created: TimeInterval = 0, refreshed: TimeInterval? = nil,
      hoursChecked: Date? = nil, walkIn: Bool = false, needsBooking: Bool = false) -> Place {
      let lookedUp: [RefreshField: Date] = refreshed.map { offset in
        var dates = Dictionary(uniqueKeysWithValues: RefreshField.allCases.map { ($0, now.addingTimeInterval(offset)) })
        if needsBooking { dates[.booking] = nil }
        return dates
      } ?? [:]
      let dossier = PlaceDossier(walkInOnly: walkIn, lookedUp: lookedUp)
      let facts = PlaceFacts(dossier: dossier, refreshedAt: refreshed.map { now.addingTimeInterval($0) })!
      return Place(id: UUID(), householdID: householdID, name: name, latitude: 0, longitude: 0, kind: .food,
        createdAt: now.addingTimeInterval(created), updatedAt: now, hoursCheckedAt: hoursChecked, facts: facts)
    }
    let pinned = place("Pinned", created: -5_000, refreshed: -86_400, needsBooking: true)
    let walkInPinned = place("Walk In", refreshed: -86_400, walkIn: true)
    let never = place("Never", created: -4_000)
    let hoursUnknown = place("Tried Hours", refreshed: -200 * 86_400, hoursChecked: now)
    let oldest = place("Oldest", refreshed: -100 * 86_400)
    let boundary = place("Boundary", refreshed: -60 * 86_400)
    let recent = place("Recent", refreshed: -59 * 86_400)
    let notForUs = Place(id: UUID(), householdID: householdID, name: "Not For Us", latitude: 0, longitude: 0,
      standing: .notForUs, createdAt: now, updatedAt: now)
    let plan = [
      StayPlanItem(id: UUID(), stayID: stay.id, placeID: pinned.id),
      StayPlanItem(id: UUID(), stayID: stay.id, placeID: walkInPinned.id)
    ].map { PlaceRefreshQueue.Plan(item: $0, stay: stay) }
    let result = PlaceRefreshQueue.next(places: [oldest, recent, hoursUnknown, never, walkInPinned, pinned, boundary, notForUs],
      plan: plan, now: now, limit: 25)
    #expect(result.map(\.place.name) == ["Pinned", "Never", "Tried Hours", "Oldest", "Boundary"])
    let waiting = Set([PlaceRefreshQueue.ref(for: pinned.id)])
    #expect(!PlaceRefreshQueue.due(places: [pinned], plan: plan, now: now, waitingRefs: waiting).contains { $0.id == pinned.id })
    #expect(PlaceRefreshQueue.due(places: [pinned], plan: plan, now: now).map(\.id) == [pinned.id])
  }

  @Test func appliesStayFilterAndCapsLimit() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let householdID = UUID()
    let stay = Stay(id: UUID(), householdID: householdID, arrivesOn: now.addingTimeInterval(86_400), departure: .open)
    let places = (0..<30).map { index in
      Place(id: UUID(), householdID: householdID, name: "Place \(index)", latitude: 0, longitude: 0,
        createdAt: now.addingTimeInterval(TimeInterval(index)), updatedAt: now)
    }
    let plan = [StayPlanItem(id: UUID(), stayID: stay.id, placeID: places[0].id)].map { PlaceRefreshQueue.Plan(item: $0, stay: stay) }
    let capped = PlaceRefreshQueue.next(places: places, plan: [], now: now, limit: 100)
    #expect(capped.count == PlaceRefreshQueue.maximumLimit)
    let filtered = PlaceRefreshQueue.next(places: places, plan: plan, now: now, filter: .stay(stay.id), limit: 10)
    #expect(filtered.map(\.place.id) == [places[0].id])
  }

  @Test func ordersPinnedPlacesByStayThenNameAndShowsOnlyUpcomingStays() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let householdID = UUID()
    let ended = Stay(id: UUID(), householdID: householdID, arrivesOn: now.addingTimeInterval(-40 * 86_400),
      departure: .booked(now.addingTimeInterval(-35 * 86_400)))
    let soon = Stay(id: UUID(), householdID: householdID, arrivesOn: now.addingTimeInterval(2 * 86_400),
      departure: .booked(now.addingTimeInterval(5 * 86_400)))
    let later = Stay(id: UUID(), householdID: householdID, arrivesOn: now.addingTimeInterval(30 * 86_400),
      departure: .booked(now.addingTimeInterval(33 * 86_400)))
    let window = PlaceBookingWindow(rule: .anyTime, timeZoneID: "America/New_York", source: .hand, foundAt: now)
    func place(_ name: String, booked: Bool = false) throws -> Place {
      let dates: [RefreshField: Date] = booked ? [.status: now, .hours: now, .booking: now] : [:]
      let facts = try #require(PlaceFacts(bookingWindow: booked ? window : nil, dossier: .init(lookedUp: dates),
        refreshedAt: now.addingTimeInterval(-86_400)))
      return Place(id: UUID(), householdID: householdID, name: name, latitude: 0, longitude: 0, kind: .food,
        createdAt: now, updatedAt: now, facts: facts)
    }
    let zebra = try place("Zebra Invented"), alpha = try place("Alpha Invented"), early = try place("Later Stay Invented")
    let booked = try place("Booked Invented", booked: true), past = try place("Past Invented", booked: true)
    let plan = [
      (later, early), (soon, zebra), (soon, alpha), (ended, alpha), (soon, booked), (ended, past)
    ].map { PlaceRefreshQueue.Plan(item: StayPlanItem(id: UUID(), stayID: $0.0.id, placeID: $0.1.id), stay: $0.0) }
    let result = PlaceRefreshQueue.next(places: [early, zebra, booked, past, alpha], plan: plan, now: now, limit: 25)
    #expect(result.map(\.place.name) == ["Alpha Invented", "Zebra Invented", "Later Stay Invented"])
    #expect(result.map(\.stay?.id) == [soon.id, soon.id, later.id])
  }

  @Test func tryingWithoutRuleComesAfterPinnedUntilRefreshed() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000), household = UUID()
    let stay = Stay(id: UUID(), householdID: household, arrivesOn: now, departure: .open)
    let pinned = Place(id: UUID(), householdID: household, name: "Pinned", latitude: 0, longitude: 0, kind: .food)
    var trying = Place(id: UUID(), householdID: household, name: "Trying", latitude: 0, longitude: 0, kind: .food,
      facts: try #require(PlaceFacts(refreshedAt: now.addingTimeInterval(-100))), triesForTableSince: now)
    let ordinary = Place(id: UUID(), householdID: household, name: "Ordinary", latitude: 0, longitude: 0)
    let plan = [PlaceRefreshQueue.Plan(item: StayPlanItem(id: UUID(), stayID: stay.id, placeID: pinned.id), stay: stay)]
    #expect(PlaceRefreshQueue.due(places: [ordinary, trying, pinned], plan: plan, now: now).map(\.place.name) == ["Pinned", "Trying", "Ordinary"])
    let source = PlaceSource(url: "https://example.com/status", at: now)
    var closed = trying
    closed.facts = try #require(PlaceFacts(businessStatus: .closed,
      dossier: PlaceDossier(sources: .init(businessStatus: source)), refreshedAt: now.addingTimeInterval(-100)))
    let closedPlan = [PlaceRefreshQueue.Plan(item: StayPlanItem(id: UUID(), stayID: stay.id, placeID: closed.id), stay: stay)]
    #expect(PlaceRefreshQueue.due(places: [closed], plan: closedPlan, now: now).isEmpty)
    trying.facts = try #require(PlaceFacts(dossier: .init(lookedUp: [.status: now, .hours: now, .booking: now]), refreshedAt: now))
    #expect(PlaceRefreshQueue.due(places: [ordinary, trying, pinned], plan: plan, now: now).map(\.place.name) == ["Pinned", "Ordinary"])
  }

  @Test func dueCountsEveryPlaceThatNextPages() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let householdID = UUID()
    let places = (0..<30).map { index in
      Place(id: UUID(), householdID: householdID, name: "Place \(index)", latitude: 0, longitude: 0,
        createdAt: now.addingTimeInterval(TimeInterval(index)), updatedAt: now)
    }
    #expect(PlaceRefreshQueue.due(places: places, plan: [], now: now).count == 30)
    #expect(PlaceRefreshQueue.next(places: places, plan: [], now: now).map(\.place.name)
      == (0..<10).map { "Place \($0)" })
  }
}
