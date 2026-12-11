import BrightLightsSchema
import Dependencies
import Foundation
import Observation
import OpeningHoursKit
import SQLiteData

public struct PlaceHoursRule: Identifiable, Equatable, Sendable {
  public enum Times: Equatable, Sendable {
    case off
    case unset(opens: Int?, closes: Int?)
    case set(OpenInterval)
  }

  public var id: UUID
  public var weekdays: Set<Weekday>
  public var meal: OpeningHoursKit.Meal?
  public fileprivate(set) var times: Times

  public init(id: UUID, weekdays: Set<Weekday> = [], meal: OpeningHoursKit.Meal? = nil, interval: OpenInterval? = nil) {
    self.id = id
    self.weekdays = weekdays
    self.meal = meal
    self.times = interval.map(Times.set) ?? .off
  }

  public var interval: OpenInterval? {
    guard case let .set(interval) = times else { return nil }
    return interval
  }

  public var timesEnabled: Bool {
    if case .off = times { return false }
    return true
  }

  public var period: ServicePeriod { ServicePeriod(meal: meal, interval: interval) }
  public var needsTimes: Bool {
    if case .unset = times { return true }
    return false
  }
}

public enum PlaceHoursRules {
  public static func make(from hours: WeeklyHours?, uuid: () -> UUID = UUID.init) -> [PlaceHoursRule] {
    let hours = hours ?? .unknown
    var groups: [(period: ServicePeriod, weekdays: Set<Weekday>)] = []
    for weekday in Weekday.allCases {
      guard case let .open(dayPeriods) = hours[weekday] else { continue }
      let periods = dayPeriods.isEmpty ? [ServicePeriod()] : dayPeriods
      var occurrences: [(period: ServicePeriod, count: Int)] = []
      for period in periods {
        let occurrenceIndex = occurrences.firstIndex(where: { $0.period == period })
        let occurrence = occurrenceIndex.map { occurrences[$0].count } ?? 0
        if let occurrenceIndex { occurrences[occurrenceIndex].count += 1 }
        else { occurrences.append((period, 1)) }
        let matchingGroups = groups.indices.filter { groups[$0].period == period }
        if matchingGroups.indices.contains(occurrence) {
          let index = matchingGroups[occurrence]
          groups[index].weekdays.insert(weekday)
        } else {
          groups.append((period, [weekday]))
        }
      }
    }
    return groups.map { group in
      PlaceHoursRule(id: uuid(), weekdays: group.weekdays, meal: group.period.meal, interval: group.period.interval)
    }.sorted(by: ruleOrder)
  }

  public static func makeHours(rules: [PlaceHoursRule], uncovered: [Weekday: PlaceHoursDayStatus]) -> WeeklyHours {
    let days = Weekday.allCases.map { weekday -> DayHours in
      let dayRules = rules.filter { $0.weekdays.contains(weekday) }
      let periods = dayRules.map(\.period).filter { $0.meal != nil || $0.interval != nil }.sorted(by: periodOrder)
      if !periods.isEmpty { return .open(periods) }
      if !dayRules.isEmpty { return .open([]) }
      return uncovered[weekday] == .closed ? .closed : .unknown
    }
    return WeeklyHours(days: days)
  }

  private static func ruleOrder(_ lhs: PlaceHoursRule, _ rhs: PlaceHoursRule) -> Bool {
    let leftDay = lhs.weekdays.map(\.rawValue).min() ?? Int.max
    let rightDay = rhs.weekdays.map(\.rawValue).min() ?? Int.max
    if leftDay != rightDay { return leftDay < rightDay }
    return intervalOrder(lhs.interval, rhs.interval)
  }

  private static func periodOrder(_ lhs: ServicePeriod, _ rhs: ServicePeriod) -> Bool {
    intervalOrder(lhs.interval, rhs.interval)
  }

  private static func intervalOrder(_ lhs: OpenInterval?, _ rhs: OpenInterval?) -> Bool {
    switch (lhs, rhs) {
    case let (left?, right?): left.open < right.open
    case (_?, nil): true
    case (nil, _?): false
    case (nil, nil): false
    }
  }
}

public enum PlaceHoursDayStatus: String, CaseIterable, Equatable, Identifiable, Sendable {
  case closed
  case unknown
  public var id: String { rawValue }
  public var title: String { rawValue.capitalized }
}

@MainActor
@Observable
public final class PlaceHoursEditorModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.date) private var date
  @ObservationIgnored @Dependency(\.uuid) private var uuid

  public private(set) var errorMessage: String?
  public var rules: [PlaceHoursRule]
  public private(set) var uncoveredDays: [Weekday: PlaceHoursDayStatus]
  private let originalUncoveredDays: [Weekday: PlaceHoursDayStatus]
  private let placeID: UUID

  public var saveDisabledReason: String? {
    if rules.contains(where: \.weekdays.isEmpty) { return "Choose at least one day for each rule." }
    if rules.contains(where: \.needsTimes) { return "Set both Opens and Closes, or turn Times off." }
    return nil
  }

  public var canSave: Bool { saveDisabledReason == nil }

  public init(placeID: UUID, hours: WeeklyHours?) {
    @Dependency(\.uuid) var uuid
    self.placeID = placeID
    rules = PlaceHoursRules.make(from: hours) { uuid() }
    let schedule = hours ?? .unknown
    let originalUncoveredDays = Dictionary(uniqueKeysWithValues: Weekday.allCases.compactMap { weekday in
      guard case .open = schedule[weekday] else {
        let status: PlaceHoursDayStatus = schedule[weekday].isClosed ? .closed : .unknown
        return (weekday, status)
      }
      return nil
    })
    self.originalUncoveredDays = originalUncoveredDays
    uncoveredDays = originalUncoveredDays
  }

  public func setDay(_ weekday: Weekday, in ruleID: UUID, isSelected: Bool) {
    guard let index = rules.firstIndex(where: { $0.id == ruleID }) else { return }
    if isSelected {
      rules[index].weekdays.insert(weekday)
      uncoveredDays.removeValue(forKey: weekday)
    } else {
      rules[index].weekdays.remove(weekday)
      if !rules.contains(where: { $0.weekdays.contains(weekday) }) {
        uncoveredDays[weekday] = originalUncoveredDays[weekday] ?? .unknown
      }
    }
  }

  public func setUncoveredStatus(_ status: PlaceHoursDayStatus, for weekday: Weekday) {
    guard !rules.contains(where: { $0.weekdays.contains(weekday) }) else { return }
    uncoveredDays[weekday] = status
  }

  public func addRule() { rules.append(PlaceHoursRule(id: uuid())) }

  public func duplicateRule(_ id: UUID) {
    guard let rule = rules.first(where: { $0.id == id }) else { return }
    var duplicate = rule
    duplicate.id = uuid()
    duplicate.weekdays = []
    rules.append(duplicate)
  }

  public func removeRule(_ id: UUID) {
    guard let rule = rules.first(where: { $0.id == id }) else { return }
    rules.removeAll { $0.id == id }
    for weekday in rule.weekdays where !rules.contains(where: { $0.weekdays.contains(weekday) }) {
      uncoveredDays[weekday] = originalUncoveredDays[weekday] ?? .unknown
    }
  }

  public func setMeal(_ meal: OpeningHoursKit.Meal?, for ruleID: UUID) {
    guard let index = rules.firstIndex(where: { $0.id == ruleID }) else { return }
    rules[index].meal = meal
    if case .unset(opens: nil, closes: nil) = rules[index].times, let meal {
      rules[index].times = .set(meal.window)
    }
  }

  public func setHasTimes(_ hasTimes: Bool, for ruleID: UUID) {
    guard let index = rules.firstIndex(where: { $0.id == ruleID }) else { return }
    if hasTimes {
      if case .off = rules[index].times {
        rules[index].times = rules[index].meal.map { .set($0.window) } ?? .unset(opens: nil, closes: nil)
      }
    } else {
      rules[index].times = .off
    }
  }

  public func setTime(_ date: Date, isOpening: Bool, for ruleID: UUID, calendar: Calendar = .current) {
    let components = calendar.dateComponents([.hour, .minute], from: date)
    // The brief specifies quarter-hour clock choices.
    let minute = ((components.minute ?? 0) / 15) * 15
    let clock = (components.hour ?? 0) * 60 + minute
    setTime(clock, isOpening: isOpening, for: ruleID)
  }

  public func setTimeToNextQuarterHour(isOpening: Bool, for ruleID: UUID, calendar: Calendar = .current) {
    let components = calendar.dateComponents([.hour, .minute], from: date())
    let nowMinute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
    let nextMinute = ((nowMinute / 15) + 1) * 15
    setTime(nextMinute % (24 * 60), isOpening: isOpening, for: ruleID)
  }

  public func timeDate(for rule: PlaceHoursRule, isOpening: Bool, calendar: Calendar = .current) -> Date? {
    let minute: Int?
    switch rule.times {
    case .off:
      minute = nil
    case let .unset(opens, closes):
      minute = isOpening ? opens : closes
    case let .set(interval):
      minute = isOpening ? interval.open : interval.close
    }
    guard let minute else { return nil }
    var components = calendar.dateComponents([.year, .month, .day], from: date())
    components.hour = (minute % (24 * 60)) / 60
    components.minute = minute % 60
    return calendar.date(from: components)
  }

  private func setTime(_ clock: Int, isOpening: Bool, for ruleID: UUID) {
    guard let index = rules.firstIndex(where: { $0.id == ruleID }) else { return }
    let minutes: (Int?, Int?)
    switch rules[index].times {
    case .off:
      return
    case let .unset(opens, closes):
      minutes = (opens, closes)
    case let .set(interval):
      minutes = (Self.clockMinute(interval.open), Self.clockMinute(interval.close))
    }
    let opens = isOpening ? clock : minutes.0
    let closes = isOpening ? minutes.1 : clock
    if let opens, let closes {
      rules[index].times = .set(OpenInterval(open: opens, close: closes <= opens ? closes + 24 * 60 : closes))
    } else {
      rules[index].times = .unset(opens: opens, closes: closes)
    }
  }

  private static func clockMinute(_ minute: Int) -> Int {
    ((minute % (24 * 60)) + 24 * 60) % (24 * 60)
  }

  /// Names the first other rule this one overlaps in time, on the first day the two share.
  public func overlapsCaption(for rule: PlaceHoursRule) -> String? {
    guard let interval = rule.interval else { return nil }
    for other in rules where other.id != rule.id {
      guard let otherInterval = other.interval, interval.overlaps(otherInterval),
        let day = Weekday.allCases.first(where: { rule.weekdays.contains($0) && other.weekdays.contains($0) })
      else { continue }
      return "Overlaps \(other.meal?.label ?? "other hours") on \(day.shortLabel)."
    }
    return nil
  }

  public func clearError() { errorMessage = nil }

  public func scheduleToSave() -> WeeklyHours? {
    let result = PlaceHoursRules.makeHours(rules: rules, uncovered: uncoveredDays)
    return result.hasAnyAssertion ? result : nil
  }

  @discardableResult
  public func save() async -> Bool {
    guard canSave else { return false }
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
