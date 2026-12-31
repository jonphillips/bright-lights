import BookingWindowKit
import CalendarKit
import Foundation
import BrightLightsSchema

public struct BookingOpening: Equatable, Identifiable, Sendable {
  public enum Scope: Equatable, Sendable {
    case day(Date)
    case onward(Date)
  }

  public let place: Place
  public let stay: Stay
  public let planItem: StayPlanItem
  public let opensAt: Date
  public let scope: Scope
  public let hasPassed: Bool

  public var id: String { "\(place.id.uuidString):\(stay.id.uuidString)" }
  public var day: Date {
    switch scope {
    case let .day(date), let .onward(date): date
    }
  }

  public init(place: Place, stay: Stay, planItem: StayPlanItem, opensAt: Date, scope: Scope, hasPassed: Bool) {
    self.place = place
    self.stay = stay
    self.planItem = planItem
    self.opensAt = opensAt
    self.scope = scope
    self.hasPassed = hasPassed
  }

  public static func all(
    places: [Place], stays: [Stay], planItems: [StayPlanItem], now: Date,
    calendar: Calendar = .current
  ) -> [Self] {
    let placesByID = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let staysByID = Dictionary(stays.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return planItems.compactMap { item in
      guard let place = placesByID[item.placeID], let stay = staysByID[item.stayID],
        let window = place.facts.bookingWindow, !place.facts.dossier.walkInOnly
      else { return nil }
      var stayCalendar = calendar
      stayCalendar.timeZone = TimeZone(identifier: "America/New_York") ?? calendar.timeZone
      guard stay.dayRange(calendar: stayCalendar).upperBound >= stayCalendar.startOfDay(for: now) else { return nil }
      let pinDay = stay.pinDay(item.day, calendar: stayCalendar)
      let targetDay = pinDay ?? stayCalendar.startOfDay(for: stay.arrivesOn)
      guard window.rule != .anyTime,
        let opensAt = moment(window: window, day: targetDay, meal: item.meal, now: now)
      else { return nil }
      let scope: Scope = pinDay.map { .day(stayCalendar.startOfDay(for: $0)) }
        ?? .onward(stayCalendar.startOfDay(for: stay.arrivesOn))
      return Self(place: place, stay: stay, planItem: item, opensAt: opensAt, scope: scope, hasPassed: opensAt < now)
    }.sorted {
      if $0.opensAt != $1.opensAt { return $0.opensAt < $1.opensAt }
      return NameOrder.areInIncreasingOrder($0.place.name, $1.place.name)
    }
  }

  /// When booking opens for a meal on `day`, a New York calendar day, by the place's rule in its own zone.
  static func moment(window: PlaceBookingWindow, day: Date, meal: BrightLightsSchema.Meal?, now: Date) -> Date? {
    guard let timeZone = TimeZone(identifier: window.timeZoneID) else { return nil }
    let mealTime: LocalTime?
    switch meal {
    case .lunch: mealTime = LocalTime(hour: 12, minute: 0)
    case .dinner: mealTime = LocalTime(hour: 19, minute: 0)
    default: mealTime = nil
    }
    // The day is a New York calendar day: read it there, not in the place's zone.
    let openingDay = LocalDate(date: day, in: newYorkCalendar.timeZone)
    return window.rule.usingMealTimeWhenUnstated(mealTime)
      .opening(forMealOn: openingDay, mealTime: mealTime, in: timeZone, now: now)
  }

  /// Possible Bookings keeps a passed opening ("Booking open now") until the stay starts.
  public func isShownInComingUp(now: Date) -> Bool {
    !hasPassed || now < Self.newYorkCalendar.startOfDay(for: stay.arrivesOn)
  }

  /// "for Sat Mar 14" or "for the 14th onward".
  public var targetDescription: String {
    switch scope {
    case let .day(day): "for \(Self.targetDate(day))"
    case let .onward(day): "for the \(Self.ordinalDay(day)) onward"
    }
  }

  /// The opening in the device's zone, with the place's own time named when the zones differ:
  /// "Fri Feb 13, 2:00 PM (9:00 AM New York)".
  public func openingDescription(deviceTimeZone: TimeZone = .current, locale: Locale = .current) -> String {
    Self.openingDescription(opensAt, place: place, deviceTimeZone: deviceTimeZone, locale: locale)
  }

  static func openingDescription(_ opensAt: Date, place: Place, deviceTimeZone: TimeZone, locale: Locale) -> String {
    let dayAndTime = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, timeZone: deviceTimeZone)
      .weekday(.abbreviated).month(.abbreviated).day().hour().minute()
    return opensAt.formatted(dayAndTime)
      + placeTime(opensAt, place: place, deviceTimeZone: deviceTimeZone, locale: locale)
  }

  /// " (9:00 AM New York)" when the place's zone isn't the device's, else nothing. It names the weekday when that
  /// differs too: " (Monday 12:00 AM New York)".
  static func placeTime(_ opensAt: Date, place: Place, deviceTimeZone: TimeZone, locale: Locale) -> String {
    if let zoneID = place.facts.bookingWindow?.timeZoneID, let placeZone = TimeZone(identifier: zoneID),
      placeZone.secondsFromGMT(for: opensAt) != deviceTimeZone.secondsFromGMT(for: opensAt) {
      let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: placeZone)
      func weekday(_ zone: TimeZone) -> String {
        opensAt.formatted(Date.FormatStyle(locale: locale, timeZone: zone).weekday(.wide))
      }
      let day = weekday(placeZone) == weekday(deviceTimeZone) ? "" : weekday(placeZone) + " "
      let city = zoneID.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? zoneID
      return " (\(day)\(opensAt.formatted(time)) \(city))"
    }
    return ""
  }

  static var newYorkCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
    return calendar
  }

  static func targetDate(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = newYorkCalendar.timeZone
    formatter.dateFormat = "EEE MMM d"
    return formatter.string(from: date)
  }

  static func ordinalDay(_ date: Date) -> String {
    let day = newYorkCalendar.component(.day, from: date)
    let suffix: String
    if (11...13).contains(day % 100) {
      suffix = "th"
    } else {
      switch day % 10 {
      case 1: suffix = "st"
      case 2: suffix = "nd"
      case 3: suffix = "rd"
      default: suffix = "th"
      }
    }
    return "\(day)\(suffix)"
  }
}

public enum BookingCalendarPlan {
  /// The event duration is 15 minutes: it gives the booking reminder a visible slot at opening time.
  public static let eventDuration: TimeInterval = 15 * 60
  /// The first alert is 30 minutes early, as pinned in M10 S4.
  public static let earlyAlert: TimeInterval = 30 * 60
  /// Readers can recognize app-made events without sharing their identifiers.
  public static let marker = "Added by Bright Lights"

  public static func desired(openings: [BookingOpening], tries: [TableTry] = [], now: Date) -> [AppEvent] {
    let pinned = openings.compactMap { opening -> AppEvent? in
      guard !opening.hasPassed, opening.opensAt >= now else { return nil }
      return event(key: opening.id, place: opening.place, target: opening.targetDescription,
        opensAt: opening.opensAt, note: nil)
    }
    // One event a try, at the first night's opening. Once that has passed there's none.
    let trying = tries.compactMap { tableTry -> AppEvent? in
      guard case let .opens(nights) = tableTry.booking, let first = nights.first, first.opensAt >= now else { return nil }
      return event(key: tableTry.id, place: tableTry.place, target: "for \(BookingOpening.targetDate(first.day))",
        opensAt: first.opensAt,
        note: nights.contains { $0.opensAt > first.opensAt } ? laterNightsNote : nil)
    }
    return pinned + trying
  }

  public static func event(for opening: BookingOpening) -> AppEvent? {
    event(key: opening.id, place: opening.place, target: opening.targetDescription, opensAt: opening.opensAt, note: nil)
  }

  public static func event(for table: TableTry, opensAt: Date, now: Date) -> AppEvent? {
    guard case let .opens(nights) = table.booking,
      let first = nights.first(where: { $0.opensAt == opensAt && $0.day >= newYorkDay(now) })
    else { return nil }
    return event(key: table.id, place: table.place, target: "for \(BookingOpening.targetDate(first.day))",
      opensAt: opensAt, note: nights.contains { $0.opensAt > opensAt } ? laterNightsNote : nil)
  }

  private static func newYorkDay(_ date: Date) -> Date {
    BookingOpening.newYorkCalendar.startOfDay(for: date)
  }

  static let laterNightsNote = "Other nights open after this. See Possible Bookings."

  private static func event(key: String, place: Place, target: String, opensAt: Date, note: String?) -> AppEvent? {
    guard let window = place.facts.bookingWindow else { return nil }
    let provenance = [window.rule.summary, window.quote, window.sourceURL, note].compactMap { $0 }.joined(separator: "\n")
    let notes = provenance.isEmpty ? marker : "\(provenance)\n\n\(marker)"
    return AppEvent(
      key: key,
      title: "Book \(place.name) (\(target))",
      start: opensAt,
      end: opensAt.addingTimeInterval(eventDuration),
      url: place.facts.bookingURL.flatMap(URL.init(string:)),
      notes: notes,
      alarmOffsets: [-earlyAlert, 0]
    )
  }
}

private extension BookingWindowRule {
  func usingMealTimeWhenUnstated(_ mealTime: LocalTime?) -> Self {
    switch self {
    case let .daysAhead(days, releaseTime): .daysAhead(days, releaseTime: releaseTime ?? mealTime)
    case let .monthly(day, months, releaseTime): .monthly(dayOfMonth: day, monthsAhead: months, releaseTime: releaseTime ?? mealTime)
    case let .sameDayMonthsAhead(months, releaseTime): .sameDayMonthsAhead(months, releaseTime: releaseTime ?? mealTime)
    case .fixedDate, .anyTime: self
    }
  }
}
