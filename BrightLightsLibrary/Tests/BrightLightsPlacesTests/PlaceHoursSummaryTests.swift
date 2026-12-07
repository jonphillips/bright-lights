import BrightLightsSchema
import BrightLightsPlaces
import DependenciesTestSupport
import Foundation
import OpeningHoursKit
import Testing

@Suite struct PlaceHoursSummaryTests {
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    calendar.firstWeekday = 1
    return calendar
  }

  private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day))!
  }

  private func placeHours(_ days: [DayHours]) -> PlaceHours {
    PlaceHours(hours: WeeklyHours(days: days), source: .hand, readAt: date(2026, 12, 6))
  }

  @Test func noHoursAndAllUnknownHaveNoSummary() {
    #expect(PlaceHoursSummary.make(nil, today: date(2026, 12, 7), calendar: calendar) == nil)
    #expect(PlaceHoursSummary.make(placeHours(Array(repeating: .unknown, count: 7)),
      today: date(2026, 12, 7), calendar: calendar) == nil)
  }

  @Test func openTodayShowsPeriodsAndOpenWithoutTimes() {
    var days = Array(repeating: DayHours.unknown, count: 7)
    days[Weekday.monday.rawValue] = .open([ServicePeriod(meal: .dinner,
      interval: OpenInterval(open: 1050, close: 1350))])
    #expect(PlaceHoursSummary.make(placeHours(days), today: date(2026, 12, 7), calendar: calendar)
      == "Open today Dinner 17:30–22:30")
    days[Weekday.monday.rawValue] = .open([])
    #expect(PlaceHoursSummary.make(placeHours(days), today: date(2026, 12, 7), calendar: calendar)
      == "Open today")
  }

  @Test func closedAndUnknownTodayRemainDistinct() {
    var days = Array(repeating: DayHours.unknown, count: 7)
    days[Weekday.monday.rawValue] = .closed
    #expect(PlaceHoursSummary.make(placeHours(days), today: date(2026, 12, 7), calendar: calendar)
      == "Closed today · Closed Mon")
    days[Weekday.monday.rawValue] = .unknown
    days[Weekday.tuesday.rawValue] = .closed
    #expect(PlaceHoursSummary.make(placeHours(days), today: date(2026, 12, 7), calendar: calendar)
      == "Hours unknown today · Closed Tue")
  }

  @Test func closedDaysAreAlwaysListedMondayFirstEvenWithSundayFirstCalendar() {
    var days = Array(repeating: DayHours.unknown, count: 7)
    days[Weekday.sunday.rawValue] = .closed
    days[Weekday.tuesday.rawValue] = .closed
    #expect(PlaceHoursSummary.make(placeHours(days), today: date(2026, 12, 6), calendar: calendar)
      == "Closed today · Closed Tue, Sun")
  }

  @Test(.dependencies { $0.uuid = .incrementing }) @MainActor
  func editorChangesDayPeriodsAndLeavesAllUnknownUnstored() {
    let model = PlaceHoursEditorModel(placeID: UUID(), hours: nil)
    model.setStatus(.closed, for: .monday)
    #expect(model.status(for: .monday) == .closed)
    model.addPeriod(to: .tuesday)
    let periodID = model.days[Weekday.tuesday.rawValue].periods[0].id
    #expect(model.status(for: .tuesday) == .open)
    model.removePeriod(periodID, from: .tuesday)
    #expect(model.days[Weekday.tuesday.rawValue].periods.isEmpty)

    let empty = PlaceHoursEditorModel(placeID: UUID(), hours: nil)
    #expect(empty.scheduleToSave() == nil)
  }
}
