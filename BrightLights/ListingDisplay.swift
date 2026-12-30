import Foundation
import BrightLightsTaste
import BrightLightsSchema

enum ListingDisplay {
  struct Link: Equatable, Identifiable {
    enum Kind: Equatable {
      case eventPage, tickets, venueCalendar

      var title: String {
        switch self {
        case .eventPage: "Event page"
        case .tickets: "Tickets"
        case .venueCalendar: "Venue's calendar"
        }
      }

      var systemImage: String { self == .tickets ? "ticket" : "arrow.up.right.square" }
    }

    let kind: Kind
    let url: String
    var id: String { "\(kind.title):\(url)" }
  }

  private static let newYorkTimeZone = TimeZone(identifier: "America/New_York")!
  private static let newYorkDateTimeStyle = Date.FormatStyle(
    date: .complete, time: .shortened, timeZone: newYorkTimeZone
  )

  static func newYorkDateTime(_ date: Date) -> String {
    let value = date.formatted(newYorkDateTimeStyle)
    return TimeZone.current.identifier == "America/New_York" ? value : value + " ET"
  }

  static func listingDate(_ listing: Listing) -> String {
    let day = Date.FormatStyle(date: .complete, time: .omitted, timeZone: newYorkTimeZone)
    switch listing.time {
    case let .day(date): return date.formatted(day) + " · time not stated"
    case let .performance(date): return newYorkDateTime(date)
    case let .run(opens, closes): return "\(opens.formatted(day)) – \(closes.formatted(day))"
    }
  }

  static func performerNames(_ json: String) -> String {
    TasteCounts.performerNames(json).joined(separator: ", ")
  }

  static func links(eventURL: String?, ticketURL: String?, listingURL: String) -> [Link] {
    var links: [Link] = []
    if let eventURL { links.append(Link(kind: .eventPage, url: eventURL)) }
    if let ticketURL, ticketURL != eventURL { links.append(Link(kind: .tickets, url: ticketURL)) }
    if links.isEmpty, !listingURL.isEmpty { links.append(Link(kind: .venueCalendar, url: listingURL)) }
    return links
  }

  static func matchingTasteNotes(
    _ notes: [TasteNote], householdID: UUID, performerNames: [String], venueName: String
  ) -> [TasteNote] {
    let subjects = Set((performerNames + [venueName]).map { $0.lowercased() })
    return notes.filter { note in
      note.householdID == householdID && note.subject.map { subjects.contains($0.lowercased()) } == true
    }.sorted { $0.updatedAt > $1.updatedAt }
  }
}
