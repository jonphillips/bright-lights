import CalendarKit
import CalendarKitEventKit
import Foundation

/// Which events we said aren't what they were matched to, kept on this device.
public extension StayCalendarProjection {
  static func dismissalKey(for event: CalendarObservedEvent) -> String {
    "\(event.externalIdentifier ?? event.id)|\(event.temporal.identityDescription)"
  }

  static func readDismissals(from value: String) -> [String: Date] {
    guard let data = value.data(using: .utf8),
      let values = try? JSONDecoder().decode([String: Date].self, from: data) else { return [:] }
    return values
  }

  static func encodedDismissals(_ values: [String: Date]) -> String? {
    guard let data = try? JSONEncoder().encode(values) else { return nil }
    return String(data: data, encoding: .utf8)
  }

  static func prunedDismissals(
    _ values: [String: Date], now: Date, calendar: Calendar
  ) -> [String: Date] {
    let cutoff = calendar.date(byAdding: .day, value: -120, to: now) ?? .distantPast
    return values.filter { $0.value >= cutoff }
  }
}
