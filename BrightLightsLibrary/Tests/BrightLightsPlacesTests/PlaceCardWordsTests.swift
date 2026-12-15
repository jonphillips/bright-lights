import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct PlaceCardWordsTests {
  private let householdID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

  @Test func standingWordsCoverEveryStanding() {
    let cases: [(PlaceStanding, String)] = [
      (.toTry(.high), "High priority"), (.toTry(.normal), "To try"), (.toTry(.someday), "Someday"),
      (.tried(.ourPlace), "Our place"), (.tried(.wouldReturn), "Would return"), (.tried(nil), "Tried"),
      (.tried(.onceWasEnough), "Once was enough"), (.notForUs, "Not for us")
    ]

    for (standing, expected) in cases {
      #expect(PlaceCardWords.standing(standing) == expected)
    }
  }

  @Test func seasonWordsCoverEveryStateWithNewYorkDates() {
    let today = fixedDate("2026-12-03")
    let cases: [(PlaceWhen, String?)] = [
      (.always, nil),
      (.once(from: fixedDate("2026-12-01"), to: fixedDate("2026-12-05")), "Ends Dec 5"),
      (.once(from: fixedDate("2026-12-10"), to: fixedDate("2026-12-12")), "Next on Dec 10"),
      (.once(from: fixedDate("2026-11-01"), to: fixedDate("2026-11-02")), "Ended Nov 2")
    ]

    for (when, expected) in cases {
      #expect(PlaceCardWords.season(PlaceSeason.resolve(when, today: today), today: today) == expected)
    }
  }

  @Test func yearlySeasonEndingWithinDeadlineWindowAppearsOnCard() {
    let today = fixedDate("2026-12-05")
    let park = makePlace(when: .yearly(from: MonthDay(month: 11, day: 20), to: MonthDay(month: 1, day: 5)))
    let later = makePlace(when: .yearly(from: MonthDay(month: 11, day: 20), to: MonthDay(month: 4, day: 5)))
    #expect(PlaceCardWords.season(PlaceSeason.resolve(park.when, today: today), today: today) == "Ends Jan 5")
    #expect(PlaceCardWords.season(PlaceSeason.resolve(later.when, today: today), today: today) == nil)
  }

  private func makePlace(when: PlaceWhen) -> Place {
    Place(id: UUID(), householdID: householdID, name: "Sample place", latitude: 40.7, longitude: -73.9,
      kind: .food, meals: Meals(), when: when)
  }

  private func fixedDate(_ value: String) -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "America/New_York")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: value)!
  }
}
