import Foundation
import BrightLightsSchema

public struct NeighborhoodLabelOrder: Equatable, Sendable {
  public let likely: [PlaceLabel]
  public let more: [PlaceLabel]
}

public enum NeighborhoodFilter {
  public static let likelyNames = [
    "Greenpoint", "Williamsburg", "East Williamsburg", "Bushwick", "East Village",
    "West Village", "Greenwich Village", "Lower East Side", "Chinatown", "SoHo", "Midtown"
  ]

  public static func order(_ labels: [PlaceLabel]) -> NeighborhoodLabelOrder {
    var remaining = labels
    var likely: [PlaceLabel] = []

    for name in likelyNames {
      let normalizedName = PlaceLabel.normalized(name)
      let matches = remaining.filter { label in
        let normalizedLabel = PlaceLabel.normalized(label.name)
        let foldedLabel = label.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        let foldedName = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        return normalizedLabel == normalizedName || normalizedLabel.hasPrefix(normalizedName + " ")
          || foldedLabel == foldedName || foldedLabel.hasPrefix(foldedName + "-") || foldedLabel.hasPrefix(foldedName + " ")
      }.sorted(by: alphabetical)
      likely.append(contentsOf: matches)
      let matchedIDs = Set(matches.map(\.id))
      remaining.removeAll { matchedIDs.contains($0.id) }
    }

    return NeighborhoodLabelOrder(likely: likely, more: remaining.sorted(by: alphabetical))
  }

  public static func selectedName(_ labels: [PlaceLabel]) -> String? {
    guard !labels.isEmpty else { return nil }
    guard labels.count == 1, let name = labels.first?.name else { return "\(labels.count) neighborhoods" }
    return name.split(separator: "-", maxSplits: 1).first.map(String.init) ?? name
  }

  public static func selecting(_ labelID: UUID?, neighborhoodIDs: Set<UUID>, from selectedIDs: Set<UUID>) -> Set<UUID> {
    var result = selectedIDs.subtracting(neighborhoodIDs)
    if let labelID { result.insert(labelID) }
    return result
  }

  private static func alphabetical(_ lhs: PlaceLabel, _ rhs: PlaceLabel) -> Bool {
    let comparison = lhs.name.localizedStandardCompare(rhs.name)
    if comparison != .orderedSame { return comparison == .orderedAscending }
    return lhs.id.uuidString < rhs.id.uuidString
  }
}
