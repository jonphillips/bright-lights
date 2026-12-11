import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import OpeningHoursKit
import Testing

@Suite struct PlaceHoursRulesTests {
  @Test func roundTripsGroupedMealHoursPastMidnightMealOnlyAndUnknownDays() {
    var hours = WeeklyHours.unknown
    let lunch = ServicePeriod(meal: .lunch, interval: OpenInterval(open: 11 * 60, close: 15 * 60))
    let dinner = ServicePeriod(meal: .dinner, interval: OpenInterval(open: 17 * 60 + 30, close: 22 * 60))
    let brunch = ServicePeriod(meal: .breakfast, interval: OpenInterval(open: 10 * 60, close: 14 * 60))
    for day in [Weekday.monday, .tuesday, .wednesday, .thursday, .friday] { hours[day] = .open([dinner, lunch]) }
    hours[.saturday] = .open([brunch])
    hours[.sunday] = .open([ServicePeriod(meal: .dinner)])
    let rules = PlaceHoursRules.make(from: hours)
    let uncovered: [Weekday: PlaceHoursDayStatus] = [:]
    #expect(normalized(PlaceHoursRules.makeHours(rules: rules, uncovered: uncovered)) == normalized(hours))
    #expect(rules.count == 4)
  }

  @Test func roundTripsClosedUnknownAndOpenWithoutDetails() {
    var hours = WeeklyHours.unknown
    hours[.monday] = .closed
    hours[.tuesday] = .open([])
    hours[.wednesday] = .open([ServicePeriod(interval: OpenInterval(open: 22 * 60, close: 26 * 60))])
    let rules = PlaceHoursRules.make(from: hours)
    let uncovered: [Weekday: PlaceHoursDayStatus] = [.monday: .closed, .thursday: .unknown,
      .friday: .unknown, .saturday: .unknown, .sunday: .unknown]
    #expect(normalized(PlaceHoursRules.makeHours(rules: rules, uncovered: uncovered)) == normalized(hours))
  }

  @Test func roundTripsRepeatedIdenticalPeriods() {
    var hours = WeeklyHours.unknown
    let period = ServicePeriod(meal: .dinner, interval: OpenInterval(open: 17 * 60, close: 22 * 60))
    hours[.monday] = .open([period, period])
    hours[.tuesday] = .open([period])
    let rules = PlaceHoursRules.make(from: hours)
    #expect(rules.count == 2)
    let uncovered: [Weekday: PlaceHoursDayStatus] = Dictionary(uniqueKeysWithValues:
      Weekday.allCases.filter { $0 != .monday && $0 != .tuesday }.map { ($0, .unknown) })
    #expect(normalized(PlaceHoursRules.makeHours(rules: rules, uncovered: uncovered)) == normalized(hours))
  }

  @Test func generatedSchedulesRoundTripAfterPeriodSorting() {
    let periods = [
      ServicePeriod(meal: .lunch, interval: OpenInterval(open: 11 * 60, close: 15 * 60)),
      ServicePeriod(meal: .dinner, interval: OpenInterval(open: 17 * 60, close: 22 * 60)),
      ServicePeriod(meal: .lateNight, interval: OpenInterval(open: 22 * 60, close: 26 * 60)),
      ServicePeriod(meal: .dinner),
      ServicePeriod(interval: OpenInterval(open: 9 * 60, close: 17 * 60)),
    ]
    for first in Weekday.allCases {
      for second in Weekday.allCases {
        var hours = WeeklyHours.unknown
        hours[first] = .open([periods[first.rawValue % periods.count], periods[(first.rawValue + 1) % periods.count]])
        hours[second] = second == first ? .closed : .open([periods[second.rawValue % periods.count]])
        let uncovered = Dictionary(uniqueKeysWithValues: Weekday.allCases.compactMap { day -> (Weekday, PlaceHoursDayStatus)? in
          guard case .open = hours[day] else { return (day, hours[day].isClosed ? .closed : .unknown) }
          return nil
        })
        let result = PlaceHoursRules.makeHours(rules: PlaceHoursRules.make(from: hours), uncovered: uncovered)
        #expect(normalized(result) == normalized(hours))
      }
    }
  }

  private func normalized(_ hours: WeeklyHours) -> WeeklyHours {
    WeeklyHours(days: hours.days.map { day in
      guard case let .open(periods) = day else { return day }
      return .open(periods.sorted { left, right in
        switch (left.interval, right.interval) {
        case let (lhs?, rhs?): lhs.open < rhs.open
        case (_?, nil): true
        case (nil, _?): false
        case (nil, nil): false
        }
      })
    })
  }
}
