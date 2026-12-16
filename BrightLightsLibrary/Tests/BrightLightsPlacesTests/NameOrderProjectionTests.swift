import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct NameOrderProjectionTests {
  @Test func placeGroupsAndUnrankedEntriesUseFiledNames() {
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    let household = UUID()
    let places = ["Gage & Tollner", "The Four Horsemen", "Eataly"].map {
      Place(id: UUID(), householdID: household, name: $0, latitude: 40.7, longitude: -73.9, kind: .food)
    }
    let expected = ["Eataly", "The Four Horsemen", "Gage & Tollner"]
    #expect(PlaceCheckSheet(places: places, visits: [], today: now).groups.first?.rows.map(\.place.name) == expected)
    let entries = places.map { place in
      PlaceListEntry(id: UUID(), listID: household, placeID: place.id, rank: nil,
        nameAsListed: place.name, firstSeenOn: now, createdAt: now, updatedAt: now)
    }
    #expect(PlaceListProjection(entries: entries, places: places).rows.map(\.entry.nameAsListed) == expected)
  }
}
