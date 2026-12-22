import BrightLightsPlaces
import BrightLightsSchema
import CustomDump
import Foundation
import Testing

@Suite struct PlaceListTallyTests {
  @Test func countsCurrentMembershipsAndOrdersByCountThenShare() {
    var fixture = TallyFixture()
    let first = fixture.list("First")
    let second = fixture.list("Second")
    let third = fixture.list("Third")
    let crowd = fixture.list("Crowd", coverage: .partial)
    let three = fixture.place("Three")
    let five = fixture.place("Five")
    let fourteen = fixture.place("Fourteen")
    let unranked = fixture.place("Unranked")
    let single = fixture.place("Single")
    fixture.entry(three, on: first, rank: 30, rating: "★★")
    fixture.entry(three, on: second, rank: 30, rating: "★")
    fixture.entry(three, on: third)
    fixture.entry(five, on: first, rank: 5)
    fixture.entry(five, on: second)
    fixture.entry(fourteen, on: first, rank: 14)
    fixture.entry(fourteen, on: third)
    fixture.entry(unranked, on: second)
    fixture.entry(unranked, on: crowd, rank: 1, mentions: 6)
    fixture.entry(single, on: first, rank: 1)
    fixture.entry(single, on: third, rank: 1, left: true)
    let firstLength = fixture.place("First length")
    let thirdLength = fixture.place("Third length")
    fixture.entry(firstLength, on: first, rank: 38)
    fixture.entry(thirdLength, on: third, rank: 100)

    let rows = fixture.rows
    expectNoDifference(rows.map(\.place.name), ["Three", "Five", "Fourteen", "Unranked"])
    #expect(rows.last?.share == nil)
    #expect(rows.first?.memberships.count == 3)
    #expect(rows.first?.line == "On 3 lists: First · #30 · ★★, Second · #30 · ★, Third")
    #expect(!rows.contains { $0.id == single.id })
  }

  @Test func ranksUseListLengthAndIgnoreCrowdAndUnrankedEntries() {
    var fixture = TallyFixture()
    let small = fixture.list("Small")
    let large = fixture.list("Large")
    let unranked = fixture.list("Unranked")
    let crowd = fixture.list("FoodNYC", coverage: .whole)
    let five = fixture.place("Five")
    let fourteen = fixture.place("Fourteen")
    fixture.entry(five, on: small, rank: 5)
    fixture.entry(five, on: crowd, rank: 37, mentions: 6)
    fixture.entry(fourteen, on: large, rank: 14)
    fixture.entry(fourteen, on: unranked)
    let smallLength = fixture.place("Small length")
    let largeLength = fixture.place("Large length")
    let formerLength = fixture.place("Former length")
    fixture.entry(smallLength, on: small, rank: 38)
    fixture.entry(largeLength, on: large, rank: 100)
    fixture.entry(formerLength, on: small, rank: 200, left: true)

    let rows = fixture.rows
    expectNoDifference(rows.map(\.place.name), ["Five", "Fourteen"])
    #expect(rows.first?.share == 5.0 / 38)
    #expect(rows.last?.share == 14.0 / 100)
    #expect(rows.first?.line == "On 2 lists: Small · #5, FoodNYC · 6×")
  }

  @Test func lengthUsesEntryCountWhenItExceedsTheHighestRank() {
    var fixture = TallyFixture()
    let first = fixture.list("First")
    let second = fixture.list("Second")
    let place = fixture.place("The Four Horsemen")
    fixture.entry(place, on: first, rank: 1)
    fixture.entry(place, on: second, rank: 2)
    let other = fixture.place("Other")
    let another = fixture.place("Another")
    fixture.entry(other, on: first)
    fixture.entry(another, on: first)

    #expect(fixture.rows.first?.share == (1.0 / 3 + 2.0 / 2) / 2)
  }

  @Test func syncDuplicatesCountOnceAndTiesUseFilingOrder() {
    var fixture = TallyFixture()
    let first = fixture.list("First", url: "https://example.com/first")
    let duplicate = fixture.list("Duplicate", url: "https://EXAMPLE.com/first/?tracking=1")
    let second = fixture.list("Second")
    let third = fixture.list("Third", coverage: .partial)
    let fable = fixture.place("The Four Horsemen")
    let garnet = fixture.place("Garnet Room")
    let onlyDuplicate = fixture.place("Only duplicate")
    fixture.entry(fable, on: first, rating: "★")
    fixture.entry(fable, on: duplicate, rating: "★")
    fixture.entry(fable, on: second, rank: 1)
    fixture.entry(fable, on: third, mentions: 6)
    fixture.entry(garnet, on: first)
    fixture.entry(garnet, on: second, rank: 1)
    fixture.entry(garnet, on: third, mentions: 1)
    fixture.entry(onlyDuplicate, on: first)
    fixture.entry(onlyDuplicate, on: duplicate)

    let rows = fixture.rows
    expectNoDifference(rows.map(\.place.name), ["The Four Horsemen", "Garnet Room"])
    #expect(rows.first?.line == "On 3 lists: First · ★, Second · #1, Third · 6+")
    #expect(rows.first?.memberships.map(\.id) == [first.id, second.id, third.id])
  }
}

private struct TallyFixture {
  private var nextID = 0
  private let householdID = UUID(uuidString: "00000000-0000-4000-8000-000000000000")!
  private let now = Date(timeIntervalSince1970: 1_700_000_000)
  private var lists: [PlaceList] = []
  private var entries: [PlaceListEntry] = []
  private var places: [Place] = []

  private mutating func id() -> UUID {
    nextID += 1
    return UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", nextID))!
  }

  mutating func list(_ title: String, coverage: CrowdCoverage? = nil, url: String? = nil) -> PlaceList {
    let id = id()
    let date = now.addingTimeInterval(Double(lists.count))
    let list = PlaceList(id: id, householdID: householdID, title: title, pageURL: url ?? "https://example.com/\(title)",
      importedAt: date, createdAt: date, updatedAt: date, coverage: coverage)
    lists.append(list)
    return list
  }

  mutating func place(_ name: String) -> Place {
    let place = Place(id: id(), householdID: householdID, name: name, latitude: 40.7, longitude: -73.9,
      createdAt: now, updatedAt: now)
    places.append(place)
    return place
  }

  mutating func entry(_ place: Place, on list: PlaceList, rank: Int? = nil, rating: String? = nil,
    mentions: Int? = nil, left: Bool = false) {
    let entry = PlaceListEntry(id: id(), listID: list.id, placeID: place.id, rank: rank, nameAsListed: place.name,
      ratingAsListed: rating, firstSeenOn: now, leftOn: left ? now : nil, createdAt: now, updatedAt: now, mentions: mentions)
    entries.append(entry)
  }

  var rows: [PlaceListTally.Row] { PlaceListTally.make(lists: lists, entries: entries, places: places) }
}
