import BrightLightsPlaces
import Foundation
import Testing

@Suite struct TripTextTests {
  private func date(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))!
  }

  @Test func timesDropEmptyMinutes() {
    #expect(TripText.time(date(3, 1, 19)) == "7 PM")
    #expect(TripText.time(date(3, 1, 12, 30)) == "12:30 PM")
    #expect(TripText.time(date(3, 1, 10)) == "10 AM")
  }

  @Test func dayHeadingsNameTheMonthOnlyOnTheFirstDayAndTheFirst() {
    #expect(TripText.dayHeading(date(3, 8), isFirst: false, isToday: false) == "Monday 8")
    #expect(TripText.dayHeading(date(3, 8), isFirst: true, isToday: false) == "Monday, Mar 8")
    #expect(TripText.dayHeading(date(3, 1), isFirst: false, isToday: false) == "Monday, Mar 1")
    #expect(TripText.dayHeading(date(3, 8), isFirst: false, isToday: true) == "Today · Monday 8")
  }

  @Test func aSoldOutPrefixComesOffTheTitle() {
    #expect(TripText.soldOut("SOLD OUT - Invented Choir")
      == TripText.SoldOutTitle(title: "Invented Choir", isSoldOut: true))
    #expect(TripText.soldOut("Sold Out: Invented Choir")
      == TripText.SoldOutTitle(title: "Invented Choir", isSoldOut: true))
    for title in ["The Night We Sold Out the Invented Hall", "Sold Out Of Invented Time", "SOLD OUT - "] {
      #expect(TripText.soldOut(title) == TripText.SoldOutTitle(title: title, isSoldOut: false))
    }
  }

  @Test func aLocationGivesItsFirstLineOnly() {
    #expect(TripText.firstLine("Pretend Hall\n12 Imaginary Lane, Brooklyn") == "Pretend Hall")
    #expect(TripText.firstLine("Pretend Hall, Studio B\n12 Imaginary Lane") == "Pretend Hall, Studio B")
    #expect(TripText.firstLine("12 Imaginary Lane, Brooklyn, NY") == "12 Imaginary Lane")
    #expect(TripText.firstLine("") == nil)
    #expect(TripText.firstLine(nil) == nil)
  }
}
