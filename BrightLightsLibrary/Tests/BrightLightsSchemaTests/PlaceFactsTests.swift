import BookingWindowKit
import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct PlaceFactsTests {
  @Dependency(\.defaultDatabase) var database

  @Test func oldDossierKeepsFactsAndDatesAloneRoundTrip() throws {
    let source = PlaceSource(url: "https://invented.example", at: Date(timeIntervalSince1970: 10))
    let original = PlaceDossier(knownFor: .init(value: "Pasta", source: source))
    let data = try #require(original.encoded()?.data(using: .utf8))
    var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    object.removeValue(forKey: "lookedUp")
    let old = try JSONSerialization.data(withJSONObject: object)
    #expect(PlaceDossier.decode(String(decoding: old, as: UTF8.self)) == original)
    let dates = PlaceDossier(lookedUp: [.hours: source.at])
    #expect(!dates.isEmpty)
    #expect(PlaceDossier.decode(dates.encoded()) == dates)
  }

  @Test func dossierRoundTripsAndUnknownOrMalformedVersionsReadAsEmpty() throws {
    let source = PlaceSource(url: "https://invented.example/about", quote: "House-made pasta", at: Date(timeIntervalSince1970: 10))
    let dossier = PlaceDossier(
      knownFor: PlaceSourcedText(value: "House-made pasta", source: source),
      dishes: [PlaceSourcedText(value: "Rigatoni", source: source)],
      ratings: [PlaceRating(site: "Tripadvisor", value: 4.5, scale: 5, count: 1203,
        url: "https://invented.example/rating", seenAt: source.at)],
      menuURL: PlaceSourcedText(value: "https://invented.example/menu", source: source),
      sources: .init(businessStatus: source, priceLevel: source, websiteURL: source, bookingURL: source))
    #expect(PlaceDossier.decode(dossier.encoded()) == dossier)
    #expect(PlaceDossier.decode(#"{"v":2,"knownFor":null}"#).isEmpty)
    #expect(PlaceDossier.decode("not-json").isEmpty)
    #expect(PlaceDossier.empty.encoded() == nil)
  }

  @Test func dossierKeepsAtMostFiveDishes() {
    let source = PlaceSource(url: "https://invented.example/menu", at: Date(timeIntervalSince1970: 10))
    let dishes = (1...6).map { PlaceSourcedText(value: "Dish \($0)", source: source) }
    #expect(PlaceDossier(dishes: dishes).dishes.map(\.value) == ["Dish 1", "Dish 2", "Dish 3", "Dish 4", "Dish 5"])
  }

  @Test func placeFactsRequireSourcesAndPriceRange() throws {
    let source = PlaceSource(url: "https://invented.example/about", at: Date(timeIntervalSince1970: 10))
    #expect(PlaceFacts(businessStatus: .closed) == nil)
    #expect(PlaceFacts(priceLevel: 5, dossier: .init(sources: .init(priceLevel: source))) == nil)
    #expect(PlaceFacts(priceLevel: 2, dossier: .init(sources: .init(priceLevel: source))) != nil)
  }

  @Test func handBookingWindowCannotKeepAWebPage() throws {
    let rule = BookingWindowRule.daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0))
    let window = PlaceBookingWindow(rule: rule, timeZoneID: "America/New_York", source: .hand,
      sourceURL: "https://invented.example/reservations", quote: "30 days ahead", foundAt: Date(timeIntervalSince1970: 10))
    #expect(window.sourceURL == nil)
    #expect(window.quote == nil)
    #expect(PlaceBookingWindow.decode(window.encoded()) == window)
  }

  @Test func factsRoundTripThroughPlaceColumns() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 100)
    let source = PlaceSource(url: "https://invented.example/about", quote: "Open", at: now)
    let dossier = PlaceDossier(knownFor: .init(value: "Handmade pasta", source: source),
      sources: .init(businessStatus: source, priceLevel: source, bookingURL: source))
    let facts = try #require(PlaceFacts(businessStatus: .open, priceLevel: 2,
      bookingWindow: PlaceBookingWindow(rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)),
        timeZoneID: "America/New_York", source: .chat, sourceURL: source.url, quote: "30 days ahead", foundAt: now),
      bookingURL: "https://invented.example/book",
      dossier: dossier, refreshedAt: now))
    let place = Place(id: UUID(), householdID: household.id, name: "Invented Restaurant", latitude: 40.7,
      longitude: -73.9, websiteURL: "https://invented.example", facts: facts)

    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      let saved = try #require(try Place.find(place.id).fetchOne(db))
      #expect(saved.facts == facts)
      #expect(saved.websiteURL == "https://invented.example")
      #expect(saved.businessStatus == .open)
      #expect(saved.priceLevel == 2)
      #expect(saved.bookingWindowEncoded != nil)
      #expect(saved.bookingURL == "https://invented.example/book")
      #expect(saved.dossierEncoded != nil)
      #expect(saved.refreshedAt == now)
    }
  }

  @Test func removeFactClearsAndDeclinesEachFieldWhileKeepingOtherRatings() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 200)
    let source = PlaceSource(url: "https://invented.example/about", quote: "The source quote", at: now)
    let dossier = PlaceDossier(knownFor: .init(value: "Handmade pasta", source: source),
      dishes: [.init(value: "Rigatoni", source: source)],
      ratings: [
        .init(site: "Tripadvisor", value: 4.5, scale: 5, count: 1203, url: "https://invented.example/tripadvisor", seenAt: now),
        .init(site: "Yelp", value: 4, scale: 5, count: 100, url: "https://invented.example/yelp", seenAt: now),
      ], menuURL: .init(value: "https://invented.example/menu", source: source),
      walkInOnly: true,
      sources: .init(businessStatus: source, priceLevel: source, bookingURL: source))
    let facts = try #require(PlaceFacts(businessStatus: .closed, priceLevel: 3,
      bookingWindow: PlaceBookingWindow(rule: .anyTime, timeZoneID: "America/New_York", source: .hand, foundAt: now),
      bookingURL: "https://invented.example/book", dossier: dossier, refreshedAt: now))
    let place = Place(id: UUID(), householdID: household.id, name: "Invented Restaurant", latitude: 40.7,
      longitude: -73.9, facts: facts)
    let removals: [PlaceFact] = [.businessStatus, .priceLevel, .knownFor, .dishes, .rating(site: "Yelp"),
      .bookingWindow, .bookingURL, .menuURL, .walkInOnly]

    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      for (index, removal) in removals.enumerated() {
        let removedAt = now.addingTimeInterval(Double(index + 1))
        try PlaceOperations.removeFact(removal, for: place.id, now: removedAt, in: db)
        let saved = try #require(try Place.find(place.id).fetchOne(db))
        let savedFacts = saved.facts
        #expect(savedFacts.dossier.declined.count == index + 1)
        #expect(saved.updatedAt == removedAt)
        if removal == .rating(site: "Yelp") {
          #expect(savedFacts.dossier.ratings.map(\.site) == ["Tripadvisor"])
        }
      }
      let saved = try #require(try Place.find(place.id).fetchOne(db)).facts
      #expect(saved.businessStatus == nil)
      #expect(saved.priceLevel == nil)
      #expect(saved.dossier.knownFor == nil)
      #expect(saved.dossier.dishes.isEmpty)
      #expect(saved.dossier.ratings.map(\.site) == ["Tripadvisor"])
      #expect(saved.bookingWindow == nil)
      #expect(saved.bookingURL == nil)
      #expect(saved.dossier.menuURL == nil)
      #expect(!saved.dossier.walkInOnly)
    }
  }

  @Test func aSyncedValueWithoutItsSourceReadsAsUnknownAndKeepsTheRest() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 300)
    let source = PlaceSource(url: "https://invented.example/about", at: now)
    let facts = try #require(PlaceFacts(priceLevel: 2, dossier: .init(sources: .init(priceLevel: source))))
    let place = Place(id: UUID(), householdID: household.id, name: "Invented Restaurant", latitude: 40.7,
      longitude: -73.9, facts: facts)

    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
      try db.execute(sql: #"UPDATE "places" SET "businessStatus" = 'closed' WHERE "id" = ?"#,
        arguments: [place.id.uuidString.lowercased()])
      let saved = try #require(try Place.find(place.id).fetchOne(db))
      #expect(saved.businessStatus == .closed)
      #expect(saved.facts.businessStatus == nil)
      #expect(saved.facts.priceLevel == 2)
    }
  }
}

extension PlaceFactsTests {
  @Test func syncedDossierKeepsValuesWithTheirSources() throws {
    let source = PlaceSource(url: "https://invented.example/about", quote: "Current details", at: .now)
    let facts = try #require(PlaceFacts(businessStatus: .open, priceLevel: 2,
      bookingURL: "https://invented.example/book",
      dossier: .init(knownFor: .init(value: "Noodles", source: source),
        sources: .init(businessStatus: source, priceLevel: source, bookingURL: source))))
    let read = PlaceFacts.read(businessStatus: .closed, priceLevel: 4, bookingWindow: nil,
      bookingURL: "https://other.example/book", dossierEncoded: facts.encodedDossier(), refreshedAt: nil)
    #expect(read == facts)
    let legacy = PlaceFacts.read(businessStatus: .closed, priceLevel: 4, bookingWindow: nil,
      bookingURL: "https://other.example/book", dossierEncoded: facts.dossier.encoded(), refreshedAt: nil)
    #expect(legacy.businessStatus == .closed)
    #expect(legacy.priceLevel == 4)
    #expect(legacy.bookingURL == "https://other.example/book")
    let data = try #require(facts.encodedDossier()?.data(using: .utf8))
    var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var values = try #require(object["values"] as? [String: Any])
    values["businessStatus"] = "futureStatus"
    object["values"] = values
    let future = try JSONSerialization.data(withJSONObject: object)
    let decoded = PlaceFacts.read(businessStatus: .closed, priceLevel: 4, bookingWindow: nil,
      bookingURL: nil, dossierEncoded: String(decoding: future, as: UTF8.self), refreshedAt: nil)
    #expect(decoded.businessStatus == nil)
    #expect(decoded.priceLevel == 2)
    #expect(decoded.dossier.knownFor == facts.dossier.knownFor)
    object["values"] = ["priceLevel": "$$"]
    let unreadable = try JSONSerialization.data(withJSONObject: object)
    let fallback = PlaceFacts.read(businessStatus: .closed, priceLevel: 4, bookingWindow: nil,
      bookingURL: nil, dossierEncoded: String(decoding: unreadable, as: UTF8.self), refreshedAt: nil)
    #expect(fallback.priceLevel == 4)
    #expect(fallback.dossier.knownFor == facts.dossier.knownFor)
  }

  @Test func walkInOnlySuppressesBookingWindow() {
    let window = PlaceBookingWindow(rule: .anyTime, timeZoneID: "America/New_York", source: .hand, foundAt: .now)
    let dossier = PlaceDossier(walkInOnly: true)
    let facts = PlaceFacts.read(businessStatus: nil, priceLevel: nil, bookingWindow: window, bookingURL: nil,
      dossierEncoded: dossier.encoded(), refreshedAt: nil)
    #expect(facts.bookingWindow == nil)
    #expect(facts.dossier.walkInOnly)
  }
  @Test func mergingKeepsTheHiddenBookingRule() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 100)
    let window = PlaceBookingWindow(rule: .anyTime, timeZoneID: "America/New_York", source: .hand, foundAt: now)
    let facts = try #require(PlaceFacts(bookingWindow: window, dossier: .init(walkInOnly: true)))
    let kept = Place(id: UUID(), householdID: household.id, name: "Kept", latitude: 0, longitude: 0, facts: facts)
    let copy = Place(id: UUID(), householdID: household.id, name: "Copy", latitude: 0, longitude: 0)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { [kept, copy].map(Place.Draft.init) }.execute(db)
      try PlaceOperations.merge(copy.id, into: kept.id, now: now, in: db)
    }
    let saved = try await database.read { db in try #require(try Place.find(kept.id).fetchOne(db)) }
    #expect(saved.facts.bookingWindow == nil)
    #expect(PlaceBookingWindow.decode(saved.bookingWindowEncoded) == window)
  }

}
