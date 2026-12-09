import Foundation
import BrightLightsTaste
import BrightLightsSchema

enum ListingDisplay {
  struct Link: Equatable, Identifiable {
    let title: String
    let url: String
    var id: String { "\(title):\(url)" }
  }

  private static let newYorkTimeZone = TimeZone(identifier: "America/New_York")!
  private static let newYorkDateTimeStyle = Date.FormatStyle(
    date: .complete, time: .shortened, timeZone: newYorkTimeZone
  )

  static func newYorkDateTime(_ date: Date) -> String {
    let value = date.formatted(newYorkDateTimeStyle)
    return TimeZone.current.identifier == "America/New_York" ? value : value + " ET"
  }

  static func performerNames(_ json: String) -> String {
    TasteCounts.performerNames(json).joined(separator: ", ")
  }

  static func links(eventURL: String?, ticketURL: String?, listingURL: String) -> [Link] {
    var links: [Link] = []
    if let eventURL { links.append(Link(title: "Event page", url: eventURL)) }
    if let ticketURL, ticketURL != eventURL { links.append(Link(title: "Tickets", url: ticketURL)) }
    if links.isEmpty, !listingURL.isEmpty { links.append(Link(title: "Venue's calendar", url: listingURL)) }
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
