import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Foundation

/// Multi-day calendar trips outside the household's New York stays.
public enum AwayTrips {
  public struct AwayTrip: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let firstDay: Date
    public let lastDay: Date

    public init(id: String, title: String, firstDay: Date, lastDay: Date) {
      self.id = id
      self.title = title
      self.firstDay = firstDay
      self.lastDay = lastDay
    }
  }

  public static func trips(
    from read: CalendarRead, stays: [Stay], today: Date, calendar: Calendar
  ) -> [AwayTrip] {
    var newYork = calendar
    newYork.timeZone = TimeZone(identifier: "America/New_York") ?? calendar.timeZone
    let today = newYork.startOfDay(for: today)
    let ranges = stays.map { $0.dayRange(calendar: newYork) }
    guard case let .events(events) = read,
      let lastDay = ranges.map(\.upperBound).max(), lastDay >= today else { return [] }

    let candidates = events.compactMap { event -> AwayTrip? in
      guard !event.isRecurring, !StayCalendarSuggestions.isNewYorkEvent(event),
        !HomeCommitments.isBrightLightsEvent(event) else { return nil }
      if !event.isAllDay {
        guard let interval = event.temporal.resolvedInterval(interpretingFloatingIn: newYork.timeZone),
          interval.duration >= 12 * 60 * 60 else { return nil }
      }
      let days = HomeCommitments.days(for: event.temporal, calendar: newYork)
      guard let first = days.first, let last = days.last, first < last,
        days.contains(where: { day in
          day >= today && day <= lastDay && !ranges.contains(where: { $0.contains(day) })
        }) else { return nil }
      return AwayTrip(id: event.id, title: event.title, firstDay: first, lastDay: last)
    }.sorted {
      if $0.firstDay != $1.firstDay { return $0.firstDay < $1.firstDay }
      if $0.title != $1.title { return $0.title < $1.title }
      if $0.lastDay != $1.lastDay { return $0.lastDay < $1.lastDay }
      return $0.id < $1.id
    }
    struct Key: Hashable {
      let title: String
      let first: Date
      let last: Date
    }
    var seen: Set<Key> = []
    return candidates.filter { seen.insert(Key(title: $0.title, first: $0.firstDay, last: $0.lastDay)).inserted }
  }
}
