import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import MapPlacesKit
import Testing

@Suite struct CrowdListEntriesTests {
  @Test func mergesRowsForOneMapPlaceUsingTheLargestCountAndFirstAvailableDetails() throws {
    let contract = try BLPlacesContract.decode(#"""
      BL-PLACES v1
      {"title":"Thread","source":{"url":"https://reddit.com/r/food/comments/abc/thread","publisher":"r/food","coverage":"whole"},"places":[{"name":"First name","why":"Reason","mentions":6},{"name":"Second name","why":"Reason","mentions":8,"quotes":[{"text":"Invented quote"}],"dishes":[{"name":"Invented dish","mentions":5}]}]}
      """#)
    let matched = MapPlace(id: UUID(), name: "Invented Cafe", latitude: 40.7, longitude: -73.9, mapItemIdentifier: "same-map-id")
    let entries = CrowdListEntries.make(contract: contract, matches: [.matched(matched), .matched(matched)], skipped: [])
    #expect(entries.count == 1)
    #expect(entries[0].nameAsListed == "First name")
    #expect(entries[0].mentions == 8)
    #expect(entries[0].blurb == "Invented quote")
    #expect(entries[0].detailsAsListed == "Invented dish 5×")
  }

  @Test func skipsUnmatchedAndSkippedRowsAndFormatsDishCountsByCoverage() throws {
    let contract = try BLPlacesContract.decode(#""# + """
      {"title":"Thread","source":{"url":"https://reddit.com/r/food/comments/abc/thread","publisher":"r/food","coverage":"partial"},"places":[
        {"name":"Count one","why":"Reason","mentions":1,"dishes":[{"name":"Solo","mentions":1}]},
        {"name":"Unmatched","why":"Reason","mentions":3},
        {"name":"Skipped","why":"Reason","mentions":4},
        {"name":"Dish counts","why":"Reason","mentions":6,"dishes":[{"name":"Soup","mentions":4},{"name":"Rice","mentions":1},{"name":"Tea"}]}
      ]}
      """)
    let first = MapPlace(id: UUID(), name: "Count one", latitude: 40.7, longitude: -73.9)
    let fourth = MapPlace(id: UUID(), name: "Dish counts", latitude: 40.71, longitude: -73.91)
    let entries = CrowdListEntries.make(contract: contract,
      matches: [.matched(first), .notFound, .matched(MapPlace(id: UUID(), name: "Skipped", latitude: 40, longitude: -73)), .matched(fourth)],
      skipped: [2])

    #expect(entries.count == 2)
    #expect(entries[0].mentions == 1)
    #expect(entries[0].detailsAsListed == "Solo")
    #expect(entries[1].detailsAsListed == "Soup 4+ · Rice · Tea")
    #expect(CrowdDishLine.text(dishes: contract.places[3].dishes, coverage: .whole) == "Soup 4× · Rice · Tea")
    #expect(CrowdDishLine.text(dishes: [], coverage: .partial) == nil)
    #expect(CrowdCount.text(mentions: 1, coverage: .whole) == nil)
  }
}
