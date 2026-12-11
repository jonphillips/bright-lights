import BrightLightsExtraction
import Foundation

public enum CoveredListing {
  public static func isCovered(_ listing: Listing, sources: [Source]) -> Bool {
    guard let aggregator = sources.first(where: { $0.id == listing.sourceID }),
      aggregator.type == "aggregator", let room = listing.room else { return false }
    let normalizedRoom = PlaceNameNormalization.normalized(room)
    guard !normalizedRoom.isEmpty else { return false }
    return sources.contains { venue in
      venue.retiredAt == nil && venue.householdID == aggregator.householdID
        && venue.mode == .automated && venue.type == "venue"
        && PlaceNameNormalization.normalized(venue.name) == normalizedRoom
    }
  }

  public static func uncovered(_ listings: [Listing], sources: [Source]) -> [Listing] {
    listings.filter { !isCovered($0, sources: sources) }
  }
}
