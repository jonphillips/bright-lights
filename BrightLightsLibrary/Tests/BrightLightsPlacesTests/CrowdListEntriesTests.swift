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
}
