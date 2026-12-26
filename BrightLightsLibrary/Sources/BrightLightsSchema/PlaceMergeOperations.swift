import Foundation
import SQLiteData

extension PlaceOperations {
  public enum MergeError: Error { case samePlace, missingPlace, differentHouseholds }

  public static func merge(_ copyID: UUID, into keptID: UUID, now: Date, in db: Database) throws {
    guard copyID != keptID else { throw MergeError.samePlace }
    guard let copy = try Place.find(copyID).fetchOne(db), var kept = try Place.find(keptID).fetchOne(db)
    else { throw MergeError.missingPlace }
    guard copy.householdID == kept.householdID else { throw MergeError.differentHouseholds }
    func filled(_ current: String?, _ other: String?) -> String? {
      guard let current, !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return other }
      return current
    }
    kept.address = filled(kept.address, copy.address)
    kept.mapItemIdentifier = filled(kept.mapItemIdentifier, copy.mapItemIdentifier)
    let takesWebsite = filled(kept.websiteURL, nil) == nil && filled(copy.websiteURL, nil) != nil
    if takesWebsite { kept.websiteURL = copy.websiteURL }
    var facts = kept.facts.fillingMissing(from: copy.facts)
    if takesWebsite { facts.dossier.sources.websiteURL = copy.facts.dossier.sources.websiteURL }
    kept.facts = facts
    if kept.hours == nil { kept.hours = copy.hours; kept.hoursCheckedAt = copy.hoursCheckedAt }
    kept.meals = Meals(kept.meals.values.union(copy.meals.values))
    let keptNote = kept.note?.trimmingCharacters(in: .whitespacesAndNewlines)
    let copyNote = copy.note?.trimmingCharacters(in: .whitespacesAndNewlines)
    if keptNote?.isEmpty != false { kept.note = copy.note }
    else if let copyNote, !copyNote.isEmpty, keptNote != copyNote { kept.note = "\(kept.note ?? "")\n\n\(copy.note ?? "")" }
    if case .toTry = kept.standing, case .toTry = copy.standing {} else if case .toTry = kept.standing {
      kept.standing = copy.standing
      kept.authorID = copy.authorID
    }
    kept.triesForTableSince = [kept.triesForTableSince, copy.triesForTableSince].compactMap { $0 }.min()
    kept.updatedAt = now
    try Place.upsert { Place.Draft(kept) }.execute(db)
    try moveVisitsAndPictures(copyID, to: keptID, in: db)
    try moveLabels(copyID, to: keptID, in: db)
    try moveEntriesAndPins(copyID, to: keptID, now: now, in: db)
    try moveOutcomes(copyID, to: keptID, in: db)
    try deletePlace(copyID, in: db)
  }

  private static func moveVisitsAndPictures(_ copyID: UUID, to keptID: UUID, in db: Database) throws {
    for var visit in try PlaceVisit.where({ $0.placeID.eq(copyID) }).fetchAll(db) {
      visit.placeID = keptID
      try PlaceVisit.upsert { PlaceVisit.Draft(visit) }.execute(db)
    }
    let existingImages = try PlaceImage.where { $0.placeID.eq(keptID) }.fetchAll(db)
    let offset = (existingImages.map(\.position).max() ?? -1) + 1
    let copyImages: [PlaceImage] = try PlaceImage.where { $0.placeID.eq(copyID) }.fetchAll(db)
    let images = copyImages.sorted { (left: PlaceImage, right: PlaceImage) -> Bool in
      if left.position == right.position { return left.id.uuidString < right.id.uuidString }
      return left.position < right.position
    }
    for (index, image) in images.enumerated() {
      var moved = image
      moved.placeID = keptID; moved.position = offset + index
      try PlaceImage.upsert { PlaceImage.Draft(moved) }.execute(db)
    }
  }

  /// The copy's labels that come along. Its Neighborhood stays behind when the kept place has one.
  private static func labelsToMove(_ copyID: UUID, to keptID: UUID, in db: Database) throws -> [PlaceLabelAssignment] {
    let neighborhoodFacets = Set(try PlaceFacet.where { $0.seedKey.eq(PlaceFacetSeed.neighborhood) }.fetchAll(db).map(\.id))
    let neighborhoods = Set(try PlaceLabel.fetchAll(db).filter { label in
      label.facetID.map(neighborhoodFacets.contains) ?? false
    }.map(\.id))
    let kept = try PlaceLabelAssignment.where { $0.placeID.eq(keptID) }.fetchAll(db)
    let copied = try PlaceLabelAssignment.where { $0.placeID.eq(copyID) }.fetchAll(db)
    guard kept.contains(where: { neighborhoods.contains($0.labelID) }) else { return copied }
    return copied.filter { !neighborhoods.contains($0.labelID) }
  }

  private static func moveLabels(_ copyID: UUID, to keptID: UUID, in db: Database) throws {
    for assignment in try labelsToMove(copyID, to: keptID, in: db) {
      let id = PlaceLabelAssignment.id(placeID: keptID, labelID: assignment.labelID)
      if try PlaceLabelAssignment.find(id).fetchOne(db) == nil {
        let moved = PlaceLabelAssignment(id: id, placeID: keptID, labelID: assignment.labelID,
          authorID: assignment.authorID, createdAt: assignment.createdAt)
        try PlaceLabelAssignment.insert { PlaceLabelAssignment.Draft(moved) }.execute(db)
      }
    }
    try PlaceLabelAssignment.where { $0.placeID.eq(copyID) }.delete().execute(db)
  }

  private static func moveEntriesAndPins(_ copyID: UUID, to keptID: UUID, now: Date, in db: Database) throws {
    for entry in try PlaceListEntry.where({ $0.placeID.eq(copyID) }).fetchAll(db) {
      let id = PlaceListEntry.id(listID: entry.listID, placeID: keptID)
      let moved: PlaceListEntry
      if let current = try PlaceListEntry.find(id).fetchOne(db) {
        moved = .coalesced(keeping: current, with: entry, id: id, listID: entry.listID, placeID: keptID, updatedAt: now)
      } else {
        moved = PlaceListEntry(id: id, listID: entry.listID, placeID: keptID, rank: entry.rank,
          nameAsListed: entry.nameAsListed, ratingAsListed: entry.ratingAsListed, detailsAsListed: entry.detailsAsListed,
          addressAsListed: entry.addressAsListed, blurb: entry.blurb, firstSeenOn: entry.firstSeenOn,
          leftOn: entry.leftOn, createdAt: entry.createdAt, updatedAt: now, mentions: entry.mentions, pageURL: entry.pageURL)
      }
      try PlaceListEntry.upsert { PlaceListEntry.Draft(moved) }.execute(db)
      try PlaceListEntry.find(entry.id).delete().execute(db)
    }
    for item in try StayPlanItem.where({ $0.placeID.eq(copyID) }).fetchAll(db) {
      let id = StayPlanItem.id(stayID: item.stayID, placeID: keptID)
      let keptOutcome = try TableOutcome.find(TableOutcome.id(stayID: item.stayID, placeID: keptID)).fetchOne(db)?.outcome
      let copyOutcome = try TableOutcome.find(TableOutcome.id(stayID: item.stayID, placeID: copyID)).fetchOne(db)?.outcome
      if keptOutcome == .skipped {
        try StayPlanItem.find(item.id).delete().execute(db)
        continue
      }
      var moved = try StayPlanItem.find(id).fetchOne(db) ?? StayPlanItem(id: id, stayID: item.stayID,
        placeID: keptID, authorID: item.authorID, createdAt: item.createdAt, updatedAt: now)
      if keptOutcome == nil, copyOutcome == .booked, item.day != nil {
        // The copy's booking is the one that moves, so its night does too.
        moved.day = item.day; moved.meal = item.meal
      } else {
        moved.day = moved.day ?? item.day; moved.meal = moved.meal ?? item.meal
      }
      moved.updatedAt = now
      try StayPlanItem.upsert { StayPlanItem.Draft(moved) }.execute(db)
      try StayPlanItem.find(item.id).delete().execute(db)
    }
  }

  private static func moveOutcomes(_ copyID: UUID, to keptID: UUID, in db: Database) throws {
    for outcome in try TableOutcome.where({ $0.placeID.eq(copyID) }).fetchAll(db) {
      let id = TableOutcome.id(stayID: outcome.stayID, placeID: keptID)
      if try TableOutcome.find(id).fetchOne(db) == nil {
        let moved = TableOutcome(id: id, stayID: outcome.stayID, placeID: keptID, outcome: outcome.outcome,
          authorID: outcome.authorID, createdAt: outcome.createdAt, updatedAt: outcome.updatedAt)
        try TableOutcome.insert { TableOutcome.Draft(moved) }.execute(db)
      }
      if try TableOutcome.find(id).fetchOne(db)?.outcome == .skipped {
        try StayPlanOperations.remove(placeID: keptID, from: outcome.stayID, in: db)
      }
      try TableOutcome.find(outcome.id).delete().execute(db)
    }
  }

  public struct MergePreview: Equatable, Sendable {
    public var lists: [String]
    public var visits: Int
    public var labels: Int
    public var pictures: Int
    public var stays: Int
  }

  public static func mergePreview(_ copyID: UUID, into keptID: UUID, in db: Database) throws -> MergePreview {
    let entries = try PlaceListEntry.where { $0.placeID.eq(copyID) }.fetchAll(db)
    let lists = try PlaceList.fetchAll(db)
    return MergePreview(lists: entries.compactMap { entry in
      lists.first { $0.id == entry.listID }.map { PlaceListShortName.value(for: $0) }
    }.sorted(), visits: try PlaceVisit.where { $0.placeID.eq(copyID) }.fetchAll(db).count,
      labels: try labelsToMove(copyID, to: keptID, in: db).count,
      pictures: try PlaceImage.where { $0.placeID.eq(copyID) }.fetchAll(db).count,
      stays: try StayPlanItem.where { $0.placeID.eq(copyID) }.fetchAll(db).count)
  }

}
