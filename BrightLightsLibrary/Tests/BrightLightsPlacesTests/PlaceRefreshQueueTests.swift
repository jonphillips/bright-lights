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
}
