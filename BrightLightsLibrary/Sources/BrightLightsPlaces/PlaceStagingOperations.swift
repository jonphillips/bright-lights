import BrightLightsSchema
import Foundation
import ImagingKit
import MapPlacesKit
import SQLiteData

public enum PlaceStagingOperations {
  public struct Result: Sendable, Equatable {
    public var importedCount: Int
    public var skippedCount: Int
    public var savedPlaceIDs: [Int: UUID]
  }

  /// Applies the person's review in one write. Images are processed before this method is called.
  public static func importStaged(_ contract: BLPlacesContract, matches: [ListMatch], skipped: Set<Int>,
    addNeighborhoods: Bool = false,
    acceptedLabels: [Int: [BLPlacesContract.Label]], images: [Int: ProcessedImage], been: Set<Int>,
    householdID: UUID, authorID: UUID?, now: Date, ids: () -> UUID, in db: Database) throws -> Result {
    let facets = try PlaceFacet.where { $0.householdID.eq(householdID) }.fetchAll(db)
    var labels = try PlaceLabel.where { $0.householdID.eq(householdID) }.fetchAll(db)
    let neighborhoodFacet = facets.first { $0.seedKey == .neighborhood }
    let neighborhoodLabelIDs = Set(labels.filter { $0.facetID == neighborhoodFacet?.id }.map(\.id))
    let assignments = try PlaceLabelAssignment.fetchAll(db)
    var placesWithNeighborhood = Set(assignments.filter { neighborhoodLabelIDs.contains($0.labelID) }.map(\.placeID))
    var createdLabels: [String: UUID] = [:]
    var imported = 0
    var skippedCount = 0
    var savedPlaceIDs: [Int: UUID] = [:]
    for (index, incoming) in contract.places.enumerated() {
      if skipped.contains(index) { skippedCount += 1; continue }
      guard matches.indices.contains(index), case let .matched(mapPlace) = matches[index] else { continue }
      let existing = try existingPlace(for: mapPlace, householdID: householdID, in: db)
      let place: Place
      if let existing {
        place = existing
        if been.contains(index), case .toTry = existing.standing {
          try PlaceOperations.setStanding(.tried(nil), authorID: authorID, now: now, for: existing.id, in: db)
        }
      } else {
        let kind = PlaceKind(pointOfInterestCategory: mapPlace.pointOfInterestCategory)
        let standing: PlaceStanding = been.contains(index) ? .tried(nil) : .toTry(.someday)
        let created = Place(id: ids(), householdID: householdID, name: mapPlace.name,
          latitude: mapPlace.latitude, longitude: mapPlace.longitude, address: mapPlace.address,
          mapItemIdentifier: mapPlace.mapItemIdentifier, websiteURL: mapPlace.url ?? incoming.website,
          kind: kind, standing: standing, authorID: authorID, createdAt: now, updatedAt: now)
        try Place.insert { Place.Draft(created) }.execute(db)
        place = created
      }
      savedPlaceIDs[index] = place.id
      if addNeighborhoods, let neighborhoodFacet, !placesWithNeighborhood.contains(place.id),
        let name = NYCNeighborhoods.name(at: place.latitude, longitude: place.longitude) {
        let labelID = try labelID(for: name, facetID: neighborhoodFacet.id, householdID: householdID,
          labels: &labels, createdLabels: &createdLabels, now: now, ids: ids, in: db)
        try PlaceLabelOperations.assign(labelID: labelID, to: place.id, authorID: authorID, now: now, in: db)
        placesWithNeighborhood.insert(place.id)
      }
      for requested in acceptedLabels[index, default: []] {
        let facet = requested.facet.flatMap { name in
          facets.first { PlaceLabel.normalized($0.name) == PlaceLabel.normalized(name) }
        }
        let facetID = facet?.id
        if facet?.seedKey == .neighborhood, placesWithNeighborhood.contains(place.id) { continue }
        let labelID = try labelID(for: requested.label, facetID: facetID, householdID: householdID,
          labels: &labels, createdLabels: &createdLabels, now: now, ids: ids, in: db)
        try PlaceLabelOperations.assign(labelID: labelID, to: place.id, authorID: authorID, now: now, in: db)
        if facet?.seedKey == .neighborhood {
          placesWithNeighborhood.insert(place.id)
        }
      }
      if let image = images[index], try PlaceImageOperations.images(for: place.id, in: db).count < PlaceImageOperations.limit {
        try PlaceImageOperations.add(image, to: place.id, source: .chat, sourceURL: incoming.image_page,
          now: now, id: ids(), in: db)
      }
      imported += 1
    }
    return Result(importedCount: imported, skippedCount: skippedCount, savedPlaceIDs: savedPlaceIDs)
  }

  private static func existingPlace(for mapPlace: MapPlace, householdID: UUID, in db: Database) throws -> Place? {
    if let identifier = mapPlace.mapItemIdentifier {
      let candidates = try Place.where { $0.mapItemIdentifier.eq(identifier) }.fetchAll(db)
      if let match = candidates.first(where: { $0.householdID == householdID }) { return match }
    }
    guard let match = try Place.find(mapPlace.id).fetchOne(db), match.householdID == householdID else { return nil }
    return match
  }

  private static func labelID(for name: String, facetID: UUID?, householdID: UUID,
    labels: inout [PlaceLabel], createdLabels: inout [String: UUID], now: Date,
    ids: () -> UUID, in db: Database) throws -> UUID {
    let normalized = PlaceLabel.normalized(name)
    if let existing = labels.first(where: {
      $0.facetID == facetID && PlaceLabel.normalized($0.name) == normalized
    }) { return existing.id }
    let key = "\(facetID?.uuidString ?? "none")|\(normalized)"
    if let cached = createdLabels[key] { return cached }
    let created = try PlaceLabelOperations.createLabel(name: name, facetID: facetID,
      householdID: householdID, now: now, id: ids, in: db)
    labels.append(created)
    createdLabels[key] = created.id
    return created.id
  }
}
