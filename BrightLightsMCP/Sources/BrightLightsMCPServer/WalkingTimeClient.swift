import CoreLocation
import Foundation
import MapKit

/// Walking minutes from one coordinate to another. A missing value means Apple Maps did not answer.
public struct WalkingTimeClient: Sendable {
  public var minutes: @Sendable (_ fromLatitude: Double, _ fromLongitude: Double,
    _ toLatitude: Double, _ toLongitude: Double) async -> Int?

  public init(minutes: @escaping @Sendable (Double, Double, Double, Double) async -> Int?) {
    self.minutes = minutes
  }

  public static let live = WalkingTimeClient { fromLatitude, fromLongitude, toLatitude, toLongitude in
    let source = MKMapItem(location: CLLocation(latitude: fromLatitude, longitude: fromLongitude), address: nil)
    let destination = MKMapItem(location: CLLocation(latitude: toLatitude, longitude: toLongitude), address: nil)
    let request = MKDirections.Request()
    request.source = source
    request.destination = destination
    request.transportType = .walking
    do {
      let response = try await MKDirections(request: request).calculateETA()
      return Int(ceil(response.expectedTravelTime / 60))
    } catch {
      return nil
    }
  }
}
