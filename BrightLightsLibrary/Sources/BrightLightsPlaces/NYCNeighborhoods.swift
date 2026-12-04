import Foundation
import BrightLightsSchema

public enum NYCNeighborhoods {
  private struct Dataset: Decodable { let areas: [Area] }
  private struct Area: Decodable { let name: String; let polygons: [[[[Double]]]] }
  private static let areas: [Area] = {
    guard let url = Bundle.module.url(forResource: "nyc-neighborhoods", withExtension: "json"),
      let data = try? Data(contentsOf: url), let dataset = try? JSONDecoder().decode(Dataset.self, from: data) else { return [] }
    return dataset.areas
  }()

  public static var resourceByteCount: Int {
    Bundle.module.url(forResource: "nyc-neighborhoods", withExtension: "json")
      .flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } ?? 0
  }

  public static func name(at latitude: Double, longitude: Double) -> String? {
    guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
    for area in areas where area.polygons.contains(where: { polygonContains(longitude: longitude, latitude: latitude, rings: $0) }) {
      return area.name
    }
    return nil
  }

  private static func polygonContains(longitude: Double, latitude: Double, rings: [[[Double]]]) -> Bool {
    guard let exterior = rings.first, contains(longitude: longitude, latitude: latitude, ring: exterior) else { return false }
    return !rings.dropFirst().contains { contains(longitude: longitude, latitude: latitude, ring: $0) }
  }

  private static func contains(longitude: Double, latitude: Double, ring: [[Double]]) -> Bool {
    guard ring.count > 2 else { return false }
    var inside = false
    var previous = ring[ring.count - 1]
    for current in ring {
      guard previous.count >= 2, current.count >= 2 else { previous = current; continue }
      let x1 = previous[0], y1 = previous[1], x2 = current[0], y2 = current[1]
      if (y1 > latitude) != (y2 > latitude), longitude < (x2 - x1) * (latitude - y1) / (y2 - y1) + x1 { inside.toggle() }
      previous = current
    }
    return inside
  }
}

public extension LabelSuggestions {
  static func neighborhood(name: String?, vocabulary: PlaceVocabulary) -> LabelSuggestion? {
    guard let name, let facet = vocabulary.facets.first(where: { $0.seedKey == .neighborhood }) else { return nil }
    if let label = facet.labels.first(where: { PlaceLabel.normalized($0.name) == PlaceLabel.normalized(name) }) {
      return LabelSuggestion(facetID: facet.id, value: .existing(label.id), source: .map)
    }
    return LabelSuggestion(facetID: facet.id,
      value: .new(name: name, closest: closestLabelID(to: name, in: facet.labels)), source: .map)
  }
}
