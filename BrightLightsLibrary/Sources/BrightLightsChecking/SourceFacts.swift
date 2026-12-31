import BrightLightsSchema
import Foundation

/// Intentionally lossy summary of upcoming listings. Individual titles and times remain on the source page.
public struct SourceFacts: Equatable, Sendable {
  public struct InStay: Equatable, Sendable {
    public var stay: Stay
    public var count: Int
  }

  public var upcoming = 0
  public var throughDate: Date?
  public var inStay: InStay?

  public init(upcoming: Int = 0, throughDate: Date? = nil, inStay: InStay? = nil) {
    self.upcoming = upcoming
    self.throughDate = throughDate
    self.inStay = inStay
  }

  public static func make(
    listings: [Listing], sources: [Source], stays: [Stay], now: Date
  ) -> [Source.ID: SourceFacts] {
    let calendar = SourceDisplayDate.calendar
    let today = calendar.startOfDay(for: now)
    let ribbon = StayWindows.ribbon(stays: stays, now: now, calendar: calendar)
    let stay = ribbon.current ?? ribbon.upcoming.first
    var facts: [Source.ID: SourceFacts] = [:]
    for source in sources where source.retiredAt == nil {
      facts[source.id] = SourceFacts(inStay: stay.map { InStay(stay: $0, count: 0) })
    }
    for listing in listings {
      guard var sourceFacts = facts[listing.sourceID],
        listing.status == .listed || listing.status == .soldOut,
        calendar.startOfDay(for: listing.startsAt) >= today,
        !CoveredListing.isCovered(listing, sources: sources)
      else { continue }
      sourceFacts.upcoming += 1
      sourceFacts.throughDate = max(sourceFacts.throughDate ?? listing.startsAt, listing.startsAt)
      if let stay, case let .inStay(placement) = StayWindows.placement(of: listing.startsAt, in: stays, calendar: calendar),
        placement.id == stay.id {
        sourceFacts.inStay?.count += 1
      }
      facts[listing.sourceID] = sourceFacts
    }
    return facts
  }

  /// `status` is the source's status line above this one, when the two show together: a line that already says
  /// when the source was last read isn't said again here.
  public func line(source: Source, status: SourceStatus? = nil, now: Date) -> String {
    let last: String? = status?.saysLastRead == true ? nil : source.lastCheckedAt.map {
      "\(source.mode == .manual ? "Captured" : "Read") \(SourceDisplayDate.relative($0, to: now, abbreviated: true))"
    } ?? (source.mode == .manual ? "Never captured" : "Never read")
    let shows: String
    if let throughDate, upcoming > 0 {
      let sixMonths = SourceDisplayDate.calendar.date(byAdding: .month, value: 6, to: now) ?? now
      let date = SourceDisplayDate.format(throughDate, pattern: throughDate > sixMonths ? "MMM yyyy" : "MMM d")
      shows = "\(upcoming) \(upcoming == 1 ? "show" : "shows") through \(date)"
    } else {
      shows = "No upcoming shows"
    }
    let stay = inStay.flatMap {
      guard $0.count > 0 else { return nil as String? }
      return "\($0.count) in \(StayWindows.title($0.stay, calendar: SourceDisplayDate.calendar))"
    }
    return [last, shows, stay].compactMap { $0 }.joined(separator: " · ")
  }
}
