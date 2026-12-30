import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Foundation

/// Calendar days that are occupied by home commitments, for next-stay suggestions.
public enum HomeCommitments {
  /// Maps each New York day to the earliest home commitment's title on that day.
  public static func blockedDays(
    from read: CalendarRead, listings: [Listing], places: [Place], sources: [Source],
    reactions: [Reaction] = [], calendar: Calendar
  ) -> [Date: String] {
    guard case let .events(events) = read else { return [:] }
    var newYork = calendar
    newYork.timeZone = TimeZone(identifier: "America/New_York") ?? calendar.timeZone
    let commitments = events.filter { event in
      event.availability == .busy && !event.isRecurring && !isBrightLightsEvent(event)
        && !StayCalendarSuggestions.isNewYorkEvent(event)
        && !StayCalendarProjection.hasMatchingCandidate(
          event: event, places: places, listings: listings, sources: sources, reactions: reactions, calendar: newYork
        )
    }
    let dated = commitments.flatMap { event in
      days(for: event.temporal, calendar: newYork).map { ($0, event) }
    }.sorted {
      if $0.0 != $1.0 { return $0.0 < $1.0 }
      let lhs = start(of: $0.1.temporal, calendar: newYork)
      let rhs = start(of: $1.1.temporal, calendar: newYork)
      return lhs == rhs ? $0.1.id < $1.1.id : lhs < rhs
    }
    var result: [Date: String] = [:]
    for (day, event) in dated where result[day] == nil { result[day] = event.title }
    return result
  }

  static func isBrightLightsEvent(_ event: CalendarObservedEvent) -> Bool {
    event.notes?.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(BookingCalendarPlan.marker) == true
  }

  static func days(for temporal: CalendarEventTime, calendar: Calendar) -> [Date] {
    let start: Date
    let end: Date
    switch temporal {
    case let .absolute(eventStart, eventEnd, _):
      guard eventEnd > eventStart else { return [] }
      start = eventStart
      end = eventEnd
    case let .floating(eventStart, eventEnd):
      guard let eventStart = eventStart.instant(in: calendar.timeZone),
        let eventEnd = eventEnd.instant(in: calendar.timeZone), eventEnd > eventStart else { return [] }
      start = eventStart
      end = eventEnd
    case let .allDay(first, endExclusive):
      guard endExclusive > first, let start = first.date(in: calendar.timeZone),
        let end = endExclusive.date(in: calendar.timeZone) else { return [] }
      return civilDays(from: start, until: end, calendar: calendar)
    }
    return civilDays(from: start, until: end, calendar: calendar)
  }

  /// `end` is exclusive, including for timed events that finish at midnight.
  private static func civilDays(from start: Date, until end: Date, calendar: Calendar) -> [Date] {
    guard end > start else { return [] }
    let first = calendar.startOfDay(for: start)
    let endDay = calendar.startOfDay(for: end)
    let last = end == endDay ? calendar.date(byAdding: .day, value: -1, to: endDay) ?? first : endDay
    var result: [Date] = []
    var day = first
    while day <= last {
      result.append(day)
      guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
      day = next
    }
    return result
  }

  private static func start(of temporal: CalendarEventTime, calendar: Calendar) -> Date {
    temporal.startDate(in: calendar.timeZone).date(in: calendar.timeZone) ?? .distantFuture
  }
}
