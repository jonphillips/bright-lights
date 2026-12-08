import BrightLightsSchema
import Foundation

public enum PlaceFactsSummary {
  public static func make(_ facts: PlaceFacts) -> String? {
    var parts: [String] = []
    if let priceLevel = facts.priceLevel { parts.append(String(repeating: "$", count: priceLevel)) }
    if let rating = facts.dossier.ratings.sorted(by: ratingOrder).first {
      parts.append("\(rating.site) \(rating.value.formatted(.number.precision(.fractionLength(0...1))))")
    }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  public static func hoursLine(_ facts: PlaceFacts, hours: PlaceHours?, today: Date) -> String? {
    if facts.businessStatus == .closed { return "Closed for good" }
    return PlaceHoursSummary.make(hours, today: today)
  }

  private static func ratingOrder(_ lhs: PlaceRating, _ rhs: PlaceRating) -> Bool {
    if lhs.count != rhs.count { return lhs.count > rhs.count }
    return lhs.site.localizedStandardCompare(rhs.site) == .orderedAscending
  }
}

public enum PlaceSourceCaption {
  public static func make(sourceURL: String, at date: Date, websiteURL: String?) -> String {
    let sourceHost = URL(string: sourceURL)?.host?.removingWWW ?? "their site"
    let websiteHost = websiteURL.flatMap(URL.init(string:))?.host?.removingWWW
    let name = sourceHost == websiteHost ? "their site" : sourceHost
    return "From \(name), \(date.formatted(.dateTime.month(.abbreviated).day()))"
  }

  public static func makeHand(at date: Date) -> String {
    "Added by hand, \(date.formatted(.dateTime.month(.abbreviated).day()))"
  }
}

private extension String {
  var removingWWW: String {
    let host = lowercased()
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
  }
}
