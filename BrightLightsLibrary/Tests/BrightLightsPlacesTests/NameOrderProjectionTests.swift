@testable import BrightLightsPlaces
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
  @Test func listNamesCompareWholeWordsAndIgnoreFormatting() {
    for (place, listed) in [("Arthur", "arthur"), ("Invented Bakery", "Invented Bakery Greenpoint"),
      ("The Café", "Cafe"), ("A & B", "A B")] {
      #expect(!PlaceListNames.differ(place: place, listed: listed))
    }
    #expect(!PlaceListNames.differ(place: "D’Angelo Cafe", listed: "DAngelo Cafe"))
    #expect(!PlaceListNames.differ(place: "L’Artusi", listed: "L Artusi"))
    #expect(PlaceListNames.differ(place: "O’Malley’s Pub", listed: "Malley’s Pub"))
    #expect(!PlaceListNames.differ(place: "'The Café'", listed: "Cafe Greenpoint"))
    #expect(!PlaceListNames.differ(place: "한 Cafe", listed: "\u{1112}\u{1161}\u{11AB} Cafe"))
    #expect(!PlaceListNames.differ(place: "Cafe Cafe", listed: "Cybercafe Cafe Cafe"))
    #expect(PlaceListNames.differ(place: "Bom", listed: "Bombay Kitchen"))
    #expect(PlaceListNames.starsAvailable(ratings: []))
    #expect(PlaceListNames.starsAvailable(ratings: ["★", "★★"]))
    #expect(!PlaceListNames.starsAvailable(ratings: ["8.4"]))
  }

  @Test func searchWorkIsBoundedAndOverlapsAreChecked() {
    let text = Array(String(repeating: "aaaa", count: 400).utf8)
    let target = Array("aaa".utf8)
    let result = PlaceListNames.contains(text, target: target, starts: [1], ends: [4])
    #expect(result.found)
    let almost = Array((String(repeating: "a", count: 400) + "b").utf8)
    let missing = PlaceListNames.contains(text, target: almost, starts: [0], ends: [text.count])
    #expect(!missing.found)
    #expect(missing.comparisons < 4 * (text.count + almost.count))
  }

  @Test func currentEntriesSortByPlaceName() {
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    let household = UUID()
    let places = ["Alpha", "Zebra"].map {
      Place(id: UUID(), householdID: household, name: $0, latitude: 40.7, longitude: -73.9)
    }
    let entries = zip(places, ["Z printed", "A printed"]).map { place, name in
      PlaceListEntry(id: UUID(), listID: household, placeID: place.id, rank: nil,
        nameAsListed: name, firstSeenOn: now, createdAt: now, updatedAt: now)
    }
    #expect(PlaceListProjection(entries: entries, places: places).rows.map(\.place.name) == ["Alpha", "Zebra"])
    var crowd = entries
    for index in crowd.indices { crowd[index].mentions = 2 }
    #expect(PlaceListProjection(entries: crowd, places: places).rows.map(\.place.name) == ["Alpha", "Zebra"])
  }
}
