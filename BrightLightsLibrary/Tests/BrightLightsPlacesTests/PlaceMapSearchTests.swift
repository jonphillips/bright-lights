import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import MapPlacesKit
import Testing

@Suite struct PlaceMapSearchTests {
  private let householdID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

  @Test func listSearchUsesAllHouseholdPlacesRegardlessOfStandingOrKind() {
    var places = (1...7).map { makePlace("Café Invented \($0)") }
    places[0].standing = .notForUs
    places[1].kind = .food
    places.append(makePlace("The Café Annex"))
    places.append(makePlace("Café Elsewhere", householdID: UUID()))
    let foodFilter = PlaceFilter(kind: .food)
    #expect(!foodFilter.filtered(places).contains { $0.id == places[0].id })
    let result = PlaceCheckSheet.searching(places, householdID: householdID, query: " CAFE ",
      visits: [], filter: foodFilter, today: .now)
    #expect(result.filteredPlaces.count == 8)
    #expect(result.groups.flatMap(\.rows).contains { $0.place.standing == .notForUs })
    #expect(PlaceCheckSheet.searching(places, householdID: householdID, query: "invented",
      visits: [], filter: foodFilter, today: .now).filteredPlaces.count == 7)
    #expect(PlaceCheckSheet.searching(places, householdID: householdID, query: "   ",
      visits: [], filter: foodFilter, today: .now).filteredPlaces.isEmpty)
  }

  @Test func matchesPrefixesBeforeContainsIgnoringCaseAndAccentsAcrossAllPlaces() {
    let prefix = makePlace("Café Sample Two")
    let secondPrefix = makePlace("Cafe Sample One")
    let contains = makePlace("The Sample Café Annex")
    let otherHousehold = makePlace("Cafe Sample Elsewhere", householdID: UUID())

    let result = PlaceMapSearchResult.matchingPlaces(
      [contains, otherHousehold, secondPrefix, prefix], householdID: householdID, query: "CAFE"
    )

    #expect(result.map(\.id) == [secondPrefix.id, prefix.id, contains.id])
  }

  @Test func capsOurPlacesAtFive() {
    let places = (1...7).map { makePlace("Cafe \($0)") }
    let result = PlaceMapSearchResult.matchingPlaces(
      places, householdID: householdID, query: "cafe"
    )

    #expect(result.count == 5)
    #expect(Set(result.map(\.id)) == Set(places.prefix(5).map(\.id)))
  }

  @Test func neighborhoodCenterUsesTheBundledNeighborhoodPolygon() {
    let center = NYCNeighborhoods.center(named: "williamsburg")
    #expect(center?.name == "Williamsburg")
    #expect((center?.latitude ?? 0) > 40.5)
    #expect((center?.latitude ?? 90) < 41)
    #expect((center?.longitude ?? 0) < -73.8)
    #expect(NYCNeighborhoods.center(named: "Invented Nowhere") == nil)
  }

  @Test func neighborhoodCenterIsTheOuterRingMeanOfTheLargestPolygon() {
    let square: [[[Double]]] = [[[0, 0], [2, 0], [2, 2], [0, 2], [0, 0]], [[0.5, 0.5], [1, 0.5], [1, 1], [0.5, 0.5]]]
    let islet: [[[Double]]] = [[[10, 10], [10.1, 10], [10.1, 10.1], [10, 10]]]
    let center = NYCNeighborhoods.center(of: [islet, square])
    #expect(center?.latitude == 1)
    #expect(center?.longitude == 1)
    #expect(NYCNeighborhoods.center(of: []) == nil)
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

  @Test func appleMapResultForASavedPlaceUnderAnotherNameShowsUnderOurPlaces() {
    let ours = makePlace("My name for it", mapItemIdentifier: "maps-id")
    let match = MapPlace(
      id: UUID(), name: "Apple Maps name", latitude: 40.7, longitude: -73.9,
      mapItemIdentifier: "maps-id"
    )
    let suggestion = MapPlaceSuggestion(id: UUID(), title: "Apple Maps name", subtitle: "Brooklyn")

    let result = PlaceMapSearchResult.merged(
      ourPlaces: [], appleResults: [.place(match), .suggestion(suggestion)],
      savedPlaces: [ours], resolvedSuggestions: [suggestion.id: match]
    )

    #expect(result == [.ourPlace(ours)])
  }

  @Test func unresolvedAppleSuggestionRemainsVisible() {
    let suggestion = MapPlaceSuggestion(id: UUID(), title: "Sample Place", subtitle: "Brooklyn")

    let result = PlaceMapSearchResult.merged(ourPlaces: [], appleResults: [.suggestion(suggestion)])

    #expect(result == [.appleMap(.suggestion(suggestion))])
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

  @Test func failedSuggestionResolutionMakesNoSelection() {
    #expect(PlaceMapSearchResult.selection(for: nil, savedPlaces: []) == nil)
  }

  private func makePlace(_ name: String, householdID: UUID? = nil, mapItemIdentifier: String? = nil) -> Place {
    Place(
      id: UUID(), householdID: householdID ?? self.householdID, name: name,
      latitude: 40.7, longitude: -73.9, mapItemIdentifier: mapItemIdentifier
    )
  }
}
