import BrightLightsSchema
import Dependencies
import Foundation
import Observation
import OpeningHoursKit
import SQLiteData

public struct PlaceHoursRule: Identifiable, Equatable, Sendable {
  public var id: UUID
  public var weekdays: Set<Weekday>
  public var meal: OpeningHoursKit.Meal?
  public var interval: OpenInterval?
  public var timesEnabled: Bool
  public var openingMinute: Int?
  public var closingMinute: Int?

  public init(id: UUID, weekdays: Set<Weekday> = [], meal: OpeningHoursKit.Meal? = nil, interval: OpenInterval? = nil) {
    self.id = id
    self.weekdays = weekdays
    self.meal = meal
    self.interval = interval
    self.timesEnabled = interval != nil
    self.openingMinute = interval.map { Self.clockMinute($0.open) }
    self.closingMinute = interval.map { Self.clockMinute($0.close) }
  }

  public var period: ServicePeriod { ServicePeriod(meal: meal, interval: interval) }
  public var needsTimes: Bool { timesEnabled && (openingMinute == nil || closingMinute == nil) }

  private static func clockMinute(_ minute: Int) -> Int {
    ((minute % (24 * 60)) + 24 * 60) % (24 * 60)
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
  @ObservationIgnored @Dependency(\.uuid) private var uuid

  public private(set) var errorMessage: String?
  public var rules: [PlaceHoursRule]
  public private(set) var uncoveredDays: [Weekday: PlaceHoursDayStatus]
  private let originalUncoveredDays: [Weekday: PlaceHoursDayStatus]
  private let placeID: UUID

  public var saveDisabledReason: String? {
    if rules.contains(where: \.weekdays.isEmpty) { return "Choose at least one day for each rule." }
    if rules.contains(where: \.needsTimes) { return "Choose a meal or turn Times on for each rule." }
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
    rules.append(PlaceHoursRule(id: uuid(), meal: rule.meal, interval: rule.interval))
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
    if rules[index].timesEnabled, rules[index].openingMinute == nil, rules[index].closingMinute == nil, let meal {
      setInterval(meal.window, on: &rules[index])
    }
  }

  public func setHasTimes(_ hasTimes: Bool, for ruleID: UUID) {
    guard let index = rules.firstIndex(where: { $0.id == ruleID }) else { return }
    if hasTimes {
      rules[index].timesEnabled = true
      if let meal = rules[index].meal { setInterval(meal.window, on: &rules[index]) }
    } else {
      rules[index].timesEnabled = false
      rules[index].interval = nil
      rules[index].openingMinute = nil
      rules[index].closingMinute = nil
    }
  }

  public func setTime(_ date: Date, isOpening: Bool, for ruleID: UUID, calendar: Calendar = .current) {
    guard let index = rules.firstIndex(where: { $0.id == ruleID }) else { return }
    let components = calendar.dateComponents([.hour, .minute], from: date)
    // The brief specifies quarter-hour clock choices.
    let minute = ((components.minute ?? 0) / 15) * 15
    let clock = (components.hour ?? 0) * 60 + minute
    if isOpening { rules[index].openingMinute = clock } else { rules[index].closingMinute = clock }
    if let opening = rules[index].openingMinute, let closing = rules[index].closingMinute {
      rules[index].interval = OpenInterval(open: opening, close: closing <= opening ? closing + 24 * 60 : closing)
    }
  }

  public func timeDate(for rule: PlaceHoursRule, isOpening: Bool, calendar: Calendar = .current) -> Date {
    let minute = isOpening ? rule.openingMinute : rule.closingMinute
    let time = minute ?? calendar.component(.hour, from: dateNow) * 60
      + (calendar.component(.minute, from: dateNow) / 15) * 15
    var components = calendar.dateComponents([.year, .month, .day], from: dateNow)
    components.hour = (time % (24 * 60)) / 60
    components.minute = time % 60
    return calendar.date(from: components) ?? dateNow
  }

  private func setInterval(_ interval: OpenInterval, on rule: inout PlaceHoursRule) {
    rule.interval = interval
    rule.openingMinute = ((interval.open % (24 * 60)) + 24 * 60) % (24 * 60)
    rule.closingMinute = ((interval.close % (24 * 60)) + 24 * 60) % (24 * 60)
  }

  public func overlapsCaption(for rule: PlaceHoursRule) -> String? {
    guard let interval = rule.interval else { return nil }
    let overlaps = rules.filter { other in
      guard other.id != rule.id, let otherInterval = other.interval,
        !rule.weekdays.isDisjoint(with: other.weekdays), interval.overlaps(otherInterval)
      else { return false }
      return true
    }
    guard !overlaps.isEmpty else { return nil }
    let label = overlaps.compactMap(\.meal?.label).first ?? "another rule"
    let day = rule.weekdays.sorted { $0.rawValue < $1.rawValue }.first?.shortLabel ?? "day"
    return "Overlaps \(label) on \(day)."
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
