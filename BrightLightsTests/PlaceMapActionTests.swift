import Foundation
import MapPlacesKit
import BrightLightsSchema
import Testing
@testable import BrightLights

struct PlaceMapActionTests {
  @Test func actionDistinguishesNewAndSavedMapPlaces() {
    let newPlace = MapPlace(
      id: UUID(), name: "Invented Cafe", latitude: 40.71, longitude: -73.95,
      mapItemIdentifier: "invented-cafe"
    )
    let savedPlace = Place(
      id: UUID(), householdID: UUID(), name: "Invented Theater", latitude: 40.72, longitude: -73.96,
      mapItemIdentifier: "invented-theater"
    )

    let add = PlaceMapAction.resolve(candidate: newPlace, savedPlaces: [savedPlace])
    let open = PlaceMapAction.resolve(candidate: MapPlace(
      id: UUID(), name: "Invented Theater", latitude: 40.72, longitude: -73.96,
      mapItemIdentifier: "invented-theater"
    ), savedPlaces: [savedPlace])
    #expect(add.title == "Add place")
    #expect(add.systemImage == "plus")
    #expect(open.title == "Open place")
    #expect(open.systemImage == "arrow.right.circle")
    if case let .open(place) = open {
      #expect(place == savedPlace)
    } else {
      Issue.record("Expected an open action for the saved invented place")
    }
  }
}
