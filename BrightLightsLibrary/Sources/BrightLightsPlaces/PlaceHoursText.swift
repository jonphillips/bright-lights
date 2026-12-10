import Foundation
import OpeningHoursKit

public enum PlaceHoursText {
  public static func display(_ interval: OpenInterval, locale: Locale = .current, calendar: Calendar = .current) -> String {
    let open = time(interval.open, locale: locale, calendar: calendar)
    let close = time(interval.close, locale: locale, calendar: calendar)
    if let openPeriod = period(in: open, locale: locale), openPeriod == period(in: close, locale: locale) {
      return "\(withoutPeriod(open, locale: locale))–\(close)"
    }
    return "\(open)–\(close)"
  }

  public static func displayTime(_ minute: Int, locale: Locale = .current, calendar: Calendar = .current) -> String {
    time(minute, locale: locale, calendar: calendar)
  }

  public static func display(_ period: ServicePeriod, locale: Locale = .current, calendar: Calendar = .current) -> String {
    guard let interval = period.interval else { return period.meal?.label ?? "Open" }
    let times = display(interval, locale: locale, calendar: calendar)
    return period.meal.map { "\($0.label) \(times)" } ?? times
  }

  public static func display(_ hours: DayHours, locale: Locale = .current, calendar: Calendar = .current) -> String {
    switch hours {
    case .closed: "Closed"
    case .unknown: "—"
    case let .open(periods): periods.isEmpty ? "Open" : periods.map { display($0, locale: locale, calendar: calendar) }.joined(separator: ", ")
    }
  }

  private static func time(_ minute: Int, locale: Locale, calendar: Calendar) -> String {
    let wrapped = ((minute % (24 * 60)) + 24 * 60) % (24 * 60)
    let calendar = calendar
    var components = DateComponents()
    components.year = 2001
    components.month = 1
    components.day = 1
    components.hour = wrapped / 60
    components.minute = wrapped % 60
    let date = calendar.date(from: components) ?? Date(timeIntervalSince1970: TimeInterval(wrapped * 60))
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.timeStyle = .short
    formatter.dateStyle = .none
    return formatter.string(from: date)
      .replacingOccurrences(of: ":00", with: "")
      .replacingOccurrences(of: "\u{202F}", with: " ")
      .replacingOccurrences(of: "\u{00A0}", with: " ")
  }

  private static func period(in value: String, locale: Locale) -> String? {
    let formatter = DateFormatter()
    formatter.locale = locale
    return [formatter.amSymbol, formatter.pmSymbol].first { !$0.isEmpty && value.localizedCaseInsensitiveContains($0) }
  }

  private static func withoutPeriod(_ value: String, locale: Locale) -> String {
    guard let period = period(in: value, locale: locale),
      let range = value.range(of: period, options: .caseInsensitive, range: value.startIndex..<value.endIndex)
    else { return value }
    return value[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
