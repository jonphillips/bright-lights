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
      priceLevel: 1,
      dossier: .init(ratings: [.init(site: "Example", value: 4.5, scale: 5, count: 100,
        url: "https://reviews.example", seenAt: now)], sources: .init(businessStatus: source, priceLevel: source))))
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
    #expect(lines.first(where: { $0.field == .price })?.kind == .change)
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
    #expect(WeeklyHoursChange.sentences(old: nil, new: incoming) == ["Hours for Wed, Thu"])
    let three = try #require(WeeklyHoursParser.parse(["Mo 17:00-22:00", "Tu 17:00-22:00", "We 17:00-22:00"]))
    #expect(WeeklyHoursChange.sentences(old: nil, new: three) == ["Hours changed on 3 days"])
  }

  @Test func hoursDescribeEachChangeFormAndHideOldValue() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let oldOpen = try #require(WeeklyHoursParser.parse(["Tu 18:00-22:00", "Su closed"]))
    let changedOpen = try #require(WeeklyHoursParser.parse(["Tu 17:30-22:00", "Su 17:00-22:00"]))
    #expect(WeeklyHoursChange.sentences(old: oldOpen, new: changedOpen, locale: Locale(identifier: "en_US")) == [
      "Tue opens 5:30 PM (was 6 PM)", "Sun now open, 5–10 PM"
    ])
    let old = PlaceHours(hours: oldOpen, source: .website, sourceURL: "https://cafe.example", readAt: now)
    let id = UUID()
    let place = Place(id: id, householdID: UUID(), name: "Cafe Invented", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now, hours: old)
    let text = #"{"places":[{"ref":"\#(PlaceRefreshQueue.ref(for: id))","name":"Cafe Invented","hours":{"lines":["Tu 17:30-22:00","Su 17:00-22:00"],"source":"https://cafe.example/hours","quote":"Tuesday 17:30–22:00, Sunday 17:00–22:00"}}]}"#
    let line = try #require(RefreshDiff.make(BLRefreshContract.decode(text), current: [place], now: now).places.first?.lines.first)
    #expect(line.field == .hours)
    #expect(line.oldValue == nil)
    #expect(line.kind == .change)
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

  @Test func handHoursAndRecentWebsiteReadFlagChanges() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let old = try #require(WeeklyHoursParser.parse(["Tu 18:00-22:00"]))
    let handID = UUID()
    let websiteID = UUID()
    let closesID = UUID()
    let hand = Place(id: handID, householdID: UUID(), name: "Cafe Hand", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now, hours: PlaceHours(hours: old, source: .hand, readAt: now))
    let website = Place(id: websiteID, householdID: UUID(), name: "Cafe Website", latitude: 0, longitude: 0,
      websiteURL: "https://cafe-website.example", createdAt: now, updatedAt: now,
      hours: PlaceHours(hours: old, source: .website, sourceURL: "https://www.cafe-website.example/hours", readAt: now.addingTimeInterval(-7 * 86_400)))
    let openDay = try #require(WeeklyHoursParser.parse(["Mo 17:00-22:00"]))
    let closesDay = Place(id: closesID, householdID: UUID(), name: "Cafe Closing", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now, hours: PlaceHours(hours: openDay, source: .website, readAt: now))
    let contract = try BLRefreshContract.decode("""
    {"places":[
      {"ref":"\(PlaceRefreshQueue.ref(for: handID))","name":"Cafe Hand","hours":{"lines":["Tu 17:00-21:00"],"source":"https://hand.example","quote":"Tuesday hours"}},
      {"ref":"\(PlaceRefreshQueue.ref(for: websiteID))","name":"Cafe Website","hours":{"lines":["Tu 17:00-21:00"],"source":"https://cafe-website.example","quote":"Tuesday hours"}},
      {"ref":"\(PlaceRefreshQueue.ref(for: closesID))","name":"Cafe Closing","hours":{"lines":["Mo closed"],"source":"https://closing.example","quote":"Closed Monday"}}
    ]}
    """)
    let diff = RefreshDiff.make(contract, current: [hand, website, closesDay], now: now)
    #expect(diff.places.first(where: { $0.place.id == handID })?.lines.first?.kind == .flag(.handHours))
    #expect(diff.places.first(where: { $0.place.id == websiteID })?.lines.first?.kind == .flag(.recentWebsiteHours))
    #expect(diff.places.first(where: { $0.place.id == closesID })?.lines.first?.kind == .flag(.closesDay))
  }

  @Test func websiteHostAndBookingFlagsUseTheSpecifiedHosts() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let hostID = UUID()
    let changedRuleID = UUID()
    let thirdPartyID = UUID()
    let ownSiteID = UUID()
    let resyID = UUID()
    let existingRule = try #require(PlaceFacts(bookingWindow: PlaceBookingWindow(
      rule: .anyTime, timeZoneID: "America/New_York", source: .hand, foundAt: now)))
    let places = [
      Place(id: hostID, householdID: UUID(), name: "Cafe Host", latitude: 0, longitude: 0,
        websiteURL: "https://old.example", createdAt: now, updatedAt: now),
      Place(id: changedRuleID, householdID: UUID(), name: "Cafe Rule", latitude: 0, longitude: 0,
        createdAt: now, updatedAt: now, facts: existingRule),
      Place(id: thirdPartyID, householdID: UUID(), name: "Cafe Third Party", latitude: 0, longitude: 0,
        createdAt: now, updatedAt: now),
      Place(id: ownSiteID, householdID: UUID(), name: "Cafe Own Site", latitude: 0, longitude: 0,
        websiteURL: "https://own.example", createdAt: now, updatedAt: now),
      Place(id: resyID, householdID: UUID(), name: "Cafe Resy", latitude: 0, longitude: 0,
        createdAt: now, updatedAt: now)
    ]
    let rule = #"{"kind":"days_ahead","days":30}"#
    let contract = try BLRefreshContract.decode("""
    {"places":[
      {"ref":"\(PlaceRefreshQueue.ref(for: hostID))","name":"Cafe Host","website":{"value":"https://new.example","source":"https://new.example"}},
      {"ref":"\(PlaceRefreshQueue.ref(for: changedRuleID))","name":"Cafe Rule","booking":{"rule":\(rule),"source":"https://cafe-rule.example","quote":"Book ahead."}},
      {"ref":"\(PlaceRefreshQueue.ref(for: thirdPartyID))","name":"Cafe Third Party","booking":{"rule":\(rule),"source":"https://unrelated.example","quote":"Book ahead."}},
      {"ref":"\(PlaceRefreshQueue.ref(for: ownSiteID))","name":"Cafe Own Site","booking":{"rule":\(rule),"source":"https://www.own.example/reservations","quote":"Book ahead."}},
      {"ref":"\(PlaceRefreshQueue.ref(for: resyID))","name":"Cafe Resy","booking":{"rule":\(rule),"source":"https://resy.com/cafe","quote":"Book ahead."}}
    ]}
    """)
    let diff = RefreshDiff.make(contract, current: places, now: now)
    #expect(diff.places.first(where: { $0.place.id == hostID })?.lines.first?.kind == .flag(.websiteHost))
    #expect(diff.places.first(where: { $0.place.id == changedRuleID })?.lines.first?.kind == .flag(.bookingChange))
    #expect(diff.places.first(where: { $0.place.id == thirdPartyID })?.lines.first?.kind == .flag(.thirdPartyBooking))
    for id in [ownSiteID, resyID] {
      let line = try #require(diff.places.first(where: { $0.place.id == id })?.lines.first)
      #expect(line.field == .booking)
      #expect(line.kind == .addition)
      #expect(line.startsOn)
    }
  }

  @Test func hoursWithNoMatchingWebsiteHostAreNotFlagged() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let old = try #require(WeeklyHoursParser.parse(["Tu 18:00-22:00"]))
    let newID = UUID()
    let place = Place(id: newID, householdID: UUID(), name: "Cafe No Website", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now, hours: PlaceHours(hours: old, source: .website, readAt: now))
    let text = #"{"places":[{"ref":"\#(PlaceRefreshQueue.ref(for: newID))","name":"Cafe No Website","hours":{"lines":["Tu 17:00-21:00"],"source":"https://source.example","quote":"Tuesday hours"}}]}"#
    let line = try #require(RefreshDiff.make(BLRefreshContract.decode(text), current: [place], now: now).places.first?.lines.first)
    #expect(line.kind == .change)
  }

  @Test func hoursSayWhenADayClosesAndWhenMoreThanTheOpeningMoved() throws {
    let old = try #require(WeeklyHoursParser.parse(["Mo 17:00-22:00", "Tu 18:00-22:00"]))
    let new = try #require(WeeklyHoursParser.parse(["Mo closed", "Tu 17:00-21:00"]))
    #expect(WeeklyHoursChange.sentences(old: old, new: new, locale: Locale(identifier: "en_US")) == [
      "Now closed Mon", "Tue hours changed to 5–9 PM (was 6–10 PM)"
    ])
  }

  @Test func aPlaceWhoseFindingsMatchWhatWeKnowIsConfirmedWithNoLines() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let id = UUID()
    let source = PlaceSource(url: "https://cafe-invented.example", at: now)
    let facts = try #require(PlaceFacts(priceLevel: 2, dossier: .init(sources: .init(priceLevel: source))))
    let place = Place(id: id, householdID: UUID(), name: "Cafe Invented", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now, facts: facts)
    let text = #"{"places":[{"ref":"\#(PlaceRefreshQueue.ref(for: id))","name":"Cafe Invented","price":{"value":2,"source":"https://cafe-invented.example","quote":"$$"}}]}"#
    let placeDiff = try #require(RefreshDiff.make(BLRefreshContract.decode(text), current: [place], now: now).places.first)
    #expect(placeDiff.lines.isEmpty)
    #expect(placeDiff.outcome == .confirmed)
  }
}
