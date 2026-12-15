import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

struct PlaceDistanceTests {
  @Test func nearestFiltersHouseholdsAndBreaksTiesByID() {
    let household = UUID()
    let origin = Place(id: UUID(), householdID: household, name: "Origin", latitude: 40.7144, longitude: -73.9614)
    let first = Place(id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, householdID: household,
      name: "First", latitude: 40.7154, longitude: -73.9614)
    let second = Place(id: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!, householdID: household,
      name: "Second", latitude: 40.7154, longitude: -73.9614)
    let far = Place(id: UUID(), householdID: household, name: "Far", latitude: 40.7244, longitude: -73.9614)
    let outsider = Place(id: UUID(), householdID: UUID(), name: "Outside", latitude: 40.7144, longitude: -73.9614)
    let nearest = PlaceDistance.nearest(to: origin, among: [far, second, origin, outsider, first])
    #expect(nearest.map(\.place.id) == [first.id, second.id, far.id])
    #expect(abs(nearest[0].meters - 111.2) < 1)
    #expect(PlaceDistance.text(30) == "100 ft")
    #expect(PlaceDistance.text(160) == "500 ft")
    #expect(PlaceDistance.text(162) == "0.1 mi")
    #expect(PlaceDistance.text(1500) == "0.9 mi")
  }
}
