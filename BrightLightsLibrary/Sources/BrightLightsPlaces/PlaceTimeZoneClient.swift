import Dependencies
import Foundation
import MapKit

public struct PlaceTimeZoneClient: Sendable {
  public var timeZoneID: @Sendable (Double, Double) async -> String?

  public init(timeZoneID: @escaping @Sendable (Double, Double) async -> String?) {
    self.timeZoneID = timeZoneID
  }

  public static let live = Self { latitude, longitude in
    let location = CLLocation(latitude: latitude, longitude: longitude)
    guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
    let items = try? await request.mapItems
    return items?.first?.timeZone?.identifier
  }
}

private enum PlaceTimeZoneClientKey: DependencyKey {
  static let liveValue = PlaceTimeZoneClient.live
  static let testValue = PlaceTimeZoneClient(timeZoneID: { _, _ in nil })
}

extension DependencyValues {
  public var placeTimeZoneClient: PlaceTimeZoneClient {
    get { self[PlaceTimeZoneClientKey.self] }
    set { self[PlaceTimeZoneClientKey.self] = newValue }
  }
}
