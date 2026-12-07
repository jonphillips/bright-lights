import BrightLightsSchema
import Foundation
import MapPlacesKit
import CoreLocation

public enum PlaceMapAction {
  case add
  case open(Place)

  public static func resolve(candidate: MapPlace, savedPlaces: [Place]) -> Self {
    guard let identifier = candidate.mapItemIdentifier,
      let place = savedPlaces.first(where: { $0.mapItemIdentifier == identifier }) else { return .add }
    return .open(place)
  }

  public static func ownedPlace(at coordinate: CLLocationCoordinate2D, savedPlaces: [Place]) -> Place? {
    let tap = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
    return savedPlaces.compactMap { place -> (Place, CLLocationDistance)? in
      let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
      let distance = tap.distance(from: location)
      return distance <= 8 ? (place, distance) : nil
    }.sorted {
      if $0.1 != $1.1 { return $0.1 < $1.1 }
      return $0.0.id.uuidString < $1.0.id.uuidString
    }.first?.0
  }

  public var title: String {
    switch self {
    case .add: "Add place"
    case .open: "Open place"
    }
  }

  public var systemImage: String {
    switch self {
    case .add: "plus"
    case .open: "arrow.right.circle"
    }
  }
}

public enum PlaceMapSearchSelection: Equatable, Sendable {
  case card(Place.ID)
  case mapItem(MapPlace)
}

public enum PlaceMapSearchResult: Identifiable, Equatable, Sendable {
  case ourPlace(Place)
  case appleMap(MapPlaceSearchResult)

  public var id: String {
    switch self {
    case let .ourPlace(place): "place-\(place.id)"
    case let .appleMap(result): "maps-\(result.id)"
    }
  }

  public static func matchingPlaces(
    _ places: [Place], householdID: UUID, query: String, limit: Int = 5
  ) -> [Place] {
    let foldedQuery = fold(query)
    guard !foldedQuery.isEmpty, limit > 0 else { return [] }
    return places
      .filter { $0.householdID == householdID && fold($0.name).contains(foldedQuery) }
      .sorted {
        let leftPrefix = fold($0.name).hasPrefix(foldedQuery)
        let rightPrefix = fold($1.name).hasPrefix(foldedQuery)
        if leftPrefix != rightPrefix { return leftPrefix }
        let comparison = fold($0.name).localizedStandardCompare(fold($1.name))
        if comparison != .orderedSame { return comparison == .orderedAscending }
        return $0.id.uuidString < $1.id.uuidString
      }
      .prefix(limit)
      .map { $0 }
  }

  /// Our places, then Apple Maps. An Apple Maps result that is one of our saved places (same
  /// `mapItemIdentifier`) shows once, under Our places, even when our name for it doesn't match
  /// the query.
  public static func merged(
    ourPlaces: [Place], appleResults: [MapPlaceSearchResult],
    savedPlaces: [Place]? = nil,
    resolvedSuggestions: [UUID: MapPlace] = [:]
  ) -> [Self] {
    let savedByIdentifier = Dictionary(
      (savedPlaces ?? ourPlaces).compactMap { place in place.mapItemIdentifier.map { ($0, place) } },
      uniquingKeysWith: { first, _ in first }
    )
    var local = ourPlaces
    var maps: [MapPlaceSearchResult] = []
    for result in appleResults {
      let mapPlace: MapPlace?
      switch result {
      case let .place(place): mapPlace = place
      case let .suggestion(suggestion): mapPlace = resolvedSuggestions[suggestion.id]
      }
      guard let identifier = mapPlace?.mapItemIdentifier, let saved = savedByIdentifier[identifier] else {
        maps.append(result)
        continue
      }
      if !local.contains(where: { $0.id == saved.id }) { local.append(saved) }
    }
    return local.map(Self.ourPlace) + maps.map(Self.appleMap)
  }

  public static func selection(for candidate: MapPlace?, savedPlaces: [Place]) -> PlaceMapSearchSelection? {
    guard let candidate else { return nil }
    if let identifier = candidate.mapItemIdentifier,
       let existing = savedPlaces.first(where: { $0.mapItemIdentifier == identifier }) {
      return .card(existing.id)
    }
    return .mapItem(candidate)
  }

  private static func fold(_ value: String) -> String {
    value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
