import BrightLightsSchema
import Foundation

/// Intentionally lossy map projection: omits unlocated rows and all non-map plan details.
public enum StayTripMap {
  public struct Pin: Identifiable, Sendable {
    public enum Target: Hashable, Sendable {
      case place(Place.ID)
      case event(StayCalendarProjection.Row.ID)
    }
    public let title: String
    public let latitude: Double
    public let longitude: Double
    public let dayIndex: Int?
    public let dayCode: String?
    public let target: Target
    public var id: Target { target }
  }

  /// "Mon", the word the day's tile has. A stay of eight days or more repeats a weekday, so it adds the date.
  public static func dayCode(for date: Date, dayCount: Int) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let weekday = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][calendar.component(.weekday, from: date) - 1]
    return dayCount >= 8 ? "\(weekday) \(calendar.component(.day, from: date))" : weekday
  }

  public static func pins(plan: StayPlanProjection, calendar: StayCalendarProjection, places: [Place]) -> [Pin] {
    var result: [Pin] = []
    let placesByID = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var newYork = Calendar(identifier: .gregorian)
    newYork.timeZone = TimeZone(identifier: "America/New_York")!
    for (index, day) in plan.days.enumerated() {
      let events = calendar.days.first { $0.date == day.date }?.events ?? []
      let plannedIDs = Set(day.places.map(\.place.id))
      let timeline = StayCalendarProjection.timelineRows(
        calendarEvents: events, bookings: day.bookings, places: day.places, allPlaces: places, on: day.date, calendar: newYork
      )
      func appendPlace(_ place: Place) {
        result.append(Pin(title: place.name, latitude: place.latitude, longitude: place.longitude,
          dayIndex: index, dayCode: dayCode(for: day.date, dayCount: plan.days.count), target: .place(place.id)))
      }
      for row in timeline {
        switch row {
        case let .calendar(row):
          if let id = row.matchedPlaceID, plannedIDs.contains(id) { continue }
          // A multi-day event keeps one row ID on every day, so it is pinned once, on its first day.
          if result.contains(where: { $0.target == .event(row.id) }) { continue }
          let matched = row.matchedPlaceID.flatMap { placesByID[$0] }
          let coordinates: (Double, Double)?
          if let latitude = row.event.latitude, let longitude = row.event.longitude {
            coordinates = (latitude, longitude)
          } else if let matched {
            coordinates = (matched.latitude, matched.longitude)
          } else { coordinates = nil }
          guard let (latitude, longitude) = coordinates else { continue }
          result.append(Pin(title: row.event.title, latitude: latitude, longitude: longitude,
            dayIndex: index, dayCode: dayCode(for: day.date, dayCount: plan.days.count), target: .event(row.id)))
        case let .place(planned, _): appendPlace(planned.place)
        case let .reservation(row, place):
          if !result.contains(where: { $0.target == .event(row.id) }) {
            result.append(Pin(title: place.name, latitude: place.latitude, longitude: place.longitude,
              dayIndex: index, dayCode: dayCode(for: day.date, dayCount: plan.days.count), target: .event(row.id)))
          }
        case let .booking(_, event):
          if let event, let latitude = event.event.latitude, let longitude = event.event.longitude,
            !result.contains(where: { $0.target == .event(event.id) }) {
            result.append(Pin(title: event.event.title, latitude: latitude, longitude: longitude,
              dayIndex: index, dayCode: dayCode(for: day.date, dayCount: plan.days.count), target: .event(event.id)))
          }
        }
      }
      for planned in StayCalendarProjection.unmealedPlaces(day.places, timeline: timeline) { appendPlace(planned.place) }
    }
    for planned in plan.thisStay {
      result.append(Pin(title: planned.place.name, latitude: planned.place.latitude, longitude: planned.place.longitude,
        dayIndex: nil, dayCode: nil, target: .place(planned.place.id)))
    }
    return result
  }
}
