import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct PlaceCardContentTests {
  private let householdID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

  @Test func listContextComesFirstThenOtherCurrentEntriesInListOrder() {
    let place = makePlace()
    let first = makeList("First", createdAt: 1)
    let second = makeList("Second", createdAt: 2)
    let context = makeEntry(list: second, place: place, rank: 4, name: "Listed name", details: "Cuisine", blurb: "Whole commentary.")
    let other = makeEntry(list: first, place: place, rank: 2, name: "Other name", blurb: "Other blurb")
    let formerList = makeList("Former", createdAt: 0)
    let former = makeEntry(list: formerList, place: place, rank: 1, name: "Former", leftOn: .now)

    let content = PlaceCardContent(place: place,
      entries: [PlaceCardListEntry(entry: context, list: second), PlaceCardListEntry(entry: former, list: formerList),
        PlaceCardListEntry(entry: other, list: first)], listContext: second.id, today: fixedDate("2026-12-03"))

    #expect(content.contextEntry?.rank == 4)
    #expect(content.contextEntry?.name == "Listed name")
    #expect(content.contextEntry?.details == "Cuisine")
    #expect(content.contextEntry?.blurb == "Whole commentary.")
    #expect(content.otherEntries.map(\.badge) == ["First · #2"])
    #expect(content.otherEntries.map(\.blurb) == ["Other blurb"])
  }

  @Test func blankBlurbLeavesOnlyBadgeAndStandingWordsMatchGroups() {
    let place = makePlace(standing: .toTry(.high))
    let list = makeList("Places", createdAt: 1)
    let entry = makeEntry(list: list, place: place, rank: nil, name: place.name, blurb: " \n ")
    let content = PlaceCardContent(place: place, entries: [PlaceCardListEntry(entry: entry, list: list)],
      today: fixedDate("2026-12-03"))

    #expect(content.otherEntries.first?.badge == "Places")
    #expect(content.otherEntries.first?.blurb == nil)
    #expect(content.standing == "High priority")
  }

  @Test func crowdEntryShowsItsDishLineOutsideItsListAndPublishedDetailsStayInContext() {
    let place = makePlace()
    let crowd = makeList("Crowd", createdAt: 1)
    let published = makeList("Published", createdAt: 2)
    var crowdEntry = makeEntry(list: crowd, place: place, rank: nil, name: place.name, details: "Invented dish 6+")
    crowdEntry.mentions = 6
    let publishedEntry = makeEntry(list: published, place: place, rank: 3, name: place.name, details: "Cuisine")
    let content = PlaceCardContent(place: place, entries: [PlaceCardListEntry(entry: crowdEntry, list: crowd),
      PlaceCardListEntry(entry: publishedEntry, list: published)], today: fixedDate("2026-12-03"))

    #expect(content.otherEntries.map(\.details) == ["Invented dish 6+", nil])
  }

  @Test func standingWordsCoverEveryStanding() {
    let cases: [(PlaceStanding, String)] = [
      (.toTry(.high), "High priority"), (.toTry(.normal), "To try"), (.toTry(.someday), "Someday"),
      (.tried(.ourPlace), "Our place"), (.tried(.wouldReturn), "Would return"), (.tried(nil), "Tried"),
      (.tried(.onceWasEnough), "Once was enough"), (.notForUs, "Not for us")
    ]

    for (standing, expected) in cases {
      let content = PlaceCardContent(place: makePlace(standing: standing), entries: [], today: fixedDate("2026-12-03"))
      #expect(content.standing == expected)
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
      let content = PlaceCardContent(place: makePlace(when: when), entries: [], today: today)
      #expect(content.season == expected)
    }
  }

  @Test func yearlySeasonEndingWithinDeadlineWindowAppearsOnCard() {
    let today = fixedDate("2026-12-05")
    let park = makePlace(when: .yearly(from: MonthDay(month: 11, day: 20), to: MonthDay(month: 1, day: 5)))
    let later = makePlace(when: .yearly(from: MonthDay(month: 11, day: 20), to: MonthDay(month: 4, day: 5)))
    #expect(PlaceCardWords.season(PlaceSeason.resolve(park.when, today: today), today: today) == "Ends Jan 5")
    #expect(PlaceCardWords.season(PlaceSeason.resolve(later.when, today: today), today: today) == nil)
  }

  private func makePlace(standing: PlaceStanding = .toTry(.normal), when: PlaceWhen = .always) -> Place {
    Place(id: UUID(), householdID: householdID, name: "Sample place", latitude: 40.7, longitude: -73.9,
      kind: .food, meals: Meals(), standing: standing, when: when)
  }

  private func makeList(_ title: String, createdAt: TimeInterval) -> PlaceList {
    let date = Date(timeIntervalSince1970: createdAt)
    return PlaceList(id: UUID(), householdID: householdID, title: title, pageURL: "https://example.com/\(title)",
      importedAt: date, createdAt: date, updatedAt: date)
  }

  private func makeEntry(list: PlaceList, place: Place, rank: Int?, name: String,
    details: String? = nil, blurb: String? = nil, leftOn: Date? = nil) -> PlaceListEntry {
    PlaceListEntry(id: UUID(), listID: list.id, placeID: place.id, rank: rank, nameAsListed: name,
      detailsAsListed: details, blurb: blurb, firstSeenOn: .now, leftOn: leftOn, createdAt: .now, updatedAt: .now)
  }

  private func fixedDate(_ value: String) -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "America/New_York")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: value)!
  }
}
