import Foundation

public enum StayPlacement: Equatable, Sendable {
  case inStay(Stay)
  case away
  case unplanned
}

public struct StayRibbon: Equatable, Sendable {
  public let current: Stay?
  public let upcoming: [Stay]
}

/// The household's stay days, interpreted in New York regardless of the device's time zone.
public enum StayWindows {
  public static func lastDay(of stay: Stay, calendar: Calendar) -> Date {
    let calendar = newYork(calendar)
    let arrival = calendar.startOfDay(for: stay.arrivesOn)
    let departure = StayRules.departureDate(stay.departure, arrival: arrival, calendar: calendar)
    return calendar.startOfDay(for: departure)
  }

  public static func placement(of date: Date, in stays: [Stay], calendar: Calendar) -> StayPlacement {
    let calendar = newYork(calendar)
    let day = calendar.startOfDay(for: date)
    let sorted = ordered(stays)
    if let stay = sorted.first(where: {
      calendar.startOfDay(for: $0.arrivesOn) <= day && lastDay(of: $0, calendar: calendar) >= day
    }) {
      return .inStay(stay)
    }
    if sorted.contains(where: { lastDay(of: $0, calendar: calendar) >= day }) { return .away }
    return .unplanned
  }

  public static func ribbon(stays: [Stay], now: Date, calendar: Calendar) -> StayRibbon {
    let calendar = newYork(calendar)
    let today = calendar.startOfDay(for: now)
    let horizon = calendar.date(byAdding: .day, value: 120, to: today)!
    let current: Stay?
    if case let .inStay(stay) = placement(of: today, in: stays, calendar: calendar) {
      current = stay
    } else {
      current = nil
    }
    let upcoming = ordered(stays).filter {
      let arrival = calendar.startOfDay(for: $0.arrivesOn)
      return arrival > today && arrival <= horizon
    }.prefix(3)
    return StayRibbon(current: current, upcoming: Array(upcoming))
  }

  public static func title(_ stay: Stay, calendar: Calendar) -> String {
    let calendar = newYork(calendar)
    let arrival = calendar.startOfDay(for: stay.arrivesOn)
    guard stay.departureKind != .open else { return "\(monthDay(arrival, calendar: calendar)) →" }
    let end = lastDay(of: stay, calendar: calendar)
    let tentative = stay.departureKind == .tentative ? "?" : ""
    return rangeTitle(first: arrival, last: end, calendar: calendar) + tentative
  }

  public static func rangeTitle(first: Date, last: Date, calendar: Calendar) -> String {
    let calendar = newYork(calendar)
    let from = monthDay(first, calendar: calendar)
    if calendar.isDate(first, inSameDayAs: last) { return from }
    let sameMonth = calendar.isDate(first, equalTo: last, toGranularity: .month)
    let to = sameMonth ? String(calendar.component(.day, from: last)) : monthDay(last, calendar: calendar)
    return "\(from)–\(to)"
  }

  private static func newYork(_ calendar: Calendar) -> Calendar {
    var calendar = calendar
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  private static func ordered(_ stays: [Stay]) -> [Stay] {
    stays.sorted {
      if $0.arrivesOn != $1.arrivesOn { return $0.arrivesOn < $1.arrivesOn }
      return $0.id.uuidString < $1.id.uuidString
    }
  }

  private static func monthDay(_ date: Date, calendar: Calendar) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "MMM d"
    return formatter.string(from: date)
  }
}
