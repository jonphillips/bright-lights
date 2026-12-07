import BrightLightsSchema
import Dependencies
import Foundation
import Observation
import OpeningHoursKit
import SQLiteData

public enum PlaceHoursDayStatus: String, CaseIterable, Equatable, Identifiable, Sendable {
  case open
  case closed
  case unknown
  public var id: String { rawValue }
  public var title: String { rawValue.capitalized }
}

public struct EditableHoursPeriod: Identifiable, Equatable, Sendable {
  public var id: UUID
  public var meal: OpeningHoursKit.Meal?
  public var openingTime = ""
  public var closingTime = ""

  public init(id: UUID, meal: OpeningHoursKit.Meal? = nil, interval: OpenInterval? = nil) {
    self.id = id
    self.meal = meal
    self.openingTime = interval.map { OpenInterval.clockText($0.open) } ?? ""
    self.closingTime = interval.map { OpenInterval.clockText($0.close) } ?? ""
  }

  public var hasInvalidTimeEntry: Bool {
    let openingIsEmpty = openingTime.trimmingCharacters(in: .whitespaces).isEmpty
    let closingIsEmpty = closingTime.trimmingCharacters(in: .whitespaces).isEmpty
    if openingIsEmpty && closingIsEmpty { return false }
    guard !openingIsEmpty, !closingIsEmpty else { return true }
    return OpenInterval.parse(open: openingTime, close: closingTime) == nil
  }

  public var validationMessage: String? {
    hasInvalidTimeEntry ? "Use 24-hour times, like 17:30" : nil
  }
}

public struct EditableHoursDay: Identifiable, Equatable, Sendable {
  public var id: Int { weekday.rawValue }
  public var weekday: Weekday
  public var status: PlaceHoursDayStatus
  public var periods: [EditableHoursPeriod]
}

@MainActor
@Observable
public final class PlaceHoursEditorModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.uuid) private var uuid

  public private(set) var errorMessage: String?
  public var days: [EditableHoursDay]
  private let placeID: UUID

  public var hasInvalidPeriods: Bool {
    days.filter { $0.status == .open }.flatMap(\.periods).contains(where: \.hasInvalidTimeEntry)
  }

  public func clearError() { errorMessage = nil }

  public init(placeID: UUID, hours: WeeklyHours?) {
    @Dependency(\.uuid) var uuid
    self.placeID = placeID
    let initial = hours ?? .unknown
    days = Weekday.allCases.map { weekday in
      let dayHours = initial[weekday]
      switch dayHours {
      case .unknown:
        return EditableHoursDay(weekday: weekday, status: .unknown, periods: [])
      case .closed:
        return EditableHoursDay(weekday: weekday, status: .closed, periods: [])
      case let .open(periods):
        return EditableHoursDay(weekday: weekday, status: .open,
          periods: periods.map { EditableHoursPeriod(id: uuid(), meal: $0.meal, interval: $0.interval) })
      }
    }
  }

  public func status(for weekday: Weekday) -> PlaceHoursDayStatus {
    days[weekday.rawValue].status
  }

  public func setStatus(_ status: PlaceHoursDayStatus, for weekday: Weekday) {
    days[weekday.rawValue].status = status
  }

  public func addPeriod(to weekday: Weekday) {
    days[weekday.rawValue].status = .open
    days[weekday.rawValue].periods.append(EditableHoursPeriod(id: uuid(), meal: nil))
  }

  public func removePeriod(_ id: UUID, from weekday: Weekday) {
    days[weekday.rawValue].periods.removeAll { $0.id == id }
  }

  public func setMeal(_ meal: OpeningHoursKit.Meal?, periodID: UUID, on weekday: Weekday) {
    guard let index = days[weekday.rawValue].periods.firstIndex(where: { $0.id == periodID }) else { return }
    days[weekday.rawValue].periods[index].meal = meal
  }

  public func setTime(_ value: String, isOpening: Bool, periodID: UUID, on weekday: Weekday) {
    guard let index = days[weekday.rawValue].periods.firstIndex(where: { $0.id == periodID }) else { return }
    if isOpening { days[weekday.rawValue].periods[index].openingTime = value }
    else { days[weekday.rawValue].periods[index].closingTime = value }
  }

  public func scheduleToSave() -> WeeklyHours? {
    let mapped = days.map { day -> DayHours in
      switch day.status {
      case .unknown: return .unknown
      case .closed: return .closed
      case .open:
        let periods: [ServicePeriod] = day.periods.compactMap { editable -> ServicePeriod? in
          let interval = OpenInterval.parse(open: editable.openingTime, close: editable.closingTime)
          guard editable.meal != nil || interval != nil else { return nil }
          return ServicePeriod(meal: editable.meal, interval: interval)
        }
        return .open(periods)
      }
    }
    let result = WeeklyHours(days: mapped)
    return result.hasAnyAssertion ? result : nil
  }

  @discardableResult
  public func save() async -> Bool {
    guard !hasInvalidPeriods else { return false }
    do {
      let schedule = scheduleToSave() ?? .unknown
      let now = dateNow
      let placeID = self.placeID
      try await database.write { db in try PlaceOperations.setHours(schedule, for: placeID, now: now, in: db) }
      errorMessage = nil
      return true
    } catch {
      errorMessage = error.localizedDescription
      return false
    }
  }
}

private extension OpenInterval {
  static func clockText(_ minute: Int) -> String {
    let wrapped = ((minute % (24 * 60)) + 24 * 60) % (24 * 60)
    return String(format: "%02d:%02d", wrapped / 60, wrapped % 60)
  }

  static func parse(open: String, close: String) -> OpenInterval? {
    guard let start = minute(open), let end = minute(close) else { return nil }
    return OpenInterval(open: start, close: end <= start ? end + 24 * 60 : end)
  }

  static func minute(_ value: String) -> Int? {
    let parts = value.split(separator: ":")
    guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
      (0...23).contains(hour), (0..<60).contains(minute)
    else { return nil }
    return hour * 60 + minute
  }
}
