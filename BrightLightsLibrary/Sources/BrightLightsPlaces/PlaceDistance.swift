import BrightLightsSchema
import Foundation

public enum PlaceDistance {
  public static func meters(from latitude: Double, _ longitude: Double, to otherLatitude: Double, _ otherLongitude: Double) -> Double {
    let radians = Double.pi / 180
    let dLat = (otherLatitude - latitude) * radians
    let dLon = (otherLongitude - longitude) * radians
    let a = pow(sin(dLat / 2), 2) + cos(latitude * radians) * cos(otherLatitude * radians) * pow(sin(dLon / 2), 2)
    return 6_371_000 * 2 * asin(sqrt(min(1, max(0, a))))
  }

  public static func text(_ meters: Double) -> String {
    let miles = meters / 1609.344
    if miles < 0.1 {
      let feet = (meters * 3.28084 / 50).rounded() * 50
      return "\(Int(feet)) ft"
    }
    return String(format: "%.1f mi", miles)
  }

  public static func nearest(to place: Place, among places: [Place]) -> [(place: Place, meters: Double)] {
    places.filter { $0.id != place.id && $0.householdID == place.householdID }.map {
      ($0, meters(from: place.latitude, place.longitude, to: $0.latitude, $0.longitude))
    }.sorted {
      if $0.1 != $1.1 { return $0.1 < $1.1 }
      return $0.0.id.uuidString < $1.0.id.uuidString
    }
  }
}
