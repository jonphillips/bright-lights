import Foundation

public struct ReviewRow: Identifiable, Sendable {
  public let listing: Listing
  public let source: Source
  public var id: Listing.ID { listing.id }
}

public struct ReviewSection: Identifiable, Sendable {
  public enum Kind: Hashable, Sendable {
    case stay(Stay.ID)
    case notDuringAStay
  }

  public let id: Kind
  public let title: String
  public let rows: [ReviewRow]
}

public enum ReviewProjection {
  /// Intentionally lossy grouping of new listings. Each row retains its source and listing for review.
  public static func make(groups: [NewSourceGroup], stays: [Stay], calendar: Calendar) -> [ReviewSection] {
    var rows: [ReviewSection.Kind: [ReviewRow]] = [:]
    for group in groups {
      for listing in group.listings {
        let kind: ReviewSection.Kind
        switch StayWindows.placement(of: listing.startsAt, in: stays, calendar: calendar) {
        case let .inStay(stay): kind = .stay(stay.id)
        case .away, .unplanned: kind = .notDuringAStay
        }
        rows[kind, default: []].append(ReviewRow(listing: listing, source: group.source))
      }
    }
    func section(_ kind: ReviewSection.Kind, title: String) -> ReviewSection? {
      guard let items = rows[kind], !items.isEmpty else { return nil }
      return ReviewSection(id: kind, title: title, rows: items.sorted {
        if $0.listing.startsAt != $1.listing.startsAt { return $0.listing.startsAt < $1.listing.startsAt }
        return $0.id.uuidString < $1.id.uuidString
      })
    }
    let ordered = stays.sorted {
      if $0.arrivesOn != $1.arrivesOn { return $0.arrivesOn < $1.arrivesOn }
      return $0.id.uuidString < $1.id.uuidString
    }
    return ordered.compactMap { stay in
      section(.stay(stay.id), title: StayWindows.title(stay, calendar: calendar))
    } + [section(.notDuringAStay, title: "Not during a stay")].compactMap { $0 }
  }
}
