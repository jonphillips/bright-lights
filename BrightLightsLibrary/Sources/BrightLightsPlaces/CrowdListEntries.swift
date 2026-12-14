import BrightLightsSchema
import Foundation
import MapPlacesKit

/// Review-dependent projection from chat rows to the household's matched places.
public enum CrowdListEntries {
  public static func make(contract: BLPlacesContract, matches: [ListMatch], skipped: Set<Int>,
    savedPlaceIDs: [Int: UUID] = [:]) -> [PlaceListImportEntry] {
    guard let source = contract.source else { return [] }
    var order: [String] = []
    var entries: [String: PlaceListImportEntry] = [:]
    for (index, incoming) in contract.places.enumerated() {
      guard !skipped.contains(index), matches.indices.contains(index), case let .matched(place) = matches[index] else { continue }
      let identity = place.mapItemIdentifier.map { "map:\($0)" } ?? "id:\(place.id.uuidString)"
      if var current = entries[identity] {
        current.mentions = max(current.mentions ?? 0, incoming.mentions ?? 0)
        entries[identity] = current
      } else {
        order.append(identity)
        let quote = incoming.quotes.first?.text
        let dishes = CrowdDishLine.text(dishes: incoming.dishes, coverage: source.coverage == .whole ? .whole : .partial)
        entries[identity] = PlaceListImportEntry(place: place,
          savedPlaceID: savedPlaceIDs[index], kind: PlaceKind(pointOfInterestCategory: place.pointOfInterestCategory),
          rank: nil, nameAsListed: incoming.name, detailsAsListed: dishes, blurb: quote,
          mentions: incoming.mentions)
      }
      if let savedID = savedPlaceIDs[index], let entry = entries[identity], entry.savedPlaceID == nil {
        var updated = entry
        updated.savedPlaceID = savedID
        entries[identity] = updated
      }
      if let current = entries[identity], current.blurb == nil, let quote = incoming.quotes.first?.text {
        var updated = current
        updated.blurb = quote
        entries[identity] = updated
      }
      if let current = entries[identity], current.detailsAsListed == nil, !incoming.dishes.isEmpty {
        var updated = current
        updated.detailsAsListed = CrowdDishLine.text(dishes: incoming.dishes, coverage: source.coverage == .whole ? .whole : .partial)
        entries[identity] = updated
      }
    }
    return order.compactMap { entries[$0] }
  }
}

public enum CrowdCount {
  public static func text(mentions: Int?, coverage: CrowdCoverage?) -> String? {
    guard let mentions, mentions >= 2 else { return nil }
    return coverage == .partial ? "\(mentions)+" : "\(mentions)×"
  }
}

public enum CrowdDishLine {
  public static func text(dishes: [BLPlacesContract.Dish], coverage: CrowdCoverage?) -> String? {
    let parts = dishes.map { dish in
      guard let count = dish.mentions, count >= 2 else { return dish.name }
      return "\(dish.name) \(CrowdCount.text(mentions: count, coverage: coverage) ?? "")"
    }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }
}
