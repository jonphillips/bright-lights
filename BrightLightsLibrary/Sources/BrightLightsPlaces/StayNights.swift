import BrightLightsSchema
import Foundation

/// Which days of a stay are booked nights (ADR-0008 Amendment 6). The trip and All Visits both read this.
public extension StayGlance {
  /// Whether a calendar event is something booked that starts that evening. An all-day event never is, and nor
  /// is the event for a show that's cancelled.
  static func lights(_ row: StayCalendarProjection.Row) -> Bool {
    guard !row.isAllDay, !row.isCancelledShow, let start = row.start, isBooking(row) else { return false }
    return isEvening(start)
  }

  /// Whether a pinned place's row is booked: a table we got, or a reservation, at any hour. Pinning the place
  /// a reservation names doesn't unbook it.
  static func isBooked(placeEvent: StayCalendarProjection.Row?, gotTable: Bool) -> Bool {
    gotTable || placeEvent.map { !$0.isAllDay } == true
  }

  internal static func isLit(
    day: StayPlanDay, events: [StayCalendarProjection.Row], outcomes: [TableOutcome]
  ) -> Bool {
    events.contains { lights($0) }
      || day.bookings.contains { showLights($0, events: events) }
      || day.places.contains { tableLights($0, events: events, outcomes: outcomes) }
  }

  /// A listing booked or gone to lights its evening, by its own event or, with no timed one, by its own time.
  internal static func showLights(_ item: WhatsOnItem, events: [StayCalendarProjection.Row]) -> Bool {
    let matched = events.filter { $0.matchedListingID == item.listing.id }
    if matched.contains(where: { lights($0) }) { return true }
    guard item.listing.status != .cancelled else { return false }
    if case .day = item.listing.time { return !matched.contains { !$0.isAllDay && $0.start != nil } }
    return isEvening(item.listing.startsAt)
  }

  /// A place lights its evening by a reservation, or a table we got for Dinner or Late night with no time.
  internal static func tableLights(
    _ planned: StayPlanPlace, events: [StayCalendarProjection.Row], outcomes: [TableOutcome]
  ) -> Bool {
    let matched = events.filter { $0.matchedPlaceID == planned.place.id }
    if matched.contains(where: { lights($0) }) { return true }
    let gotTable = outcomes.contains {
      $0.outcome == .booked && $0.stayID == planned.item.stayID && $0.placeID == planned.place.id
    }
    guard gotTable, !matched.contains(where: { !$0.isAllDay && $0.start != nil }) else { return false }
    return planned.item.meal == .dinner || planned.item.meal == .lateNight
  }

  private static func isEvening(_ date: Date) -> Bool {
    BookingOpening.newYorkCalendar.component(.hour, from: date) >= 17
  }
}

/// The nights of a stay that have something booked, of how many. An open departure has no total.
public struct NightCount: Equatable, Sendable {
  public let booked: Int
  public let total: Int?

  public init(booked: Int, total: Int?) {
    self.booked = booked
    self.total = total
  }

  /// Nights run from arrival to the night before departure, so an evening on the last day isn't counted.
  public init(days: [StayGlance.Day], stay: Stay) {
    let nights = Set(TableTry.stayNights(stay))
    booked = days.filter { $0.isLit && nights.contains($0.date) }.count
    total = stay.departure == .open ? nil : nights.count
  }

  public var text: String? {
    guard booked > 0 else { return nil }
    guard let total else { return "\(booked) \(booked == 1 ? "night" : "nights") booked" }
    return "\(booked) of \(total) \(total == 1 ? "night" : "nights") booked"
  }
}

/// The line under a trip card's title: where we are, then the nights.
public enum StayTripLine {
  public static func text(stay: Stay, nights: NightCount, now: Date) -> String {
    [whereWeAre(stay: stay, now: now), nights.text].compactMap { $0 }.joined(separator: " · ")
  }

  /// The line beside a stay's title on All Visits. A booked stay says nothing about being booked, and only the
  /// current or next stay says how far off it is.
  public static func visit(
    stay: Stay, nights: NightCount, summary: StayGlance.Summary, isCurrentOrNext: Bool, now: Date
  ) -> String {
    let departure: String? = switch stay.departureKind {
    case .booked: nil
    case .tentative: "Tentative"
    case .open: "Open departure"
    }
    let options = summary.options == 0 ? nil : "\(summary.options) \(summary.options == 1 ? "option" : "options")"
    let places = summary.places == 0 ? nil : "\(summary.places) \(summary.places == 1 ? "place" : "places")"
    return [departure, isCurrentOrNext ? whereWeAre(stay: stay, now: now) : nil, nights.text, options, places]
      .compactMap { $0 }.joined(separator: " · ")
  }

  /// "In 3 days", "Tomorrow" or "Day 2 of 6"; nothing once the stay is over.
  static func whereWeAre(stay: Stay, now: Date) -> String? {
    let calendar = BookingOpening.newYorkCalendar
    let today = calendar.startOfDay(for: now)
    let range = stay.dayRange(calendar: calendar)
    func days(from start: Date, to end: Date) -> Int {
      calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }
    if today < range.lowerBound {
      let until = days(from: today, to: range.lowerBound)
      return until == 1 ? "Tomorrow" : "In \(until) days"
    }
    guard today <= range.upperBound else { return nil }
    let day = days(from: range.lowerBound, to: today) + 1
    return stay.departure == .open
      ? "Day \(day)" : "Day \(day) of \(days(from: range.lowerBound, to: range.upperBound) + 1)"
  }
}
