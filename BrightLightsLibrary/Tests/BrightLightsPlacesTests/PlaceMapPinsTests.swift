import Foundation
import BrightLightsSchema
import BrightLightsPlaces
import Testing

struct PlaceMapPinsTests {
  @Test func keepsOpenCardPlaceVisibleWhenFiltersHideIt() {
    let filtered = makePlace("Invented Food Place")
    let openCard = makePlace("Invented Saved Bar")

    #expect(PlaceMapPins.visiblePlaces(filteredPlaces: [filtered], cardPlace: openCard) == [filtered, openCard])
  }

  @Test func leavesFilteredPlacesAloneWhenNoMapCardIsOpen() {
    let filtered = [makePlace("Invented Food Place"), makePlace("Invented Restaurant")]

    #expect(PlaceMapPins.visiblePlaces(filteredPlaces: filtered, cardPlace: nil) == filtered)
  }

  private func makePlace(_ name: String) -> Place {
    Place(id: UUID(), householdID: UUID(), name: name, latitude: 40.71, longitude: -73.95)
  }
}
