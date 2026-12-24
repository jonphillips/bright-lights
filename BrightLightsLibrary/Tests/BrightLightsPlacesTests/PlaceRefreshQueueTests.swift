import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct PlaceRefreshQueueTests {
  @Test func ordersTiersSkipsRecentAndKeepsPinnedException() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let householdID = UUID()
    let stay = Stay(id: UUID(), householdID: householdID, arrivesOn: now.addingTimeInterval(86_400),
      departure: .booked(now.addingTimeInterval(4 * 86_400)))
    func place(_ name: String, created: TimeInterval = 0, refreshed: TimeInterval? = nil,
      hoursChecked: Date? = nil, walkIn: Bool = false) -> Place {
      let dossier = PlaceDossier(walkInOnly: walkIn)
      let facts = PlaceFacts(dossier: dossier, refreshedAt: refreshed.map { now.addingTimeInterval($0) })!
      return Place(id: UUID(), householdID: householdID, name: name, latitude: 0, longitude: 0,
        createdAt: now.addingTimeInterval(created), updatedAt: now, hoursCheckedAt: hoursChecked, facts: facts)
    }
    let pinned = place("Pinned", created: -5_000, refreshed: -86_400)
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
      let facts = try #require(PlaceFacts(bookingWindow: booked ? window : nil, refreshedAt: now.addingTimeInterval(-86_400)))
      return Place(id: UUID(), householdID: householdID, name: name, latitude: 0, longitude: 0,
        createdAt: now, updatedAt: now, facts: facts)
    }
    let zebra = try place("Zebra Invented"), alpha = try place("Alpha Invented"), early = try place("Later Stay Invented")
    let booked = try place("Booked Invented", booked: true), past = try place("Past Invented")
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
    let pinned = Place(id: UUID(), householdID: household, name: "Pinned", latitude: 0, longitude: 0)
    var trying = Place(id: UUID(), householdID: household, name: "Trying", latitude: 0, longitude: 0,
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
    trying.facts = try #require(PlaceFacts(refreshedAt: now))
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
