@testable import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct PlaceMergeRegressionTests {
  @Dependency(\.defaultDatabase) var database
  @Test func mergeFillsTheCopysFactsWhenTheKeptPlaceHasADossier() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let source = PlaceSource(url: "https://invented.example", at: now)
    let kept = Place(id: UUID(), householdID: household.id, name: "Kept", latitude: 0, longitude: 0,
      facts: PlaceFacts(dossier: .init(knownFor: .init(value: "Pasta", source: source)))!)
    let copy = Place(id: UUID(), householdID: household.id, name: "Copy", latitude: 0, longitude: 0,
      facts: PlaceFacts(businessStatus: .closed, priceLevel: 3, bookingURL: "https://resy.com/invented",
        dossier: .init(ratings: [.init(site: "Invented Guide", value: 4.5, scale: 5, count: 10, url: "https://guide.example", seenAt: now)],
          sources: .init(businessStatus: source, priceLevel: source, bookingURL: source)))!)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(kept) }.execute(db)
      try Place.insert { Place.Draft(copy) }.execute(db)
      try PlaceOperations.merge(copy.id, into: kept.id, now: now, in: db)
      let facts = try #require(try Place.find(kept.id).fetchOne(db)).facts
      #expect(facts.dossier.knownFor?.value == "Pasta")
      #expect(facts.businessStatus == .closed)
      #expect(facts.priceLevel == 3)
      #expect(facts.bookingURL == "https://resy.com/invented")
      #expect(facts.dossier.ratings.count == 1)
    }
  }

  @Test func mergeKeepsOneNeighborhood() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let facet = PlaceFacet(id: PlaceFacet.seededID(householdID: household.id, seed: .neighborhood), householdID: household.id,
      name: "Neighborhood", seedKey: .neighborhood, position: 0, createdAt: now, updatedAt: now)
    let kept = Place(id: UUID(), householdID: household.id, name: "Kept", latitude: 0, longitude: 0)
    let copy = Place(id: UUID(), householdID: household.id, name: "Copy", latitude: 0, longitude: 0)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try PlaceFacet.upsert { PlaceFacet.Draft(facet) }.execute(db)
      try Place.insert { Place.Draft(kept) }.execute(db)
      try Place.insert { Place.Draft(copy) }.execute(db)
      let ours = try PlaceLabelOperations.createLabel(name: "South Side", facetID: facet.id, householdID: household.id,
        now: now, id: UUID.init, in: db)
      let map = try PlaceLabelOperations.createLabel(name: "Williamsburg", facetID: facet.id, householdID: household.id,
        now: now, id: UUID.init, in: db)
      try PlaceLabelOperations.assign(labelID: ours.id, to: kept.id, replacingFacet: facet.id, authorID: nil, now: now, in: db)
      try PlaceLabelOperations.assign(labelID: map.id, to: copy.id, replacingFacet: facet.id, authorID: nil, now: now, in: db)
      #expect(try PlaceOperations.mergePreview(copy.id, into: kept.id, in: db).labels == 0)
      try PlaceOperations.merge(copy.id, into: kept.id, now: now, in: db)
      let labels = try PlaceLabelAssignment.where { $0.placeID.eq(kept.id) }.fetchAll(db).map(\.labelID)
      #expect(labels == [ours.id])
    }
  }

  @Test func mergingTwoPrivateHouseholdsKeepsLenses() async throws {
    let old = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 1))
    let new = Household(id: UUID(), createdAt: Date(timeIntervalSince1970: 2))
    try await database.write { db in
      try Household.insert { Household.Draft(old); Household.Draft(new) }.execute(db)
      let lens = try PlaceLensOperations.create(id: UUID(), householdID: new.id, name: "Invented lens",
        baseQuery: "{}", now: .now, in: db)
      _ = try PlaceLensOperations.addShelf(id: UUID(), lensID: lens.id, query: "{}", now: .now, in: db)
      _ = try Household.ensureDefault(in: db, sharing: { _ in .private })
      #expect(try PlaceLens.fetchAll(db).map(\.householdID) == [old.id])
      #expect(try PlaceLensShelf.fetchCount(db) == 1)
    }
  }

  @Test func mergePreservesEachFactAndItsSource() throws {
    let early = Date(timeIntervalSince1970: 10)
    let late = Date(timeIntervalSince1970: 20)
    let a = PlaceSource(url: "https://a.example", quote: "A", at: early)
    let b = PlaceSource(url: "https://b.example", quote: "B", at: late)
    let kept = try #require(PlaceFacts(businessStatus: .open, bookingURL: "https://a.example/book",
      dossier: .init(knownFor: .init(value: "Soup", source: a),
        ratings: [.init(site: "Guide", value: 4, scale: 5, count: 2, url: a.url, seenAt: early)],
        walkInOnly: true, sources: .init(businessStatus: a, bookingURL: a),
        declined: [.init(field: "price", valueKey: "2", at: early)], lookedUp: [.price: early]), refreshedAt: early))
    let copy = try #require(PlaceFacts(businessStatus: .closed, priceLevel: 3,
      bookingWindow: .init(rule: .anyTime, timeZoneID: "America/New_York", source: .hand, foundAt: late),
      bookingURL: "https://b.example/book", dossier: .init(dishes: [.init(value: "Rice", source: b)],
        ratings: [.init(site: "GUIDE", value: 5, scale: 5, count: 3, url: b.url, seenAt: late),
          .init(site: "Other", value: 3, scale: 4, count: 1, url: b.url, seenAt: late)],
        menuURL: .init(value: "https://b.example/menu", source: b),
        sources: .init(businessStatus: b, priceLevel: b, bookingURL: b),
        declined: [.init(field: "price", valueKey: "2", at: late), .init(field: "price", valueKey: "3", at: late)],
        lookedUp: [.price: late]), refreshedAt: late))
    let merged = kept.fillingMissing(from: copy)
    #expect(merged.businessStatus == .open)
    #expect(merged.dossier.sources.businessStatus == a)
    #expect(merged.priceLevel == 3)
    #expect(merged.dossier.sources.priceLevel == b)
    #expect(merged.bookingURL == kept.bookingURL)
    #expect(merged.dossier.sources.bookingURL == a)
    #expect(merged.bookingWindow == nil)
    #expect(merged.dossier.walkInOnly)
    #expect(merged.dossier.knownFor == kept.dossier.knownFor)
    #expect(merged.dossier.dishes == copy.dossier.dishes)
    #expect(merged.dossier.menuURL == copy.dossier.menuURL)
    #expect(merged.dossier.ratings.map(\.site) == ["Guide", "Other"])
    #expect(merged.dossier.declined.count == 2)
    #expect(merged.dossier.lookedUp[.price] == late)
    #expect(merged.refreshedAt == late)
  }

  @Test func emptyNeighborhoodTakesTheCopiesLabel() async throws {
    let now = Date(timeIntervalSince1970: 20)
    let household = Household(id: UUID())
    let kept = Place(id: UUID(), householdID: household.id, name: "Kept", latitude: 0, longitude: 0)
    let copy = Place(id: UUID(), householdID: household.id, name: "Copy", latitude: 0, longitude: 0)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(kept); Place.Draft(copy) }.execute(db)
      let facet = PlaceFacet(id: PlaceFacet.seededID(householdID: household.id, seed: .neighborhood),
        householdID: household.id, name: "Neighborhood", seedKey: .neighborhood, position: 0, createdAt: now, updatedAt: now)
      try PlaceFacet.insert { PlaceFacet.Draft(facet) }.execute(db)
      let label = try PlaceLabelOperations.createLabel(name: "Example", facetID: facet.id, householdID: household.id,
        now: now, id: UUID.init, in: db)
      try PlaceLabelOperations.assign(labelID: label.id, to: copy.id, replacingFacet: facet.id, authorID: nil, now: now, in: db)
      #expect(try PlaceOperations.mergePreview(copy.id, into: kept.id, in: db).labels == 1)
      try PlaceOperations.merge(copy.id, into: kept.id, now: now, in: db)
      #expect(try PlaceLabelAssignment.where { $0.placeID.eq(kept.id) }.fetchAll(db).map(\.labelID) == [label.id])
    }
  }

  @Test func coalescingPrefersTheCurrentListEntry() {
    let now = Date(timeIntervalSince1970: 20)
    let current = PlaceListEntry(id: UUID(), listID: UUID(), placeID: UUID(), rank: 5,
      nameAsListed: "Current", firstSeenOn: now, createdAt: now, updatedAt: now, pageURL: "https://current.example")
    var left = current
    left.nameAsListed = "Left"
    left.rank = 1
    left.leftOn = now
    left.pageURL = "https://left.example"
    left.blurb = "Earlier detail"
    func combine(_ a: PlaceListEntry, _ b: PlaceListEntry) -> PlaceListEntry {
      .coalesced(keeping: a, with: b, id: a.id, listID: a.listID, placeID: a.placeID, updatedAt: now)
    }
    for result in [combine(current, left), combine(left, current)] {
      #expect(result.nameAsListed == "Current")
      #expect(result.rank == 5)
      #expect(result.pageURL == "https://current.example")
      #expect(result.blurb == "Earlier detail")
      #expect(result.leftOn == nil)
    }
    var anotherCurrent = current
    anotherCurrent.nameAsListed = "Another current"
    anotherCurrent.pageURL = "https://other.example"
    #expect(combine(current, anotherCurrent).nameAsListed == "Current")
    var mainPage = current
    mainPage.pageURL = nil
    #expect(combine(mainPage, left).pageURL == nil)
    #expect(combine(left, mainPage).pageURL == nil)
    var anotherLeft = left
    anotherLeft.nameAsListed = "Other"
    #expect(combine(left, anotherLeft).nameAsListed == "Left")
  }

  @Test func householdMergeAccountsForEveryHouseholdTable() async throws {
    let old = Household(id: UUID())
    let new = Household(id: UUID())
    try await database.write { db in
      try Household.insert { Household.Draft(old); Household.Draft(new) }.execute(db)
      let handled = try Household.repoint(new, to: old, now: .now, in: db)
      let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")
      let householdTables = try Set(tables.filter { try db.columns(in: $0).contains { $0.name == "householdID" } })
      // Artist plays are rebuilt from the Mac's file.
      #expect(householdTables == handled.union(["artistPlays"]))
    }
  }


  @Test func copiedWebsiteReplacesAnOrphanedSource() async throws {
    let now = Date(timeIntervalSince1970: 20)
    let household = Household(id: UUID())
    let stale = PlaceSource(url: "https://old.example", quote: "Old", at: now)
    let source = PlaceSource(url: "https://new.example", quote: "New", at: now)
    let kept = Place(id: UUID(), householdID: household.id, name: "Kept", latitude: 0, longitude: 0,
      facts: try #require(PlaceFacts(dossier: .init(sources: .init(websiteURL: stale)))))
    let copy = Place(id: UUID(), householdID: household.id, name: "Copy", latitude: 0, longitude: 0,
      websiteURL: source.url, facts: try #require(PlaceFacts(dossier: .init(sources: .init(websiteURL: source)))))
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(kept); Place.Draft(copy) }.execute(db)
      try PlaceOperations.merge(copy.id, into: kept.id, now: now, in: db)
      let saved = try #require(try Place.find(kept.id).fetchOne(db))
      #expect(saved.websiteURL == source.url)
      #expect(saved.facts.dossier.sources.websiteURL == source)
    }
  }

  @Test func copyOnlyBookingAndConflictingFactsKeepTheirSources() throws {
    let now = Date(timeIntervalSince1970: 20)
    let a = PlaceSource(url: "https://a.example", at: now)
    let b = PlaceSource(url: "https://b.example", at: now)
    let window = PlaceBookingWindow(rule: .anyTime, timeZoneID: "America/New_York", source: .hand, foundAt: now)
    let copy = try #require(PlaceFacts(businessStatus: .closed, priceLevel: 3, bookingWindow: window,
      bookingURL: b.url, dossier: .init(knownFor: .init(value: "B", source: b),
        dishes: [.init(value: "B", source: b)], menuURL: .init(value: "B", source: b),
        sources: .init(businessStatus: b, priceLevel: b, bookingURL: b))))
    let empty = PlaceFacts.empty.fillingMissing(from: copy)
    #expect(empty == copy)
    let kept = try #require(PlaceFacts(businessStatus: .open, priceLevel: 1,
      bookingWindow: .init(rule: .anyTime, timeZoneID: "UTC", source: .hand, foundAt: now),
      bookingURL: a.url, dossier: .init(knownFor: .init(value: "A", source: a),
        dishes: [.init(value: "A", source: a)],
        ratings: [.init(site: "Straße Guide", value: 4, scale: 5, count: 1, url: a.url, seenAt: now)],
        menuURL: .init(value: "A", source: a), sources: .init(businessStatus: a, priceLevel: a, bookingURL: a))))
    var conflicting = copy
    conflicting.dossier.ratings = [.init(site: "STRASSE GUIDE", value: 5, scale: 5, count: 2, url: b.url, seenAt: now)]
    #expect(kept.fillingMissing(from: conflicting) == kept)
  }

}
