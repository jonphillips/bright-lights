import BookingWindowKit
import BrightLightsSchema
import Dependencies
import Foundation
import Observation

public enum BookingRuleKind: String, CaseIterable, Identifiable, Sendable {
  case daysAhead
  case sameDayMonthsAhead
  case monthly
  case fixedDate
  case anyTime
  case walkInOnly

  public var id: Self { self }
  public var title: String {
    switch self {
    case .daysAhead: "Days ahead"
    case .sameDayMonthsAhead: "Same day N months before"
    case .monthly: "On a day each month"
    case .fixedDate: "A fixed date"
    case .anyTime: "Any time"
    case .walkInOnly: "Walk-in only"
    }
  }
}

@MainActor
@Observable
public final class BookingRuleEditorModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.placeTimeZoneClient) private var timeZoneClient

  public var kind: BookingRuleKind = .daysAhead
  public var daysAhead = 30
  public var monthsAhead = 1
  public var dayOfMonth = 1
  public var opensOn: Date
  public var opensAt: Date
  public var hasOpeningTime = true
  public var bookingURL: String
  public private(set) var isSaving = false
  public private(set) var errorMessage: String?

  private let place: Place
  private let calendar: Calendar

  public init(place: Place, calendar: Calendar = .current) {
    @Dependency(\.date.now) var now
    self.place = place
    self.calendar = calendar
    opensOn = now
    opensAt = now
    bookingURL = place.facts.bookingURL ?? ""
    load(from: place, now: now)
  }

  public var isValid: Bool {
    switch kind {
    case .daysAhead: daysAhead >= 0
    case .sameDayMonthsAhead: monthsAhead >= 0
    case .monthly: (1...31).contains(dayOfMonth) && monthsAhead >= 0
    case .fixedDate, .anyTime, .walkInOnly: true
    }
  }

  public func clearError() { errorMessage = nil }

  @discardableResult
  public func save() async -> Bool {
    guard isValid else { return false }
    isSaving = true
    defer { isSaving = false }
    let now = dateNow
    do {
      let savingKind = kind
      let window: PlaceBookingWindow?
      if savingKind == .walkInOnly {
        window = nil
      } else {
        let rule = makeRule()
        let previousWindow = place.facts.bookingWindow
        var timeZoneID = previousWindow?.timeZoneID ?? "America/New_York"
        if previousWindow?.rule != rule {
          timeZoneID = await timeZoneClient.timeZoneID(place.latitude, place.longitude) ?? "America/New_York"
        }
        window = PlaceBookingWindow(rule: rule, timeZoneID: timeZoneID, source: .hand, foundAt: now)
      }
      let walkInOnly = savingKind == .walkInOnly
      let editedURL = bookingURL != (place.facts.bookingURL ?? "")
      let url = bookingURL.isEmpty ? nil : bookingURL
      let placeID = place.id
      let saved = try await database.write { db in
        guard let current = try Place.find(placeID).fetchOne(db) else { return false }
        var facts = current.facts
        facts.bookingWindow = window
        facts.dossier.walkInOnly = walkInOnly
        if editedURL {
          facts.bookingURL = url
          facts.dossier.sources.bookingURL = url.map { PlaceSource(url: $0, at: now) }
        }
        try PlaceOperations.setFacts(facts, for: placeID, now: now, in: db)
        return true
      }
      guard saved else {
        errorMessage = "This place no longer exists."
        return false
      }
      errorMessage = nil
      return true
    } catch {
      errorMessage = error.localizedDescription
      return false
    }
  }

  private func load(from place: Place, now: Date) {
    guard let window = place.facts.bookingWindow else {
      if place.facts.dossier.walkInOnly { kind = .walkInOnly }
      return
    }
    switch window.rule {
    case let .daysAhead(days, time):
      kind = .daysAhead
      daysAhead = days
      setTime(time, now: now)
    case let .sameDayMonthsAhead(months, time):
      kind = .sameDayMonthsAhead
      monthsAhead = months
      setTime(time, now: now)
    case let .monthly(day, months, time):
      kind = .monthly
      dayOfMonth = day
      monthsAhead = months
      setTime(time, now: now)
    case let .fixedDate(value):
      kind = .fixedDate
      opensOn = value.date.date(in: calendar.timeZone) ?? now
      opensAt = date(for: value.time, relativeTo: now)
    case .anyTime:
      kind = .anyTime
    }
  }

  private func setTime(_ time: LocalTime?, now: Date) {
    hasOpeningTime = time != nil
    if let time { opensAt = date(for: time, relativeTo: now) }
  }

  private func date(for time: LocalTime, relativeTo now: Date) -> Date {
    var components = calendar.dateComponents([.year, .month, .day], from: now)
    components.hour = time.hour
    components.minute = time.minute
    return calendar.date(from: components) ?? now
  }

  private func localTime() -> LocalTime? {
    guard hasOpeningTime else { return nil }
    let components = calendar.dateComponents([.hour, .minute], from: opensAt)
    return LocalTime(hour: components.hour ?? 0, minute: components.minute ?? 0)
  }

  private func makeRule() -> BookingWindowRule {
    switch kind {
    case .daysAhead: .daysAhead(daysAhead, releaseTime: localTime())
    case .sameDayMonthsAhead: .sameDayMonthsAhead(monthsAhead, releaseTime: localTime())
    case .monthly: .monthly(dayOfMonth: dayOfMonth, monthsAhead: monthsAhead, releaseTime: localTime())
    case .fixedDate:
      .fixedDate(LocalDateTime(
        date: LocalDate(date: opensOn, in: calendar.timeZone), time: localTime() ?? Self.midnight
      ))
    case .anyTime, .walkInOnly: .anyTime
    }
  }

  private static let midnight = LocalTime(hour: 0, minute: 0)!
}
