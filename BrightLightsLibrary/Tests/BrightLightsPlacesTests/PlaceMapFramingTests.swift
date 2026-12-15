import BrightLightsPlaces
import Testing

struct PlaceMapFramingTests {
  @Test func paddedBox() throws {
    let region = try #require(PlaceMapFraming.region(latitudes: [40, 41], longitudes: [-74, -73]))
    #expect(region.latitude == 40.5)
    #expect(region.longitude == -73.5)
    #expect(region.latitudeDelta == 1.3)
    #expect(region.longitudeDelta == 1.3)
  }

  @Test func minimumSpan() throws {
    let single = try #require(PlaceMapFraming.region(latitudes: [40.7], longitudes: [-73.9]))
    #expect(single.latitudeDelta == 0.006)
    #expect(single.longitudeDelta == 0.006)
    let narrow = try #require(PlaceMapFraming.region(latitudes: [40.7, 40.701], longitudes: [-73.9, -73.901]))
    #expect(narrow.latitudeDelta == 0.006)
    #expect(narrow.longitudeDelta == 0.006)
    #expect(abs(narrow.latitude - 40.7005) < 1e-9)
    #expect(abs(narrow.longitude - -73.9005) < 1e-9)
  }

  @Test func empty() {
    #expect(PlaceMapFraming.region(latitudes: [], longitudes: []) == nil)
  }
}
