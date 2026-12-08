import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import OpeningHoursKit
import Testing

@Suite struct RefreshDiffTests {
  @Test func additionsChangesFlagsAndSameSiteRatingDrop() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let id = UUID()
    let source = PlaceSource(url: "https://cafe-invented.example", at: now.addingTimeInterval(-86_400))
    let facts = try #require(PlaceFacts(businessStatus: .open,
      dossier: .init(ratings: [.init(site: "Example", value: 4.5, scale: 5, count: 100,
        url: "https://reviews.example", seenAt: now)], sources: .init(businessStatus: source))))
    let place = Place(id: id, householdID: UUID(), name: "Cafe Invented", latitude: 0, longitude: 0,
      websiteURL: "https://cafe-invented.example", createdAt: now, updatedAt: now, facts: facts)
    let text = """
    {"places":[{"ref":"\(PlaceRefreshQueue.ref(for: id))","name":"Cafe Invented",
      "status":{"value":"closed","source":"https://cafe-invented.example/status","quote":"We have closed."},
      "price":{"value":2,"source":"https://cafe-invented.example/about","quote":"$$"},
      "ratings":[{"site":"Example","value":3.5,"scale":5,"count":100,"url":"https://reviews.example/cafe"}]}]}
    """
    let contract = try BLRefreshContract.decode(text)
    let result = RefreshDiff.make(contract, current: [place], now: now)
    let lines = try #require(result.places.first?.lines)
    #expect(lines.count == 3)
    #expect(lines.first(where: { $0.field == .status })?.kind == .flag(.closed))
    #expect(lines.first(where: { $0.field == .price })?.kind == .addition)
    #expect(lines.first(where: { $0.field == .rating("Example") })?.kind == .flag(.ratingDrop))
  }

  @Test func hoursMergeKeepsUnknownDaysAndCreatesCloseFlag() throws {
    let old = try #require(WeeklyHoursParser.parse(["Mo 17:00-22:00", "Tu 18:00-22:00"]))
    let new = try #require(WeeklyHoursParser.parse(["Mo closed", "Tu 17:30-22:00"]))
    let merged = WeeklyHoursChange.merge(old: old, incoming: new)
    #expect(merged[.wednesday] == .unknown)
    #expect(WeeklyHoursChange.closesAnOpenDay(old: old, new: merged))
    #expect(WeeklyHoursChange.sentences(old: old, new: merged).first == "Now closed Mon")
  }

  @Test func hoursSentencesForUnknownDaysAndThreeDayCollapse() throws {
    let incoming = try #require(WeeklyHoursParser.parse(["We 17:00-22:00", "Th 17:00-22:00"]))
    #expect(WeeklyHoursChange.sentences(old: nil, new: incoming) == ["Wed now open, 17:00–22:00", "Thu now open, 17:00–22:00"])
    let three = try #require(WeeklyHoursParser.parse(["Mo 17:00-22:00", "Tu 17:00-22:00", "We 17:00-22:00"]))
    #expect(WeeklyHoursChange.sentences(old: nil, new: three) == ["Hours changed on 3 days"])
  }

  @Test func dishesWithNoneKnownAreANewFact() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let id = UUID()
    let place = Place(id: id, householdID: UUID(), name: "Cafe Invented", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now, facts: .empty)
    let text = #"{"places":[{"ref":"\#(PlaceRefreshQueue.ref(for: id))","name":"Cafe Invented","known_for":{"value":"Invented noodles","source":"https://cafe.example","dishes":["Invented noodles"]}}]}"#
    let lines = try #require(RefreshDiff.make(BLRefreshContract.decode(text), current: [place], now: now).places.first?.lines)
    let dishes = try #require(lines.first { $0.field == .dishes })
    #expect(dishes.oldValue == nil)
    #expect(dishes.kind == .addition)
  }

  @Test func declinesRepeatAsFoldedLine() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let id = UUID()
    let valueKey = "2"
    let facts = try #require(PlaceFacts(dossier: .init(declined: [.init(field: "priceLevel", valueKey: valueKey, at: now)])))
    let place = Place(id: id, householdID: UUID(), name: "Cafe Invented", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now, facts: facts)
    let text = #"{"places":[{"ref":"\#(PlaceRefreshQueue.ref(for: id))","name":"Cafe Invented","price":{"value":2,"source":"https://cafe.example","quote":"$$"}}]}"#
    let line = try #require(RefreshDiff.make(BLRefreshContract.decode(text), current: [place], now: now).places.first?.lines.first)
    #expect(line.kind == .declinedBefore)
    #expect(!line.startsOn)
  }
}
