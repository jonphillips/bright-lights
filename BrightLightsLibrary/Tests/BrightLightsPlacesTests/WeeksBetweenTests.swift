import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct WeeksBetweenTests {
  private var ny: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  private func date(_ month: Int, _ day: Int) -> Date {
    ny.date(from: DateComponents(year: 2027, month: month, day: day))!
  }

  private func stay(_ arrival: Date, _ departure: Date) -> Stay {
    Stay(id: UUID(), householdID: UUID(), arrivesOn: arrival, departure: .booked(departure))
  }

  private func trip(_ title: String, _ first: Date, _ last: Date, id: String? = nil) -> AwayTrips.AwayTrip {
    AwayTrips.AwayTrip(id: id ?? title, title: title, firstDay: first, lastDay: last)
  }

  @Test func gapsCoverTodayToFirstVisitAndBetweenVisits() {
    let stays = [stay(date(3, 5), date(3, 6)), stay(date(3, 12), date(3, 14))]
    let gaps = WeeksBetween.gaps(stays: stays, trips: [], today: date(3, 1), calendar: ny)
    #expect(gaps.map(\.totalDays) == [4, 5])
    #expect(gaps.map(\.homeDays) == [4, 5])
  }

  @Test func aGapDuringAVisitStartsAfterItsLastDay() {
    let gaps = WeeksBetween.gaps(stays: [stay(date(3, 2), date(3, 7)), stay(date(3, 12), date(3, 14))],
      trips: [], today: date(3, 5), calendar: ny)
    #expect(gaps.map(\.firstDay) == [date(3, 8)])
    #expect(gaps.map(\.lastDay) == [date(3, 11)])
  }

  @Test func backToBackVisitsHaveNoZeroDayGap() {
    let gaps = WeeksBetween.gaps(stays: [stay(date(3, 2), date(3, 4)), stay(date(3, 5), date(3, 7))],
      trips: [], today: date(3, 1), calendar: ny)
    #expect(gaps.count == 1)
    #expect(gaps[0].lastDay == date(3, 1))
  }

  @Test func weeksStartMondayAndClipThePartialEdges() {
    let gaps = WeeksBetween.gaps(stays: [stay(date(3, 15), date(3, 17))], trips: [],
      today: date(3, 3), calendar: ny)
    #expect(gaps[0].weeks.map(\.firstDay) == [date(3, 3), date(3, 8)])
    #expect(gaps[0].weeks[0].slots.count == 7)
    #expect(gaps[0].weeks[0].slots.prefix(2).allSatisfy { $0 == .outsideGap })
  }

  @Test func tripsAcrossWeeksAndTwoTripsOnOneDayMarkDaysAwayOnce() {
    let gap = WeeksBetween.gaps(stays: [stay(date(3, 16), date(3, 18))], trips: [
      trip("Imaginary Ski Trip", date(3, 5), date(3, 11)),
      trip("Invented Conference", date(3, 7), date(3, 7)),
    ], today: date(3, 1), calendar: ny)[0]
    #expect(gap.weeks[0].trips.map(\.title) == ["Imaginary Ski Trip", "Invented Conference"])
    #expect(gap.weeks[0].trips.map(\.dayCount) == [3, 1])
    #expect(gap.weeks[0].homeDays == 4)
    #expect(gap.weeks[1].trips.map(\.dayCount) == [4])
  }

  @Test func tripOverlappingAStayCountsOnlyItsGapDays() {
    let gap = WeeksBetween.gaps(stays: [stay(date(3, 5), date(3, 7)), stay(date(3, 12), date(3, 14))],
      trips: [trip("Invented Trip", date(3, 6), date(3, 9))], today: date(3, 1), calendar: ny)[1]
    #expect(gap.weeks.flatMap(\.trips).map(\.dayCount) == [2])
    #expect(gap.homeDays == 2)
  }

  @Test func aFullAwayWeekHasNoHomeDays() {
    let gap = WeeksBetween.gaps(stays: [stay(date(3, 8), date(3, 9))],
      trips: [trip("Imaginary Ski Trip", date(3, 1), date(3, 7))], today: date(3, 1), calendar: ny)[0]
    #expect(gap.weeks[0].homeDays == 0)
    #expect(gap.weeks[0].slots == Array(repeating: .away, count: 7))
  }

  @Test func marchClockChangeUsesNewYorkCalendarDays() {
    let gap = WeeksBetween.gaps(stays: [stay(date(3, 18), date(3, 20))], trips: [],
      today: date(3, 10), calendar: ny)[0]
    #expect(gap.totalDays == 8)
    #expect(gap.firstDay == date(3, 10) && gap.lastDay == date(3, 17))
    #expect(gap.weeks.reduce(0) { $0 + $1.homeDays } == 8)
  }

  @Test func newYearGapKeepsItsCivilDates() {
    let first = ny.date(from: DateComponents(year: 2027, month: 12, day: 29))!
    let stay = ny.date(from: DateComponents(year: 2028, month: 1, day: 3))!
    let gaps = WeeksBetween.gaps(stays: [Stay(id: UUID(), householdID: UUID(), arrivesOn: stay, departure: .booked(stay))],
      trips: [], today: first, calendar: ny)
    #expect(gaps[0].totalDays == 5)
    #expect(gaps[0].lastDay == ny.date(from: DateComponents(year: 2028, month: 1, day: 2)))
  }

  @Test func aWeekSaysHomeOrNamesItsTrip() {
    let weeks = WeeksBetween.gaps(stays: [stay(date(4, 6), date(4, 8))], trips: [
      trip("Imaginary Ski Trip", date(3, 11), date(3, 14)), trip("Invented Conference", date(3, 15), date(3, 21)),
      trip("Invented Overnight", date(3, 28), date(3, 29)),
    ], today: date(3, 1), calendar: ny)[0].weeks
    #expect(weeks.map { $0.dates(calendar: ny) }
      == ["Mar 1–7", "Mar 8–14", "Mar 15–21", "Mar 22–28", "Mar 29–Apr 4", "Apr 5"])
    #expect(weeks.map { $0.tripText(calendar: ny) } == [
      nil, "Imaginary Ski Trip, Thu–Sun", "Invented Conference", "Invented Overnight, Sun", "Invented Overnight, Mon", nil,
    ])
    #expect(weeks.map { $0.spoken(calendar: ny) } == [
      "March 1 to 7, home", "March 8 to 14, Imaginary Ski Trip, Thursday to Sunday, 3 days at home",
      "March 15 to 21, Invented Conference", "March 22 to 28, Invented Overnight, Sunday, 6 days at home",
      "March 29 to April 4, Invented Overnight, Monday, 6 days at home", "April 5, home",
    ])
  }
}
