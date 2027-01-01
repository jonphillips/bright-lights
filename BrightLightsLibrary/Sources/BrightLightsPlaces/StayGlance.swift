import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Foundation

/// The day boxes use the same ordering and matches as the stay plan.
public enum StayGlance {
  public struct Option: Equatable, Sendable {
    public let title: String
    public let time: Date?
    public let badge: String?
  }

  /// One thing scheduled on a day. `lights` marks what makes the night a booked one (ADR-0008 Amendment 6).
  public enum Item: Equatable, Sendable {
    /// A calendar event, or a place with one. No time means it's all day.
    case event(title: String, time: Date?, lights: Bool = false)
    case booking(title: String, time: Date?, badge: String? = nil, lights: Bool = false)
    case place(name: String, meal: Meal?, lights: Bool = false)
  }

  public struct Day: Identifiable, Equatable, Sendable {
    public let date: Date
    public let items: [Item]
    public let options: [Option]
    /// Something booked starts this evening (ADR-0008 Amendment 6).
    public let isLit: Bool
    public var id: Date { date }
  }

  public struct Summary: Equatable, Sendable {
    public let options: Int
    public let places: Int

    public init(options: Int, places: Int) {
      self.options = options
      self.places = places
    }
  }

  public static func summary(
    plan: StayPlanProjection, calendar: StayCalendarProjection? = nil, outcomes: [TableOutcome] = []
  ) -> Summary {
    let events = (calendar?.days.flatMap(\.events) ?? []).filter { isBooking($0) }
    let matchedListings = Set(events.compactMap(\.matchedListingID))
    let matchedPlaces = Set(events.compactMap(\.matchedPlaceID))
    let bookedPlaces = matchedPlaces.union(outcomes.filter { $0.outcome == .booked }.map(\.placeID))
    let options = plan.days.flatMap(\.options) + (plan.extraDay?.items ?? [])
    let places = plan.days.flatMap(\.places) + plan.thisStay
    return Summary(
      options: options.filter { !matchedListings.contains($0.id) }.count,
      places: Set(places.map(\.place.id)).subtracting(bookedPlaces).count
    )
  }

  /// An all-day event of three days or more names the trip itself, so it isn't a booking.
  static func isBooking(_ row: StayCalendarProjection.Row) -> Bool {
    if case let .allDay(start, end) = row.event.temporal,
      let thirdDay = start.adding(days: 2), end > thirdDay { return false }
    return true
  }

  public static func days(
    plan: StayPlanProjection, calendar: StayCalendarProjection, newYork: Calendar, places: [Place] = [],
    outcomes: [TableOutcome] = []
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
        case let .calendar(event):
          return .event(title: event.event.title, time: event.start, lights: lights(event))
        case let .booking(item, event):
          let time: Date? = if case .day = item.listing.time { event?.start } else { item.listing.startsAt }
          return .booking(
            title: item.listing.title, time: time, badge: item.badge, lights: showLights(item, events: events))
        case let .place(planned, event):
          guard let event else {
            let lights = tableLights(planned, events: events, outcomes: outcomes)
            return .place(name: planned.place.name, meal: planned.item.meal, lights: lights)
          }
          // A timed event folded into the row answers for it. Another for the same place has its own row.
          return .event(title: planned.place.name, time: event.start,
            lights: event.start == nil ? tableLights(planned, events: events, outcomes: outcomes) : lights(event))
        case let .reservation(event, place):
          return .event(title: place.name, time: event.start, lights: lights(event))
        }
      }
      let unmealed = StayCalendarProjection.unmealedPlaces(day.places, timeline: timeline).sorted {
        let order = NameOrder.compare($0.place.name, $1.place.name)
        return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
      }
      items += unmealed.map { .place(name: $0.place.name, meal: nil) }
      return Day(
        date: day.date, items: items,
        options: day.options.compactMap { option in
          guard !events.contains(where: { $0.matchedListingID == option.id && isBooking($0) }) else { return nil }
          let time: Date? = if case .performance = option.listing.time { option.listing.startsAt } else { nil }
          return Option(title: option.listing.title, time: time, badge: option.badge)
        }.sorted {
          switch ($0.time, $1.time) {
          case let (lhs?, rhs?) where lhs != rhs: lhs < rhs
          case (nil, .some): true
          case (.some, nil): false
          default: NameOrder.areInIncreasingOrder($0.title, $1.title)
          }
        },
        isLit: isLit(day: day, events: events, outcomes: outcomes)
      )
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
