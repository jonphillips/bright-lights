import BrightLightsSchema
import Foundation

public enum NearRadius: CaseIterable, Sendable {
  case quarterMile, halfMile, mile

  public var meters: Double {
    switch self {
    case .quarterMile: 402
    case .halfMile: 805
    case .mile: 1_609
    }
  }

  public var title: String {
    switch self {
    case .quarterMile: "¼ mi"
    case .halfMile: "½ mi"
    case .mile: "1 mi"
    }
  }
}

public struct PlaceNearness: Equatable, Sendable {
  public var latitude: Double
  public var longitude: Double
  public var radius: NearRadius

  public init(latitude: Double, longitude: Double, radius: NearRadius) {
    self.latitude = latitude
    self.longitude = longitude
    self.radius = radius
  }

  public func distance(to place: Place) -> Double {
    PlaceDistance.meters(from: latitude, longitude, to: place.latitude, place.longitude)
  }

  public static func shouldRefresh(from old: (Double, Double), to new: (Double, Double)) -> Bool {
    // The Places brief uses 25 m to prevent small location fluctuations from reshuffling rows.
    PlaceDistance.meters(from: old.0, old.1, to: new.0, new.1) > 25
  }
}
