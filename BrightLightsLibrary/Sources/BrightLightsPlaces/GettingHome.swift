import BrightLightsSchema
import Foundation

public enum GettingHome {
  public static func departure(for listing: Listing) -> Date? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    guard listing.closesAt == nil, calendar.component(.hour, from: listing.startsAt) >= 17 else { return nil }
    return listing.startsAt.addingTimeInterval(2 * 3600)
  }

  public static func rowText(walk: Int?, transit: Int?) -> String? {
    if let walk, walk <= 20 { return "\(walk) min walk home" }
    if let transit { return "\(transit) min home by transit" }
    return nil
  }

  public static func detailText(walk: Int?, transit: Int?) -> String? {
    let parts = [walk.map { "Walk \($0) min" }, transit.map { "Transit \($0) min" }].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }
}
