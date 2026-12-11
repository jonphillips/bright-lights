import BrightLightsExtraction
import Foundation

public enum CoveredListing {
  /// The automated venue source that already reads an aggregator's listing at `room`, if any. This is the one
  /// covered predicate: the capture path and the projections both ask it.
  public static func coveringVenue(room: String?, aggregator: Source, among sources: [Source]) -> Source? {
    guard aggregator.type == "aggregator", let room else { return nil }
    let normalizedRoom = PlaceNameNormalization.normalized(room)
    guard !normalizedRoom.isEmpty else { return nil }
    return sources.first { venue in
      venue.retiredAt == nil && venue.householdID == aggregator.householdID
        && venue.mode == .automated && venue.type == "venue"
        && PlaceNameNormalization.normalized(venue.name) == normalizedRoom
    }
  }

  public static func isCovered(_ listing: Listing, sources: [Source]) -> Bool {
    guard let aggregator = sources.first(where: { $0.id == listing.sourceID }) else { return false }
    return coveringVenue(room: listing.room, aggregator: aggregator, among: sources) != nil
  }

  public static func uncovered(_ listings: [Listing], sources: [Source]) -> [Listing] {
    listings.filter { !isCovered($0, sources: sources) }
  }
}
