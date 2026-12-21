import BrightLightsPlaces
import Foundation

/// Walking minutes from one coordinate to another. A missing value means Apple Maps did not answer.
public struct WalkingTimeClient: Sendable {
  public var minutes: @Sendable (_ fromLatitude: Double, _ fromLongitude: Double,
    _ toLatitude: Double, _ toLongitude: Double) async -> Int?

  public init(minutes: @escaping @Sendable (Double, Double, Double, Double) async -> Int?) {
    self.minutes = minutes
  }

  public static let live = WalkingTimeClient { fromLatitude, fromLongitude, toLatitude, toLongitude in
    return await TravelTimeClient.liveValue.minutes(
      Coordinate(latitude: fromLatitude, longitude: fromLongitude),
      Coordinate(latitude: toLatitude, longitude: toLongitude), .walking, nil)
  }
}
