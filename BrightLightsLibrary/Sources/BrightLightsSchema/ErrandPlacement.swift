import Foundation

public struct StayDayRange: Equatable, Sendable {
  public let stayID: UUID
  public let days: ClosedRange<Date>

  public init(stayID: UUID, days: ClosedRange<Date>) {
    self.stayID = stayID
    self.days = days
  }
}

public enum ErrandPlacement {
  private static let newYorkCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }()

  /// Converts date-only reminder components without interpreting them in the device time zone.
  public static func dateOnly(from components: DateComponents) -> Date? {
    guard let year = components.year, let month = components.month, let day = components.day else { return nil }
    return newYorkCalendar.date(from: DateComponents(year: year, month: month, day: day))
  }

  /// Creates the date-only components Reminders expects for a New York calendar day.
  public static func dateOnlyComponents(from date: Date) -> DateComponents {
    newYorkCalendar.dateComponents([.year, .month, .day], from: date)
  }

  /// Returns every stay containing a due date, or the single preferred stay for an undated errand.
  public static func stayIDs(
    dueDate: Date?, among stays: [StayDayRange], now: Date, calendar: Calendar
  ) -> [UUID] {
    var calendar = calendar
    calendar.timeZone = newYorkCalendar.timeZone
    let ranges = stays.map { stay in
      StayDayRange(
        stayID: stay.stayID,
        days: calendar.startOfDay(for: stay.days.lowerBound)...calendar.startOfDay(for: stay.days.upperBound)
      )
    }

    if let dueDate {
      let day = calendar.startOfDay(for: dueDate)
      return ranges.filter { $0.days.contains(day) }.map(\.stayID)
    }

    let today = calendar.startOfDay(for: now)
    if let current = ranges.first(where: { $0.days.contains(today) }) {
      return [current.stayID]
    }
    guard let next = ranges
      .filter({ $0.days.lowerBound > today })
      .min(by: { $0.days.lowerBound < $1.days.lowerBound })
    else { return [] }
    return [next.stayID]
  }
}
