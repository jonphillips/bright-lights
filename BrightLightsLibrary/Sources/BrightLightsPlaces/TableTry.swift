import BrightLightsSchema
import Foundation
import OpeningHoursKit

/// One restaurant being tried for on one stay (ADR-0025): its nights in order, each with the moment booking opens.
public struct TableTry: Equatable, Identifiable, Sendable {
  public struct Night: Equatable, Sendable {
    /// A New York calendar day.
    public let day: Date
    public let opensAt: Date

    public init(day: Date, opensAt: Date) {
      self.day = day
      self.opensAt = opensAt
    }
  }

  public enum Booking: Equatable, Sendable {
    case anyTime([Date])
    case opens([Night])
  }

  /// The next moment booking opens, and the nights it opens then.
  public struct NextOpening: Equatable, Sendable {
    public let opensAt: Date
    public let days: [Date]
  }

  public let place: Place
  public let stay: Stay
  public let booking: Booking

  public var id: String { "\(place.id.uuidString):\(stay.id.uuidString)" }

  /// Nil when the switch is off or has no effect, the place has no rule, or no night of the stay is left to try.
  public init?(place: Place, stay: Stay, now: Date) {
    guard place.triesForTableSince != nil, place.canTryForTable, place.householdID == stay.householdID,
      let window = place.facts.bookingWindow
    else { return nil }
    let days = Self.stayNights(stay).filter { Self.isPossible(place, on: $0) }
    let booking: Booking
    if window.rule == .anyTime {
      booking = .anyTime(days)
    } else {
      booking = .opens(days.compactMap { day in
        BookingOpening.moment(window: window, day: day, meal: place.tableMeal, now: now)
          .map { Night(day: day, opensAt: $0) }
      })
    }
    self.place = place
    self.stay = stay
    self.booking = booking
    guard !upcomingDays(now: now).isEmpty else { return nil }
  }

  /// Arrival to the night before departure; the arrival day alone when they're the same day.
  public static func stayNights(_ stay: Stay) -> [Date] {
    let calendar = BookingOpening.newYorkCalendar
    let range = stay.dayRange(calendar: calendar)
    var nights = [range.lowerBound]
    while let next = calendar.date(byAdding: .day, value: 1, to: nights[nights.count - 1]), next < range.upperBound {
      nights.append(next)
    }
    return nights
  }

  /// False when the place's hours say it's closed that day, or it's out of season. Unknown hours count as open.
  static func isPossible(_ place: Place, on day: Date) -> Bool {
    let calendar = BookingOpening.newYorkCalendar
    if let weekday = Weekday.from(day, calendar: calendar), place.hours?.hours.isClosed(on: weekday) == true {
      return false
    }
    switch PlaceSeason.resolve(place.when, today: day, calendar: calendar) {
    case .always, .inSeason: return true
    case .outOfSeason, .ended: return false
    }
  }

  private static func isUpcoming(_ day: Date, now: Date) -> Bool {
    day >= BookingOpening.newYorkCalendar.startOfDay(for: now)
  }

  /// The nights still to come, today's included.
  public func upcomingDays(now: Date) -> [Date] {
    let days: [Date] = switch booking {
    case let .anyTime(days): days
    case let .opens(nights): nights.map(\.day)
    }
    return days.filter { Self.isUpcoming($0, now: now) }
  }

  /// The upcoming nights that can be booked now.
  public func openDays(now: Date) -> [Date] {
    switch booking {
    case .anyTime: upcomingDays(now: now)
    case let .opens(nights): nights.filter { $0.opensAt <= now && Self.isUpcoming($0.day, now: now) }.map(\.day)
    }
  }

  public func nextOpening(now: Date) -> NextOpening? {
    guard case let .opens(nights) = booking else { return nil }
    let waiting = nights.filter { $0.opensAt > now && Self.isUpcoming($0.day, now: now) }
    guard let opensAt = waiting.map(\.opensAt).min() else { return nil }
    return NextOpening(opensAt: opensAt, days: waiting.filter { $0.opensAt == opensAt }.map(\.day))
  }

  /// "Sun Mar 15 opens Fri Feb 13, 9:00 AM" while a night is still to open; after that, "Open now".
  public func openingSummary(now: Date, deviceTimeZone: TimeZone = .current, locale: Locale = .current) -> String {
    if let next = nextOpening(now: now) {
      let moment = BookingOpening.openingDescription(
        next.opensAt, place: place, deviceTimeZone: deviceTimeZone, locale: locale)
      return "\(Self.dayRanges(next.days)) opens \(moment)"
    }
    if case .anyTime = booking { return "Book any time" }
    return "Open now"
  }

  /// Possible Bookings's first line: the next night to open, or every night once they all can be booked.
  public func comingUpLabel(now: Date, deviceTimeZone: TimeZone = .current, locale: Locale = .current) -> String {
    let nights = nextOpening(now: now) == nil
      ? Self.dayRanges(upcomingDays(now: now))
      : openingSummary(now: now, deviceTimeZone: deviceTimeZone, locale: locale)
    return "\(place.name) · \(nights)"
  }

  /// Possible Bookings's second line: what's already open, or how to book.
  public func comingUpDetail(now: Date) -> String? {
    if nextOpening(now: now) == nil { return openingSummary(now: now) }
    let open = openDays(now: now)
    return open.isEmpty ? nil : "Open now: \(Self.dayRanges(open))"
  }

  /// "Sat Mar 14–Sun Mar 15, Tue Mar 17": nights in a row are one range.
  public static func dayRanges(_ days: [Date]) -> String {
    let calendar = BookingOpening.newYorkCalendar
    var runs: [(first: Date, last: Date)] = []
    for day in days {
      if let last = runs.last?.last, calendar.date(byAdding: .day, value: 1, to: last) == day {
        runs[runs.count - 1].last = day
      } else {
        runs.append((day, day))
      }
    }
    return runs.map { run in
      run.first == run.last
        ? BookingOpening.targetDate(run.first)
        : "\(BookingOpening.targetDate(run.first))–\(BookingOpening.targetDate(run.last))"
    }.joined(separator: ", ")
  }
}

public extension Place {
  /// The meal a table is wanted for: dinner, or what the place serves instead.
  var tableMeal: BrightLightsSchema.Meal {
    if meals.values.contains(.dinner) { return .dinner }
    if meals.values.contains(.lunch) { return .lunch }
    return BrightLightsSchema.Meal.allCases.first(where: meals.values.contains) ?? .dinner
  }

  /// The switch is on and has an effect (ADR-0025 D1).
  var isTriedForTable: Bool { triesForTableSince != nil && canTryForTable }
}

/// The one source of booking openings, at most one for each stay and place: an outcome means none; else a pin
/// with a day has its own; else the switch gives a try; else a pin with no day opens for the stay's first day.
public struct StayOpenings: Equatable, Sendable {
  public let pinned: [BookingOpening]
  public let tries: [TableTry]

  private struct Pair: Hashable {
    let stayID: UUID
    let placeID: UUID
  }

  public init(
    places: [Place], stays: [Stay], planItems: [StayPlanItem], outcomes: [TableOutcome], now: Date
  ) {
    let settled = Set(outcomes.map { Pair(stayID: $0.stayID, placeID: $0.placeID) })
    let tried = Set(places.filter(\.isTriedForTable).map(\.id))
    let calendar = BookingOpening.newYorkCalendar
    let staysByID = Dictionary(stays.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    func hasDay(_ item: StayPlanItem) -> Bool {
      staysByID[item.stayID]?.pinDay(item.day, calendar: calendar) != nil
    }
    let pins = planItems.filter { item in
      !settled.contains(Pair(stayID: item.stayID, placeID: item.placeID))
        && (hasDay(item) || !tried.contains(item.placeID))
    }
    pinned = BookingOpening.all(places: places, stays: stays, planItems: pins, now: now)
    let narrowed = Set(pins.filter { hasDay($0) }.map { Pair(stayID: $0.stayID, placeID: $0.placeID) })
    tries = places.filter(\.isTriedForTable).flatMap { place in
      stays.compactMap { stay -> TableTry? in
        let pair = Pair(stayID: stay.id, placeID: place.id)
        guard !settled.contains(pair), !narrowed.contains(pair) else { return nil }
        return TableTry(place: place, stay: stay, now: now)
      }
    }.sorted {
      if $0.stay.arrivesOn != $1.stay.arrivesOn { return $0.stay.arrivesOn < $1.stay.arrivesOn }
      return NameOrder.areInIncreasingOrder($0.place.name, $1.place.name)
    }
  }

  /// Pins that narrow a try to one day, until that day has passed.
  public func triedPins(now: Date) -> [BookingOpening] {
    let today = BookingOpening.newYorkCalendar.startOfDay(for: now)
    return pinned.filter { $0.place.isTriedForTable && $0.day >= today }
  }
}
