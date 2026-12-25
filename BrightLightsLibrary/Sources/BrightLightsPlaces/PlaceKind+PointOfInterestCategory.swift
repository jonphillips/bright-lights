import BrightLightsSchema
import MapKit

public extension PlaceKind {
  /// Maps the raw `MKPointOfInterestCategory` value `MapPlace` carries (`MKPOICategoryRestaurant`, not
  /// `restaurant`), so the cases are matched through the SDK's own constants. A place we already have, shown as a
  /// map result, carries our own raw value there instead, which keeps its kind.
  init(pointOfInterestCategory rawValue: String?) {
    guard let rawValue else {
      self = .other
      return
    }
    if let kind = PlaceKind(rawValue: rawValue) {
      self = kind
      return
    }
    switch MKPointOfInterestCategory(rawValue: rawValue) {
    case .restaurant, .bakery, .foodMarket: self = .food
    case .cafe: self = .coffee
    case .nightlife, .brewery, .winery, .distillery: self = .drink
    case .park, .nationalPark, .beach: self = .park
    case .store: self = .shop
    case .museum, .landmark, .castle, .musicVenue, .theater, .planetarium, .aquarium, .zoo: self = .sight
    case .amusementPark, .bowling, .goKart, .miniGolf, .rockClimbing, .skating, .spa, .fitnessCenter, .stadium:
      self = .activity
    default: self = .other
    }
  }
}
