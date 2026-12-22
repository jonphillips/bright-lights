import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct PlaceNearnessTests {
  private func place(_ name: String, latitude: Double, kind: PlaceKind = .food) -> Place {
    Place(id: UUID(), householdID: UUID(), name: name, latitude: latitude, longitude: -73.9614,
      kind: kind, meals: Meals([]), standing: .toTry(.normal))
  }

  @Test func apartmentOriginOrdersAndExcludesDistantPlaces() {
    let near = PlaceNearness(latitude: 40.7144, longitude: -73.9614, radius: .halfMile)
    let closest = place("Closest", latitude: 40.7145)
    let middle = place("Middle", latitude: 40.7160)
    let farther = place("Farther", latitude: 40.7190)
    let outside = place("Outside", latitude: 40.73)
    let sheet = PlaceCheckSheet(places: [outside, farther, closest, middle], visits: [], filter: PlaceFilter(near: near))
    let rows = sheet.groups.flatMap(\.rows)
    #expect(rows.map(\.place.id) == [closest.id, middle.id, farther.id])
    #expect(rows.allSatisfy { $0.distanceMeters != nil && $0.distanceMeters! <= NearRadius.halfMile.meters })
  }

  @Test func distancesAndFormatting() {
    let distance = PlaceDistance.meters(from: 40.7144, -73.9614, to: 40.7154, -73.9614)
    #expect(abs(distance - 111.2) < 0.2)
    #expect(PlaceDistance.text(30) == "100 ft")
    #expect(PlaceDistance.text(160) == "500 ft")
    #expect(PlaceDistance.text(1_500) == "0.9 mi")
    #expect(!PlaceNearness.shouldRefresh(from: (40.7144, -73.9614), to: (40.7145, -73.9614)))
    #expect(PlaceNearness.shouldRefresh(from: (40.7144, -73.9614), to: (40.7148, -73.9614)))
  }

  @Test func radiiFilterAndSortWithinStandingGroups() {
    let close = place("Zebra", latitude: 40.7145)
    let farther = place("Apple", latitude: 40.7189)
    let outside = place("Outside", latitude: 40.7270)
    let tie = place("Bee", latitude: 40.7145)
    let places = [outside, farther, close, tie]
    for radius in NearRadius.allCases {
      let near = PlaceNearness(latitude: 40.7144, longitude: -73.9614, radius: radius)
      let sheet = PlaceCheckSheet(places: places, visits: [], filter: PlaceFilter(kind: .food, near: near))
      let rows = sheet.groups.flatMap(\.rows)
      #expect(rows.prefix(2).map(\.place.id) == [tie.id, close.id])
      #expect(rows.allSatisfy { ($0.distanceMeters ?? .infinity) <= radius.meters })
      #expect(rows.contains { $0.place.id == farther.id } == (radius != .quarterMile))
      #expect(rows.contains { $0.place.id == outside.id } == (radius == .mile))
    }
  }

  @Test func eachRadiusKeepsOnlyPlacesInsideItsBoundary() {
    for radius in NearRadius.allCases {
      let near = PlaceNearness(latitude: 0, longitude: 0, radius: radius)
      // Convert meters to degrees using the same mean Earth radius as PlaceDistance.
      let degreesPerMeter = 180 / (Double.pi * 6_371_000)
      var inside = place("Inside", latitude: (radius.meters - 1) * degreesPerMeter)
      var outside = place("Outside", latitude: (radius.meters + 1) * degreesPerMeter)
      inside.longitude = 0
      outside.longitude = 0
      let filter = PlaceFilter(near: near)
      #expect(filter.includes(inside))
      #expect(!filter.includes(outside))
    }
  }

  @Test func locationIsScreenOnlyAndCombinesWithKind() {
    let food = place("Food", latitude: 40.7144)
    let park = place("Park", latitude: 40.7144, kind: .park)
    let near = PlaceNearness(latitude: 40.7144, longitude: -73.9614, radius: .halfMile)
    let filter = PlaceFilter(kind: .food, near: near)
    #expect(filter.query == PlaceFilter(kind: .food).query)
    #expect(filter.filtered([food, park]).map(\.id) == [food.id])
    #expect(PlaceCheckSheet(places: [food], visits: []).groups.first?.rows.first?.distanceMeters == nil)
  }

  @Test func combinesWithTheListFilter() {
    let listed = place("Listed", latitude: 40.7145)
    let unlisted = place("Unlisted", latitude: 40.7145)
    let listedFar = place("Listed far", latitude: 40.7270)
    let list = PlaceList(id: UUID(), householdID: listed.householdID, title: "Best", publisher: "Eater",
      pageURL: "https://example.com/best", importedAt: .now, createdAt: .now, updatedAt: .now)
    let entries = [listed, listedFar].enumerated().map { index, place in
      PlaceListEntry(id: UUID(), listID: list.id, placeID: place.id, rank: index + 1, nameAsListed: place.name,
        firstSeenOn: .now, createdAt: .now, updatedAt: .now)
    }
    let memberships = PlaceListMembershipProjection.make(lists: [list], entries: entries)
    let near = PlaceNearness(latitude: 40.7144, longitude: -73.9614, radius: .halfMile)
    let filter = PlaceFilter(listChoice: .list(list.id), memberships: memberships, near: near)
    #expect(filter.filtered([listed, unlisted, listedFar]).map(\.id) == [listed.id])
  }
}
