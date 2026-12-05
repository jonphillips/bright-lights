import MapPlacesKit
import Testing
@testable import BrightLights

struct PlaceMapActionTests {
  @Test func titleDistinguishesNewAndSavedMapPlaces() {
    let newPlace = MapPlace(
      id: UUID(), name: "Invented Cafe", latitude: 40.71, longitude: -73.95,
      mapItemIdentifier: "invented-cafe"
    )
    let savedPlace = MapPlace(
      id: UUID(), name: "Invented Theater", latitude: 40.72, longitude: -73.96,
      mapItemIdentifier: "invented-theater"
    )

    #expect(PlaceMapAction.title(for: newPlace, savedIdentifiers: ["invented-theater"]) == "Add place")
    #expect(PlaceMapAction.title(for: savedPlace, savedIdentifiers: ["invented-theater"]) == "Open place")
  }
}
