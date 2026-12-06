import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import MapPlacesKit
import Testing

@Suite struct PlaceMapSearchTests {
  private let householdID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

  @Test func matchesPrefixesBeforeContainsIgnoringCaseAndAccentsAcrossAllPlaces() {
    let prefix = makePlace("Café Mogador")
    let secondPrefix = makePlace("Cafe China")
    let contains = makePlace("The Café at the Met")
    let otherHousehold = makePlace("Cafe Habana", householdID: UUID())

    let result = PlaceMapSearchResult.matchingPlaces(
      [contains, otherHousehold, secondPrefix, prefix], householdID: householdID, query: "CAFE"
    )

    #expect(result.map(\.id) == [secondPrefix.id, prefix.id, contains.id])
  }

  @Test func capsOurPlacesAtFiveAndIgnoresListFilters() {
    let places = (1...7).map { makePlace("Cafe \($0)") }
    let result = PlaceMapSearchResult.matchingPlaces(
      places, householdID: householdID, query: "cafe", limit: 5
    )

    #expect(result.count == 5)
    #expect(Set(result.map(\.id)) == Set(places.prefix(5).map(\.id)))
  }

  @Test func resolvedAppleMapDuplicateAppearsOnlyUnderOurPlaces() {
    let ours = makePlace("My name for it", mapItemIdentifier: "maps-id")
    let duplicate = MapPlace(
      id: UUID(), name: "Apple Maps name", latitude: 40.7, longitude: -73.9,
      mapItemIdentifier: "maps-id"
    )
    let other = MapPlaceSearchResult.place(MapPlace(
      id: UUID(), name: "Different", latitude: 40.7, longitude: -73.8,
      mapItemIdentifier: "different-id"
    ))
    let suggestion = MapPlaceSuggestion(id: UUID(), title: "Apple Maps name", subtitle: "Brooklyn")

    let result = PlaceMapSearchResult.merged(
      ourPlaces: [ours], appleResults: [.place(duplicate), .suggestion(suggestion), other],
      resolvedSuggestions: [suggestion.id: duplicate]
    )

    #expect(result.count == 2)
    #expect(result.first == .ourPlace(ours))
    #expect(result.last == .appleMap(other))
  }

  @Test func pickingSelectsAnExistingCardOrAnAppleMapItem() {
    let ours = makePlace("Saved", mapItemIdentifier: "maps-id")
    let existingCandidate = MapPlace(
      id: UUID(), name: "Saved", latitude: ours.latitude, longitude: ours.longitude,
      mapItemIdentifier: "maps-id"
    )
    let newCandidate = MapPlace(id: UUID(), name: "New", latitude: 40.7, longitude: -73.9)

    #expect(PlaceMapSearchResult.selection(for: existingCandidate, savedPlaces: [ours]) == .card(ours.id))
    #expect(PlaceMapSearchResult.selection(for: newCandidate, savedPlaces: [ours]) == .mapItem(newCandidate))
  }

  private func makePlace(_ name: String, householdID: UUID? = nil, mapItemIdentifier: String? = nil) -> Place {
    Place(
      id: UUID(), householdID: householdID ?? self.householdID, name: name,
      latitude: 40.7, longitude: -73.9, mapItemIdentifier: mapItemIdentifier
    )
  }
}
