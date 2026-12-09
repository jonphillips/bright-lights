import BrightLightsSchema
import Foundation

public enum PlaceMapPins {
  public static func visiblePlaces(filteredPlaces: [Place], cardPlace: Place?) -> [Place] {
    guard let cardPlace, !filteredPlaces.contains(where: { $0.id == cardPlace.id }) else {
      return filteredPlaces
    }
    return filteredPlaces + [cardPlace]
  }
}
