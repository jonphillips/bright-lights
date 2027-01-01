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
