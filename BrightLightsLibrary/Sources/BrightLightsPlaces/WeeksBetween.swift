import BrightLightsSchema
import Foundation

/// The calendar between stays, clipped to the days that belong to each gap.
public enum WeeksBetween {
  public enum Slot: Equatable, Sendable {
    case home
    case away
    case outsideGap
  }

  public struct Trip: Equatable, Sendable {
    public let id: String
    public let title: String
    public let firstDay: Date
    public let lastDay: Date
    public let dayCount: Int
  }

  public struct Week: Identifiable, Equatable, Sendable {
    public let firstDay: Date
    public let lastDay: Date
    public let slots: [Slot]
    public let trips: [Trip]
    public var id: Date { firstDay }
    public var homeDays: Int { slots.filter { $0 == .home }.count }
  }

  public struct Gap: Identifiable, Equatable, Sendable {
    public let firstDay: Date
    public let lastDay: Date
    public let homeDays: Int
    public let totalDays: Int
    public let weeks: [Week]
    public var id: Date { firstDay }
  }

  public static func gaps(stays: [Stay], trips: [AwayTrips.AwayTrip], today: Date, calendar suppliedCalendar: Calendar) -> [Gap] {
    var calendar = suppliedCalendar
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let today = calendar.startOfDay(for: today)
    let ordered = stays.sorted {
      if $0.arrivesOn != $1.arrivesOn { return $0.arrivesOn < $1.arrivesOn }
      return $0.id.uuidString < $1.id.uuidString
    }
    var cursor = today
    var ranges: [(Date, Date)] = []
    for stay in ordered {
      let range = stay.dayRange(calendar: calendar)
      if range.upperBound < cursor { continue }
      if range.lowerBound > cursor,
        let last = calendar.date(byAdding: .day, value: -1, to: range.lowerBound) {
        ranges.append((cursor, last))
      }
      cursor = max(cursor, calendar.date(byAdding: .day, value: 1, to: range.upperBound)!)
    }
    return ranges.map { first, last in
      let dates = daySequence(from: first, through: last, calendar: calendar)
      let weeks = weekRanges(from: first, through: last, calendar: calendar).map { weekStart, weekEnd in
        let firstWeekDay = max(first, weekStart)
        let lastWeekDay = min(last, weekEnd)
        let slots = (0..<7).map { offset -> Slot in
          let day = calendar.date(byAdding: .day, value: offset, to: weekStart)!
          guard day >= first, day <= last else { return .outsideGap }
          return trips.contains { $0.firstDay <= day && $0.lastDay >= day } ? .away : .home
        }
        let overlappingTrips = trips.compactMap { trip -> Trip? in
          let tripFirst = max(firstWeekDay, trip.firstDay)
          let tripLast = min(lastWeekDay, trip.lastDay)
          guard tripFirst <= tripLast else { return nil }
          return Trip(id: trip.id, title: trip.title, firstDay: tripFirst, lastDay: tripLast,
            dayCount: daySequence(from: tripFirst, through: tripLast, calendar: calendar).count)
        }
        return Week(firstDay: firstWeekDay, lastDay: lastWeekDay, slots: slots, trips: overlappingTrips)
      }
      return Gap(firstDay: first, lastDay: last, homeDays: weeks.reduce(0) { $0 + $1.homeDays },
        totalDays: dates.count, weeks: weeks)
    }
  }

  private static func daySequence(from first: Date, through last: Date, calendar: Calendar) -> [Date] {
    guard first <= last else { return [] }
    var days: [Date] = []
    var date = first
    while date <= last {
      days.append(date)
      date = calendar.date(byAdding: .day, value: 1, to: date)!
    }
    return days
  }

  private static func weekRanges(from first: Date, through last: Date, calendar: Calendar) -> [(Date, Date)] {
    var mondayCalendar = calendar
    mondayCalendar.firstWeekday = 2
    mondayCalendar.minimumDaysInFirstWeek = 4
    var weekStart = mondayCalendar.dateInterval(of: .weekOfYear, for: first)!.start
    var result: [(Date, Date)] = []
    while weekStart <= last {
      let weekEnd = mondayCalendar.date(byAdding: .day, value: 6, to: weekStart)!
      result.append((weekStart, weekEnd))
      weekStart = mondayCalendar.date(byAdding: .day, value: 7, to: weekStart)!
    }
    return result
  }
}

/// What a week between visits says, on screen and to VoiceOver.
public extension WeeksBetween.Week {
  /// "Mar 2–8", or "Mar 7" for a single day.
  func dates(calendar: Calendar) -> String {
    StayWindows.rangeTitle(first: firstDay, last: lastDay, calendar: calendar)
  }

  /// "Imaginary Ski Trip, Thu–Sun", or only its name when it takes the whole week. Nil for a week at home.
  func tripText(calendar: Calendar) -> String? {
    trips.isEmpty ? nil : trips.map { named($0, style: formatStyle.weekday(.abbreviated), joiner: "–") }.joined(separator: " · ")
  }

  /// "March 9 to 15, Imaginary Ski Trip, Thursday to Sunday, 3 days at home".
  func spoken(calendar: Calendar) -> String {
    let style = formatStyle.month(.wide).day()
    var range = firstDay.formatted(style)
    if firstDay != lastDay {
      var newYork = calendar
      newYork.timeZone = Self.newYork
      let sameMonth = newYork.isDate(firstDay, equalTo: lastDay, toGranularity: .month)
      range += " to " + (sameMonth ? "\(newYork.component(.day, from: lastDay))" : lastDay.formatted(style))
    }
    guard !trips.isEmpty else { return "\(range), home" }
    let away = trips.map { named($0, style: formatStyle.weekday(.wide), joiner: " to ") }
    let home = homeDays == 0 ? [] : ["\(homeDays) \(homeDays == 1 ? "day" : "days") at home"]
    return ([range] + away + home).joined(separator: ", ")
  }

  private static var newYork: TimeZone { TimeZone(identifier: "America/New_York")! }

  private var formatStyle: Date.FormatStyle {
    Date.FormatStyle(date: .omitted, time: .omitted, locale: Locale(identifier: "en_US_POSIX"), timeZone: Self.newYork)
  }

  private func named(_ trip: WeeksBetween.Trip, style: Date.FormatStyle, joiner: String) -> String {
    if trip.firstDay == firstDay && trip.lastDay == lastDay { return trip.title }
    let first = trip.firstDay.formatted(style)
    return trip.firstDay == trip.lastDay
      ? "\(trip.title), \(first)" : "\(trip.title), \(first)\(joiner)\(trip.lastDay.formatted(style))"
  }
}
