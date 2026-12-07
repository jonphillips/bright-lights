import BrightLightsSchema
import Foundation
import ImagingKit
import MapPlacesKit
import SQLiteData

public enum PlaceStagingOperations {
  public struct Result: Sendable, Equatable { public var importedCount: Int; public var skippedCount: Int }

  /// Applies the person's review in one write. Images are processed before this method is called.
  public static func importStaged(_ contract: BLPlacesContract, matches: [ListMatch], skipped: Set<Int>,
    acceptedLabels: [Int: [BLPlacesContract.Label]], images: [Int: ProcessedImage], been: Set<Int>,
    householdID: UUID, authorID: UUID?, now: Date, ids: () -> UUID, in db: Database) throws -> Result {
    let facets = try PlaceFacet.where { $0.householdID.eq(householdID) }.fetchAll(db)
    var createdLabels: [String: UUID] = [:]
    var imported = 0
    var skippedCount = 0
    for (index, incoming) in contract.places.enumerated() {
      if skipped.contains(index) { skippedCount += 1; continue }
      guard matches.indices.contains(index), case let .matched(mapPlace) = matches[index] else { continue }
      let existing = try existingPlace(for: mapPlace, householdID: householdID, in: db)
      let place: Place
      if let existing {
        place = existing
      } else {
        let kind = mapPlace.pointOfInterestCategory.flatMap(PlaceKind.init(rawValue:)) ?? .other
        let standing: PlaceStanding = been.contains(index) ? .tried(nil) : .toTry(.someday)
        let created = Place(id: ids(), householdID: householdID, name: mapPlace.name,
          latitude: mapPlace.latitude, longitude: mapPlace.longitude, address: mapPlace.address,
          mapItemIdentifier: mapPlace.mapItemIdentifier, websiteURL: mapPlace.url ?? incoming.website,
          kind: kind, standing: standing, authorID: authorID, createdAt: now, updatedAt: now)
        try Place.insert { Place.Draft(created) }.execute(db)
        place = created
      }
      for requested in acceptedLabels[index, default: []] {
        let facet = requested.facet.flatMap { name in
          facets.first { PlaceLabel.normalized($0.name) == PlaceLabel.normalized(name) }
        }
        let facetID = facet?.id
        let key = "\(facetID?.uuidString ?? "none")|\(PlaceLabel.normalized(requested.label))"
        let labelID: UUID
        if let existing = try PlaceLabel.where({ $0.householdID.eq(householdID) && $0.facetID.eq(facetID) })
          .fetchAll(db).first(where: { PlaceLabel.normalized($0.name) == PlaceLabel.normalized(requested.label) }) {
          labelID = existing.id
        } else if let cached = createdLabels[key] {
          labelID = cached
        } else {
          let label = try PlaceLabelOperations.createLabel(name: requested.label, facetID: facetID,
            householdID: householdID, now: now, id: ids, in: db)
          labelID = label.id
          createdLabels[key] = labelID
        }
        if facet?.seedKey == .neighborhood {
          let assignedIDs = Set(try PlaceLabelAssignment.where { $0.placeID.eq(place.id) }.fetchAll(db).map(\.labelID))
          let neighborhoodIDs = try PlaceLabel.where { $0.householdID.eq(householdID) && $0.facetID.eq(facetID) }
            .fetchAll(db).map(\.id)
          if !assignedIDs.isDisjoint(with: neighborhoodIDs) { continue }
        }
        try PlaceLabelOperations.assign(labelID: labelID, to: place.id, authorID: authorID, now: now, in: db)
      }
      if let image = images[index], try PlaceImageOperations.images(for: place.id, in: db).count < PlaceImageOperations.limit {
        try PlaceImageOperations.add(image, to: place.id, source: .chat, sourceURL: incoming.image_page,
          now: now, id: ids(), in: db)
      }
      imported += 1
    }
    return Result(importedCount: imported, skippedCount: skippedCount)
  }

  private static func existingPlace(for mapPlace: MapPlace, householdID: UUID, in db: Database) throws -> Place? {
    if let identifier = mapPlace.mapItemIdentifier {
      let candidates = try Place.where { $0.mapItemIdentifier.eq(identifier) }.fetchAll(db)
      if let match = candidates.first(where: { $0.householdID == householdID }) { return match }
    }
    guard let match = try Place.find(mapPlace.id).fetchOne(db), match.householdID == householdID else { return nil }
    return match
  }
}
