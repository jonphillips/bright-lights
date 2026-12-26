import BrightLightsSchema
import CustomDump
import Dependencies
import DependenciesTestSupport
import Foundation
import ImagingKit
import MapPlacesKit
import SQLiteData
import Testing

@Suite(.serialized, .dependencies { try $0.bootstrapBrightLightsDatabase() })
struct ListCleanupTests {
  @Dependency(\.defaultDatabase) var database
  private let early = Date(timeIntervalSince1970: 1_800_000_000)
  private var late: Date { early.addingTimeInterval(86_400) }

  private func entry(_ name: String, date: Date, left: Date? = nil, rank: Int? = nil,
    rating: String? = nil, details: String? = nil, address: String? = nil, blurb: String? = nil,
    page: String? = nil, mentions: Int? = nil) -> PlaceListEntry {
    PlaceListEntry(id: UUID(), listID: UUID(), placeID: UUID(), rank: rank, nameAsListed: name,
      ratingAsListed: rating, detailsAsListed: details, addressAsListed: address, blurb: blurb,
      firstSeenOn: date, leftOn: left, createdAt: date, updatedAt: date, mentions: mentions, pageURL: page)
  }

  @Test func coalescingKeepsCurrentValuesAndFillsGaps() {
    let current = entry("Current", date: late, left: late, rank: 2, rating: "★", details: "Current details",
      address: "Current address", blurb: "Current blurb", page: "current", mentions: 2)
    let other = entry("Other", date: early, left: early, rank: 3, rating: "★★", details: "Other details",
      address: "Other address", blurb: "Other blurb", page: "other", mentions: 4)
    let merged = PlaceListEntry.coalesced(keeping: current, with: other, id: current.id,
      listID: current.listID, placeID: current.placeID, updatedAt: late)
    #expect(merged.nameAsListed == "Current")
    #expect(merged.rank == 2)
    #expect(merged.ratingAsListed == "★")
    #expect(merged.detailsAsListed == "Current details")
    #expect(merged.addressAsListed == "Current address")
    #expect(merged.blurb == "Current blurb")
    #expect(merged.pageURL == "current")
    #expect(merged.firstSeenOn == early)
    #expect(merged.leftOn == early)
    #expect(merged.mentions == 4)

    let empty = entry("Empty", date: late)
    let filled = PlaceListEntry.coalesced(keeping: empty, with: other, id: empty.id,
      listID: empty.listID, placeID: empty.placeID, updatedAt: late)
    #expect(filled.nameAsListed == "Empty")
    #expect(filled.rank == 3)
    #expect(filled.ratingAsListed == "★★")
    #expect(filled.detailsAsListed == "Other details")
    #expect(filled.addressAsListed == "Other address")
    #expect(filled.blurb == "Other blurb")
    #expect(filled.pageURL == nil) // The current entry belongs to the main page.
    #expect(filled.leftOn == nil)
    let zero = entry("Zero", date: early, mentions: 0)
    let noMentions = PlaceListEntry.coalesced(keeping: empty, with: zero, id: empty.id,
      listID: empty.listID, placeID: empty.placeID, updatedAt: late)
    #expect(noMentions.mentions == nil)
  }

  @Test func pagesAreUniqueAndOrderedByFirstSeen() {
    let list = PlaceList(id: UUID(), householdID: UUID(), title: "Guide", pageURL: "https://example.com/a/",
      importedAt: early, createdAt: early, updatedAt: early)
    let b = entry("B", date: early, page: "https://example.com/b/?tracking=1")
    let c = entry("C", date: late, page: "https://example.com/c")
    let duplicate = entry("B again", date: late, page: "https://example.com/b")
    expectNoDifference(PlaceListPages.pages(of: list, entries: [c, duplicate, b]),
      ["https://example.com/a", "https://example.com/b", "https://example.com/c"])
  }

  @Test func fullMergePreservesAssociationsAndJoinsEntries() async throws {
    let household = Household(id: UUID())
    let now = early
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      let kept = Place(id: UUID(), householdID: household.id, name: "Lantern Room", latitude: 40.7, longitude: -73.9,
        standing: .tried(.ourPlace), note: "Kept note", createdAt: now, updatedAt: now)
      let copy = Place(id: UUID(), householdID: household.id, name: "The Lantern Room", latitude: 40.7, longitude: -73.9,
        mapItemIdentifier: "lantern", standing: .toTry(.someday), note: "Copy note", createdAt: now, updatedAt: now)
      try Place.insert { [kept, copy].map(Place.Draft.init) }.execute(db)
      let list = PlaceList(id: UUID(), householdID: household.id, title: "Glow Guide", shortName: "Glow",
        pageURL: "https://example.com/glow", importedAt: now, createdAt: now, updatedAt: now)
      try PlaceList.insert { PlaceList.Draft(list) }.execute(db)
      let keptEntry = PlaceListEntry(id: PlaceListEntry.id(listID: list.id, placeID: kept.id), listID: list.id,
        placeID: kept.id, rank: nil, nameAsListed: "Lantern Room", firstSeenOn: now, leftOn: now, createdAt: now, updatedAt: now)
      let copyEntry = PlaceListEntry(id: PlaceListEntry.id(listID: list.id, placeID: copy.id), listID: list.id,
        placeID: copy.id, rank: 1, nameAsListed: "The Lantern Room", ratingAsListed: "★★", blurb: "Warm light",
        firstSeenOn: now, createdAt: now, updatedAt: now)
      try PlaceListEntry.insert { [keptEntry, copyEntry].map(PlaceListEntry.Draft.init) }.execute(db)
      let wine = PlaceLabel(id: UUID(), householdID: household.id, name: "Wine", createdAt: now, updatedAt: now)
      let lateLabel = PlaceLabel(id: UUID(), householdID: household.id, name: "Late", createdAt: now, updatedAt: now)
      try PlaceLabel.insert { [wine, lateLabel].map(PlaceLabel.Draft.init) }.execute(db)
      for (placeID, labelID) in [(kept.id, wine.id), (copy.id, wine.id), (copy.id, lateLabel.id)] {
        let assignment = PlaceLabelAssignment(id: PlaceLabelAssignment.id(placeID: placeID, labelID: labelID),
          placeID: placeID, labelID: labelID, createdAt: now)
        try PlaceLabelAssignment.insert { PlaceLabelAssignment.Draft(assignment) }.execute(db)
      }
      let image = ProcessedImage(display: Data([1]), thumbnail: Data([2]), width: 1, height: 1)
      try PlaceImageOperations.add(image, to: kept.id, source: .photos, now: now, id: UUID(), in: db)
      try PlaceImageOperations.add(image, to: copy.id, source: .photos, now: now, id: UUID(), in: db)
      for _ in 0..<2 { try PlaceOperations.logVisit(PlaceVisit(id: UUID(), placeID: kept.id, day: now), in: db) }
      let stay = Stay(id: UUID(), householdID: household.id, arrivesOn: now, departure: .open)
      try Stay.insert { Stay.Draft(stay) }.execute(db)
      _ = try StayPlanOperations.pin(placeID: copy.id, to: stay.id, day: now, meal: .dinner, now: now, in: db)
      let preview = try PlaceOperations.mergePreview(copy.id, into: kept.id, in: db)
      #expect(preview.lists == ["Glow"])
      #expect(preview.visits == 0)
      #expect(preview.labels == 2)
      #expect(preview.pictures == 1)
      #expect(preview.stays == 1)
      try PlaceOperations.merge(copy.id, into: kept.id, now: now, in: db)
      let saved = try #require(try Place.find(kept.id).fetchOne(db))
      #expect(saved.note == "Kept note\n\nCopy note")
      #expect(saved.standing == .tried(.ourPlace))
      #expect(saved.mapItemIdentifier == "lantern")
      let entries = try PlaceListEntry.where { $0.placeID.eq(kept.id) }.fetchAll(db)
      let joined = try #require(entries.first)
      #expect(entries.count == 1)
      #expect(joined.id == keptEntry.id)
      #expect(joined.nameAsListed == "The Lantern Room")
      #expect(joined.ratingAsListed == "★★")
      #expect(joined.leftOn == nil)
      let labels = try PlaceLabelAssignment.where { $0.placeID.eq(kept.id) }.fetchAll(db)
      #expect(Set(labels.map(\.labelID)) == [wine.id, lateLabel.id])
      #expect(labels.count == 2)
      #expect(try PlaceImageOperations.images(for: kept.id, in: db).map(\.position) == [0, 1])
      #expect(try PlaceVisit.where { $0.placeID.eq(kept.id) }.fetchAll(db).count == 2)
      #expect(try StayPlanItem.find(StayPlanItem.id(stayID: stay.id, placeID: kept.id)).fetchOne(db)?.meal == .dinner)
      #expect(try Place.find(copy.id).fetchOne(db) == nil)
      #expect(try PlaceListEntry.where { $0.placeID.eq(copy.id) }.fetchAll(db).isEmpty)
      #expect(try PlaceLabelAssignment.where { $0.placeID.eq(copy.id) }.fetchAll(db).isEmpty)
      #expect(try PlaceImage.where { $0.placeID.eq(copy.id) }.fetchAll(db).isEmpty)
      #expect(try PlaceVisit.where { $0.placeID.eq(copy.id) }.fetchAll(db).isEmpty)
      #expect(try StayPlanItem.where { $0.placeID.eq(copy.id) }.fetchAll(db).isEmpty)
    }
  }

  @Test func mergeStandingNotesAndInvalidHouseholds() async throws {
    let first = Household(id: UUID()), second = Household(id: UUID())
    let now = early
    try await database.write { db in
      try Household.insert { [first, second].map(Household.Draft.init) }.execute(db)
      let kept = Place(id: UUID(), householdID: first.id, name: "Kept", latitude: 40, longitude: -73,
        note: " ", createdAt: now, updatedAt: now)
      let copy = Place(id: UUID(), householdID: first.id, name: "Copy", latitude: 40, longitude: -73,
        standing: .notForUs, note: "Copy note", createdAt: now, updatedAt: now)
      let outsider = Place(id: UUID(), householdID: second.id, name: "Outside", latitude: 40, longitude: -73,
        createdAt: now, updatedAt: now)
      try Place.insert { [kept, copy, outsider].map(Place.Draft.init) }.execute(db)
      #expect(throws: PlaceOperations.MergeError.differentHouseholds) {
        try PlaceOperations.merge(outsider.id, into: kept.id, now: now, in: db)
      }
      #expect(throws: PlaceOperations.MergeError.samePlace) {
        try PlaceOperations.merge(kept.id, into: kept.id, now: now, in: db)
      }
      #expect(throws: PlaceOperations.MergeError.missingPlace) {
        try PlaceOperations.merge(UUID(), into: kept.id, now: now, in: db)
      }
      #expect(try Place.find(kept.id).fetchOne(db) == kept)
      #expect(try Place.find(copy.id).fetchOne(db) == copy)
      #expect(try Place.find(outsider.id).fetchOne(db) == outsider)
      try PlaceOperations.merge(copy.id, into: kept.id, now: now, in: db)
      #expect(try Place.find(kept.id).fetchOne(db)?.standing == .notForUs)
      #expect(try Place.find(kept.id).fetchOne(db)?.note == "Copy note")
    }
  }
}
