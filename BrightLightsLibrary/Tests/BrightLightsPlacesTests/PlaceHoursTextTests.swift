import BrightLightsPlaces
import Foundation
import OpeningHoursKit
import Testing

@Suite struct PlaceHoursTextTests {
  @Test func formats12HourTimesAndWrapsPastMidnight() {
    let locale = Locale(identifier: "en_US")
    let calendar = gmtCalendar
    #expect(clean(PlaceHoursText.display(OpenInterval(open: 17 * 60 + 30, close: 22 * 60), locale: locale, calendar: calendar)) == "5:30–10 PM")
    #expect(clean(PlaceHoursText.display(OpenInterval(open: 11 * 60, close: 12 * 60), locale: locale, calendar: calendar)) == "11 AM–12 PM")
    #expect(clean(PlaceHoursText.display(OpenInterval(open: 22 * 60, close: 26 * 60), locale: locale, calendar: calendar)) == "10 PM–2 AM")
  }

  @Test func formats24HourTimesAndDropsZeroMinutes() {
    let locale = Locale(identifier: "en_GB")
    let calendar = gmtCalendar
    #expect(clean(PlaceHoursText.display(OpenInterval(open: 17 * 60, close: 22 * 60), locale: locale, calendar: calendar)) == "17–22")
    #expect(clean(PlaceHoursText.display(OpenInterval(open: 11 * 60 + 30, close: 14 * 60), locale: locale, calendar: calendar)) == "11:30–14")
    #expect(clean(PlaceHoursText.display(OpenInterval(open: 22 * 60, close: 26 * 60), locale: locale, calendar: calendar)) == "22–02")
  }

  private var gmtCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
  }

  private func clean(_ value: String) -> String {
    value.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
  }
}
