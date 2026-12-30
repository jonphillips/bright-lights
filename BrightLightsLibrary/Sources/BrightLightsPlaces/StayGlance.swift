import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Foundation

/// The day boxes use the same ordering and matches as the stay plan.
public enum StayGlance {
  public enum Item: Equatable, Sendable {
    case event(title: String, time: Date?)
    case booking(title: String, time: Date?, badge: String? = nil)
    case place(name: String, meal: Meal?)
  }

  public struct Day: Identifiable, Equatable, Sendable {
    public let date: Date
    public let items: [Item]
    public let optionCount: Int
    public var id: Date { date }

    /// Preserve the plan order within each anchor priority.
    public var anchors: [Item] {
      items.enumerated().sorted { lhs, rhs in
        let left = lhs.element.anchorPriority
        let right = rhs.element.anchorPriority
        return left == right ? lhs.offset < rhs.offset : left < right
      }.map(\.element)
    }
  }

  public struct Summary: Equatable, Sendable {
    public let booked: Int
    public let options: Int
    public let places: Int

    public var isEmpty: Bool { booked == 0 && options == 0 && places == 0 }
  }

  public static func summary(plan: StayPlanProjection) -> Summary {
    Summary(
      booked: plan.days.reduce(0) { $0 + $1.bookings.filter { $0.reaction?.kind == .booked }.count },
      options: plan.days.reduce(0) { $0 + $1.options.count } + (plan.extraDay?.items.count ?? 0),
      places: plan.days.reduce(plan.thisStay.count) { $0 + $1.places.count }
    )
  }

  public static func days(
    plan: StayPlanProjection, calendar: StayCalendarProjection, newYork: Calendar, places: [Place] = []
  ) -> [Day] {
    let calendarDays = Dictionary(uniqueKeysWithValues: calendar.days.map { ($0.date, $0.events) })
    return plan.days.map { day in
      let events = calendarDays[day.date] ?? []
      let timeline = StayCalendarProjection.timelineRows(
        calendarEvents: events, bookings: day.bookings, places: day.places,
        allPlaces: places, on: day.date, calendar: newYork
      )
      var items: [Item] = timeline.map { row in
        switch row {
        case let .calendar(event): .event(title: event.event.title, time: event.start)
        case let .booking(item, event):
          if case .day = item.listing.time {
            .booking(title: item.listing.title, time: event?.start, badge: item.badge)
          } else {
            .booking(title: item.listing.title, time: item.listing.startsAt, badge: item.badge)
          }
        case let .place(item, event):
          event.map { .event(title: item.place.name, time: $0.start) } ?? .place(name: item.place.name, meal: item.item.meal)
        case let .reservation(event, place): .event(title: place.name, time: event.start)
        }
      }
      let unmealed = StayCalendarProjection.unmealedPlaces(day.places, timeline: timeline).sorted {
        let order = NameOrder.compare($0.place.name, $1.place.name)
        return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
      }
      items += unmealed.map { .place(name: $0.place.name, meal: nil) }
      return Day(date: day.date, items: items, optionCount: day.options.count)
    }
  }
}

private extension StayGlance.Item {
  var anchorPriority: Int {
    switch self {
    case .event(_, nil): 0
    case .booking: 1
    case .event: 2
    case .place: 3
    }
  }
}

/// Calendar days needed by the stay cards, including days already spent on the current stay.
public struct StayCardCalendarSpan: Equatable, Sendable {
  public let start: Date
  public let today: Date
  public let dayCount: Int

  public init(stays: [Stay], now: Date, calendar: Calendar) {
    var calendar = calendar
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let today = calendar.startOfDay(for: now)
    self.today = today
    if case let .inStay(stay) = StayWindows.placement(of: today, in: stays, calendar: calendar) {
      start = calendar.startOfDay(for: stay.arrivesOn)
    } else {
      start = today
    }
    let last = max(today, stays.map { StayWindows.lastDay(of: $0, calendar: calendar) }.max() ?? today)
    let end = calendar.date(byAdding: .day, value: 182, to: today) ?? today
    dayCount = max(183, (calendar.dateComponents([.day], from: start, to: max(last, end)).day ?? 0) + 1)
  }

  /// The expanded read is used by cards. Other consumers see only events still in progress or ahead.
  public func upcoming(_ read: CalendarRead, calendar: Calendar) -> CalendarRead {
    guard case let .events(events) = read else { return read }
    let civilToday = CalendarCivilDate(today, calendar: calendar)
    let localToday = CalendarCivilDateTime(today, calendar: calendar)
    return .events(events.filter { event in
      switch event.temporal {
      case let .allDay(_, end): return end > civilToday
      case let .floating(_, end): return end > localToday
      case let .absolute(_, end, _): return end > today
      }
    })
  }
}
