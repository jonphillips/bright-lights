import BrightLightsSchema
import CustomDump
import Foundation
import Testing

@Suite
struct StayWindowsTests {
  private var ny: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  private func date(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    ny.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))!
  }

  private func stay(_ arrival: Date, _ departure: StayDeparture) -> Stay {
    Stay(id: UUID(), householdID: UUID(), arrivesOn: arrival, departure: departure)
  }

  @Test func titlesDescribeDeparture() {
    let sameMonth = stay(date(1, 8), .booked(date(1, 15)))
    let acrossMonths = stay(date(1, 29), .booked(date(2, 3)))
    let tentative = stay(date(3, 12), .tentative(date(3, 19)))
    let open = stay(date(3, 12), .open)
    expectNoDifference(
      [sameMonth, acrossMonths, tentative, open].map { StayWindows.title($0, calendar: ny) },
      ["Jan 8–15", "Jan 29–Feb 3", "Mar 12–19?", "Mar 12 →"]
    )
  }

  @Test func rangeTitlesHandleOneDayAndMonthChanges() {
    expectNoDifference(StayWindows.rangeTitle(first: date(1, 12), last: date(1, 15), calendar: ny), "Jan 12–15")
    expectNoDifference(StayWindows.rangeTitle(first: date(1, 29), last: date(2, 3), calendar: ny), "Jan 29–Feb 3")
    expectNoDifference(StayWindows.rangeTitle(first: date(1, 12), last: date(1, 12), calendar: ny), "Jan 12")
  }

  @Test func placementUsesInclusiveNewYorkDays() {
    var otherCalendar = ny
    otherCalendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let first = stay(date(3, 12), .open)
    let second = stay(date(4, 3), .booked(date(4, 6)))
    let stays = [second, first]
    func placement(_ day: Date) -> StayPlacement {
      StayWindows.placement(of: day, in: stays, calendar: otherCalendar)
    }
    expectNoDifference(StayWindows.lastDay(of: first, calendar: otherCalendar), date(3, 19))
    expectNoDifference(placement(date(3, 12)), .inStay(first))
    expectNoDifference(placement(date(3, 19)), .inStay(first))
    expectNoDifference(placement(date(3, 20)), .away)
    expectNoDifference(placement(date(3, 19, 23, 30)), .inStay(first))
    var utc = ny
    utc.timeZone = TimeZone(identifier: "UTC")!
    // 11:30 PM in New York is already Mar 20 in UTC; the stay's last day still holds it.
    expectNoDifference(StayWindows.placement(of: date(3, 19, 23, 30), in: stays, calendar: utc), .inStay(first))
    expectNoDifference(placement(date(3, 25)), .away)
    expectNoDifference(placement(date(4, 7)), .unplanned)
    expectNoDifference(StayWindows.placement(of: date(3, 12), in: [], calendar: ny), .unplanned)
  }

  @Test func overlappingStaysPreferEarlierArrival() {
    let earlier = stay(date(3, 8), .booked(date(3, 14)))
    let later = stay(date(3, 10), .booked(date(3, 15)))
    expectNoDifference(StayWindows.placement(of: date(3, 12), in: [later, earlier], calendar: ny), .inStay(earlier))
  }

  @Test func ribbonLimitsUpcomingStaysAndHorizon() {
    let now = date(1, 8, 12)
    let current = stay(date(1, 8), .booked(date(1, 15)))
    let next = stay(date(2, 5), .booked(date(2, 12)))
    let third = stay(date(3, 12), .tentative(date(3, 19)))
    let fourth = stay(date(4, 10), .open)
    let fifth = stay(date(5, 1), .open)
    let outside = stay(ny.date(byAdding: .day, value: 121, to: ny.startOfDay(for: now))!, .open)
    let ribbon = StayWindows.ribbon(stays: [outside, fifth, fourth, third, next, current], now: now, calendar: ny)
    expectNoDifference(ribbon.current, current)
    expectNoDifference(ribbon.upcoming, [next, third, fourth])
    let horizon = stay(ny.date(byAdding: .day, value: 120, to: ny.startOfDay(for: now))!, .open)
    expectNoDifference(StayWindows.ribbon(stays: [outside, horizon], now: now, calendar: ny).upcoming, [horizon])
    expectNoDifference(StayWindows.ribbon(stays: [], now: now, calendar: ny).upcoming, [])
    #expect(StayWindows.ribbon(stays: [], now: now, calendar: ny).current == nil)
  }

  @Test func whatsOnUsesTheSameStayTitles() {
    let stays = [
      stay(date(1, 29), .tentative(date(2, 3))),
      stay(date(3, 12), .open)
    ]
    let upcoming = ComingUpStay.upcoming(stays: stays, listings: [], sources: [], reactions: [], now: date(1, 25), calendar: ny)
    expectNoDifference(upcoming.map { StayWindows.title($0.stay, calendar: ny) }, ["Jan 29–Feb 3?", "Mar 12 →"])
  }
}
