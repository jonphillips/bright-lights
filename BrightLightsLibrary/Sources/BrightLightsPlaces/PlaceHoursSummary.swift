import BrightLightsSchema
import Foundation
import OpeningHoursKit

public enum PlaceHoursSummary {
  public static func make(_ placeHours: PlaceHours?, today: Date, calendar: Calendar = .current, locale: Locale = .current) -> String? {
    guard let placeHours, placeHours.hours.hasAnyAssertion,
      let weekday = Weekday.from(today, calendar: calendar)
    else { return nil }

    var lines: [String]
    switch placeHours.hours[weekday] {
    case .closed:
      lines = ["Closed today"]
    case .unknown:
      lines = ["Hours unknown today"]
    case let .open(periods):
      let detail = periods.map { PlaceHoursText.display($0, locale: locale, calendar: calendar) }.joined(separator: ", ")
      lines = [detail.isEmpty ? "Open today" : "Open today \(detail)"]
    }

    let closedDays = Weekday.allCases.filter { placeHours.hours[$0].isClosed }
    if !closedDays.isEmpty {
      lines.append("Closed \(closedDays.map(\.shortLabel).joined(separator: ", "))")
    }
    return lines.joined(separator: " · ")
  }
}
