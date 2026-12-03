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
        PlaceCardListEntry(entry: other, list: first)], listContext: second.id)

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
    let content = PlaceCardContent(place: place, entries: [PlaceCardListEntry(entry: entry, list: list)])

    #expect(content.otherEntries.first?.badge == "Places")
    #expect(content.otherEntries.first?.blurb == nil)
    #expect(content.standing == "High priority")
  }

  private func makePlace(standing: PlaceStanding = .toTry(.normal)) -> Place {
    Place(id: UUID(), householdID: householdID, name: "Sample place", latitude: 40.7, longitude: -73.9,
      kind: .food, meals: Meals(), standing: standing)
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
}
