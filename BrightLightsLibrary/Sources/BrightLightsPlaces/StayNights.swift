import BrightLightsSchema
import Foundation

/// Which days of a stay are booked nights (ADR-0008 Amendment 6). The trip and All Visits both read this.
public extension StayGlance {
  /// Whether a calendar event is something booked that starts that evening. An all-day event never is, and nor
  /// is the event for a show that's cancelled.
  static func lights(_ row: StayCalendarProjection.Row, cancelledListings: Set<UUID> = []) -> Bool {
    guard !row.isAllDay, let start = row.start, isBooking(row) else { return false }
    if let id = row.matchedListingID, cancelledListings.contains(id) { return false }
    return isEvening(start)
  }

  /// A listing booked or went to, or a table we got, with no timed event of its own to say when it starts.
  internal static func isLit(
    day: StayPlanDay, events: [StayCalendarProjection.Row], outcomes: [TableOutcome]
  ) -> Bool {
    let cancelled = cancelledListings(on: day)
    if events.contains(where: { lights($0, cancelledListings: cancelled) }) { return true }
    let timed = events.filter { !$0.isAllDay && $0.start != nil }
    let show = day.bookings.contains { item in
      guard item.listing.status != .cancelled else { return false }
      if case .day = item.listing.time { return !timed.contains { $0.matchedListingID == item.listing.id } }
      return isEvening(item.listing.startsAt)
    }
    return show || day.places.contains { planned in
      let gotTable = outcomes.contains {
        $0.outcome == .booked && $0.stayID == planned.item.stayID && $0.placeID == planned.place.id
      }
      guard gotTable, !timed.contains(where: { $0.matchedPlaceID == planned.place.id }) else { return false }
      return planned.item.meal == .dinner || planned.item.meal == .lateNight
    }
  }

  static func cancelledListings(on day: StayPlanDay) -> Set<UUID> {
    Set((day.bookings + day.options).filter { $0.listing.status == .cancelled }.map(\.listing.id))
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
    let calendar = BookingOpening.newYorkCalendar
    let today = calendar.startOfDay(for: now)
    let range = stay.dayRange(calendar: calendar)
    func days(from start: Date, to end: Date) -> Int {
      calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }
    let place: String?
    if today < range.lowerBound {
      let until = days(from: today, to: range.lowerBound)
      place = until == 1 ? "Tomorrow" : "In \(until) days"
    } else if today <= range.upperBound {
      let day = days(from: range.lowerBound, to: today) + 1
      place = stay.departure == .open
        ? "Day \(day)" : "Day \(day) of \(days(from: range.lowerBound, to: range.upperBound) + 1)"
    } else {
      place = nil
    }
    return [place, nights.text].compactMap { $0 }.joined(separator: " · ")
  }
}
