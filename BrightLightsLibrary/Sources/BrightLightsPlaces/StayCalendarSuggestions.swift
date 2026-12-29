import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Foundation

/// Deterministic offers for stays implied by a chosen calendar.
public enum StayCalendarSuggestions {
  public enum Action: Equatable, Sendable {
    case start(arrival: Date)
    case setDeparture(stayID: UUID, date: Date)
    case addSpan(arrival: Date, departure: Date)
  }

  public struct Suggestion: Equatable, Identifiable, Sendable {
    public let event: CalendarObservedEvent
    public let action: Action
    public var id: String { "\(StayCalendarProjection.dismissalKey(for: event))|\(action.identity)" }
  }

  /// Airport codes used to identify New York airports in a route.
  public static let newYorkAirports: Set<String> = ["JFK", "LGA", "EWR"]

  public static func suggestions(
    from read: CalendarRead, stays: [Stay], dismissed: Set<String>, calendar: Calendar,
    newYorkEventKeys: Set<String> = []
  ) -> [Suggestion] {
    guard case let .events(events) = read else { return [] }
    var newYork = calendar
    newYork.timeZone = TimeZone(identifier: "America/New_York") ?? calendar.timeZone
    return events.compactMap { event in
      let key = StayCalendarProjection.dismissalKey(for: event)
      guard !dismissed.contains(key) else { return nil }
      if let route = flightRoute(for: event) {
        if newYorkAirports.contains(route.destination),
          let arrival = eventEndDay(event, calendar: newYork),
          !stays.contains(where: { $0.dayRange(calendar: newYork).contains(arrival) }) {
          return Suggestion(event: event, action: .start(arrival: arrival))
        }
        if newYorkAirports.contains(route.origin),
          let departure = eventStartDay(event, calendar: newYork),
          let stay = stays.first(where: { stay in
            guard stay.departureKind != .booked else { return false }
            let arrival = newYork.startOfDay(for: stay.arrivesOn)
            let limit: Date
            if stay.departureKind == .open {
              limit = newYork.date(byAdding: .day, value: 7, to: arrival) ?? arrival
            } else {
              limit = newYork.startOfDay(for: stay.departsOn ?? arrival)
            }
            return departure >= arrival && departure <= limit
          }) {
          return Suggestion(event: event, action: .setDeparture(stayID: stay.id, date: departure))
        }
      }
      if let span = staySpan(for: event, calendar: newYork, isNewYork: newYorkEventKeys.contains(key)),
        !stays.contains(where: { stay in
          let range = stay.dayRange(calendar: newYork)
          return span.arrival <= range.upperBound && range.lowerBound <= span.departure
        }) {
        return Suggestion(event: event, action: .addSpan(arrival: span.arrival, departure: span.departure))
      }
      return nil
    }.sorted {
      let lhs = $0.action.sortDate
      let rhs = $1.action.sortDate
      return lhs == rhs ? $0.id < $1.id : lhs < rhs
    }
  }

  public struct FlightRoute: Hashable, Sendable {
    public let origin: String
    public let destination: String

    public init(origin: String, destination: String) {
      self.origin = origin
      self.destination = destination
    }
  }

  /// Requires one unambiguous airport route and a flight marker or one airline number.
  public static func flightRoute(for event: CalendarObservedEvent) -> FlightRoute? {
    let narrative = [event.title, event.notes ?? ""].joined(separator: " ")
    let routeText = [event.title, event.location ?? "", event.notes ?? ""].joined(separator: " ")
    let routes = Set(airportRoutes(in: routeText))
    guard routes.count == 1 else { return nil }
    let flightMarker = narrative.range(of: "flight", options: .caseInsensitive) != nil || narrative.contains("✈")
    let flightNumbers = matches("(?<![A-Z0-9])[A-Z0-9]{2}\\s?\\d{1,4}(?!\\d)", in: narrative)
      .filter { number in
        let digits = number.filter(\.isNumber)
        return !(digits.count == 4 && (digits.hasPrefix("19") || digits.hasPrefix("20")))
      }
    guard flightMarker || flightNumbers.count == 1 else { return nil }
    return routes.first
  }

  /// Whether an event is about New York, using the existing flight-route and place-name recognizers.
  public static func isNewYorkEvent(_ event: CalendarObservedEvent) -> Bool {
    if let route = flightRoute(for: event),
      newYorkAirports.contains(route.origin) || newYorkAirports.contains(route.destination) { return true }
    return [event.title, event.location ?? ""].contains(where: mentionsNewYork)
  }

  /// Shared title/location recognizer used by calendar filtering and stay-span suggestions.
  public static func mentionsNewYork(_ text: String) -> Bool {
    let value = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    return ["new york", "nyc", "manhattan", "brooklyn", "williamsburg"].contains { name in
      value.range(of: "\\b\(name)\\b", options: .regularExpression) != nil
    }
  }

  private static func airportRoutes(in text: String) -> [FlightRoute] {
    let pattern = "(?<![A-Z])([A-Z]{3})\\s*(?:(?i:to)|→|-)\\s*([A-Z]{3})(?![A-Z])"
    return capturePairs(pattern, in: text).compactMap { pair in
      guard pair.count == 2 else { return nil }
      return FlightRoute(origin: pair[0], destination: pair[1])
    }
  }

  private static func staySpan(for event: CalendarObservedEvent, calendar: Calendar, isNewYork: Bool) -> (arrival: Date, departure: Date)? {
    guard case let .allDay(start, endExclusive) = event.temporal,
      let dayOffset = endExclusive.dayNumber(since: start), dayOffset >= 3,
      isNewYork || mentionsNewYork(event.title),
      let arrival = start.date(in: calendar.timeZone),
      let departure = endExclusive.adding(days: -1)?.date(in: calendar.timeZone)
    else { return nil }
    return (calendar.startOfDay(for: arrival), calendar.startOfDay(for: departure))
  }

  private static func eventStartDay(_ event: CalendarObservedEvent, calendar: Calendar) -> Date? {
    switch event.temporal {
    case let .absolute(start, _, _): calendar.startOfDay(for: start)
    case let .floating(start, _): start.date.date(in: calendar.timeZone)
    case let .allDay(start, _): start.date(in: calendar.timeZone)
    }
  }

  private static func eventEndDay(_ event: CalendarObservedEvent, calendar: Calendar) -> Date? {
    switch event.temporal {
    case let .absolute(_, end, _): calendar.startOfDay(for: end)
    case let .floating(_, end): end.date.date(in: calendar.timeZone)
    case let .allDay(_, endExclusive): endExclusive.adding(days: -1)?.date(in: calendar.timeZone)
    }
  }

  private static func matches(_ pattern: String, in string: String) -> [String] {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    let range = NSRange(string.startIndex..., in: string)
    return regex.matches(in: string, range: range).compactMap { match in
      Range(match.range, in: string).map { String(string[$0]) }
    }
  }

  private static func capturePairs(_ pattern: String, in string: String) -> [[String]] {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    let range = NSRange(string.startIndex..., in: string)
    return regex.matches(in: string, range: range).map { match in
      (1..<match.numberOfRanges).compactMap { index in
        Range(match.range(at: index), in: string).map { String(string[$0]) }
      }
    }
  }
}

private extension StayCalendarSuggestions.Action {
  var identity: String {
    switch self {
    case let .start(arrival): "arrival|\(arrival.timeIntervalSince1970)"
    case let .setDeparture(stayID, date): "departure|\(stayID.uuidString)|\(date.timeIntervalSince1970)"
    case let .addSpan(arrival, departure): "span|\(arrival.timeIntervalSince1970)|\(departure.timeIntervalSince1970)"
    }
  }

  var sortDate: Date {
    switch self {
    case let .start(arrival), let .addSpan(arrival, _): arrival
    case let .setDeparture(_, date): date
    }
  }
}
