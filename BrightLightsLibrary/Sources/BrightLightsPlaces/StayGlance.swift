import BrightLightsSchema
import Foundation

/// The day boxes use the same ordering and matches as the stay plan.
public enum StayGlance {
  public enum Item: Equatable, Sendable {
    case event(title: String, time: Date?)
    case booking(title: String, time: Date)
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
      booked: plan.days.reduce(0) { $0 + $1.bookings.count },
      options: plan.days.reduce(0) { $0 + $1.options.count } + (plan.extraDay?.items.count ?? 0),
      places: plan.days.reduce(plan.thisStay.count) { $0 + $1.places.count }
    )
  }

  public static func days(
    plan: StayPlanProjection, calendar: StayCalendarProjection, newYork: Calendar
  ) -> [Day] {
    let calendarDays = Dictionary(uniqueKeysWithValues: calendar.days.map { ($0.date, $0.events) })
    return plan.days.map { day in
      let bookings = Set(day.bookings.map(\.listing.id))
      let events = calendarDays[day.date] ?? []
      let matchedPlaces = Set(events.compactMap(\.matchedPlaceID))
      let timeline = StayCalendarProjection.timelineRows(
        calendarEvents: events, bookings: day.bookings, places: day.places,
        on: day.date, calendar: newYork
      )
      var items: [Item] = timeline.compactMap { row in
        switch row {
        case let .calendar(event):
          if let id = event.matchedListingID, bookings.contains(id) { return nil }
          return .event(title: event.event.title, time: event.start)
        case let .booking(item):
          return .booking(title: item.listing.title, time: item.listing.startsAt)
        case let .place(item):
          if matchedPlaces.contains(item.place.id) { return nil }
          return .place(name: item.place.name, meal: item.item.meal)
        }
      }
      let unmealed = day.places.filter { $0.item.meal == nil && !matchedPlaces.contains($0.place.id) }.sorted {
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
