import Dependencies
import DependenciesTestSupport
import Foundation
import BrightLightsSchema
import MapPlacesKit
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct PlaceMergeTests {
  @Dependency(\.defaultDatabase) var database

  @Test func mergeKeepsLookupDatesWhenFillingTheDossier() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let source = PlaceSource(url: "https://invented.example", at: now)
    let kept = Place(id: UUID(), householdID: household.id, name: "Kept", latitude: 0, longitude: 0,
      facts: PlaceFacts(dossier: .init(lookedUp: [.hours: now]))!)
    let copy = Place(id: UUID(), householdID: household.id, name: "Copy", latitude: 0, longitude: 0,
      facts: PlaceFacts(dossier: .init(knownFor: .init(value: "Pasta", source: source)))!)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(kept) }.execute(db)
      try Place.insert { Place.Draft(copy) }.execute(db)
      try PlaceOperations.merge(copy.id, into: kept.id, now: now, in: db)
      let result = try #require(try Place.find(kept.id).fetchOne(db))
      #expect(result.facts.dossier.knownFor == copy.facts.dossier.knownFor)
      #expect(result.facts.dossier.lookedUp == [.hours: now])
    }
  }

  @Test func mergeMovesEntriesVisitsAndPins() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let kept = try PlaceOperations.add(MapPlace(id: UUID(), name: "Lantern Room", latitude: 40.7, longitude: -73.9),
        kind: .food, householdID: household.id, standing: .tried(.ourPlace), now: now, in: db)
      let copy = try PlaceOperations.add(MapPlace(id: UUID(), name: "The Lantern Room", latitude: 40.7, longitude: -73.9,
        mapItemIdentifier: "lantern"), kind: .food, householdID: household.id, now: now, in: db)
      let list = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Glow Guide",
        publisher: nil, pageURL: "https://example.com/guide", entries: [], now: now, ids: UUID.init, in: db).list
      try PlaceListOperations.addEntry(.init(nameAsListed: copy.name, ratingAsListed: "★★", blurb: "Warm light"),
        placeID: copy.id, listID: list.id, now: now, in: db)
      let keptVisit = PlaceVisit(id: UUID(), placeID: kept.id, day: now.addingTimeInterval(-86_400), createdAt: now)
      try PlaceOperations.logVisit(keptVisit, in: db)
      try PlaceOperations.logVisit(PlaceVisit(id: UUID(), placeID: copy.id, day: now, createdAt: now), in: db)
      let stay = Stay(id: UUID(), householdID: household.id, arrivesOn: now, departure: .open)
      try Stay.insert { Stay.Draft(stay) }.execute(db)
      let stayID = stay.id
      let pin = StayPlanItem(id: StayPlanItem.id(stayID: stayID, placeID: copy.id), stayID: stayID,
        placeID: copy.id, createdAt: now, updatedAt: now)
      try StayPlanItem.insert { StayPlanItem.Draft(pin) }.execute(db)
      let preview = try PlaceOperations.mergePreview(copy.id, into: kept.id, in: db)
      #expect(preview.lists.count == 1)
      #expect(preview.visits == 1)
      try PlaceOperations.merge(copy.id, into: kept.id, now: now, in: db)
      let saved = try #require(try Place.find(kept.id).fetchOne(db))
      #expect(saved.mapItemIdentifier == "lantern")
      #expect(saved.standing == .tried(.ourPlace))
      #expect(try Place.find(copy.id).fetchOne(db) == nil)
      let entry = try #require(try PlaceListEntry.find(PlaceListEntry.id(listID: list.id, placeID: kept.id)).fetchOne(db))
      #expect(entry.ratingAsListed == "★★")
      #expect(entry.blurb == "Warm light")
      #expect(try PlaceVisit.where { $0.placeID.eq(kept.id) }.fetchAll(db).count == 2)
      #expect(try StayPlanItem.find(StayPlanItem.id(stayID: stayID, placeID: kept.id)).fetchOne(db) != nil)
    }
  }

  @Test func rejectsInvalidMergesAndBlankEntries() async throws {
    let household = Household(id: UUID())
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let place = try PlaceOperations.add(MapPlace(id: UUID(), name: "Cafe", latitude: 40.7, longitude: -73.9),
        kind: .coffee, householdID: household.id, in: db)
      #expect(throws: PlaceOperations.MergeError.samePlace) {
        try PlaceOperations.merge(place.id, into: place.id, now: .now, in: db)
      }
      #expect(throws: PlaceOperations.MergeError.missingPlace) {
        try PlaceOperations.merge(UUID(), into: place.id, now: .now, in: db)
      }
      let list = try PlaceListOperations.importList(householdID: household.id, listID: UUID(), title: "Cafes",
        publisher: nil, pageURL: "https://example.com/cafes", entries: [], now: .now, ids: UUID.init, in: db).list
      #expect(throws: PlaceListEntryError.blankName) {
        try PlaceListOperations.addEntry(.init(nameAsListed: "  "), placeID: place.id, listID: list.id, now: .now, in: db)
      }
    }
  }
}
