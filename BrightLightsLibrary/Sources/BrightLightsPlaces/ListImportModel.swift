import BrightLightsExtraction
import BrightLightsSchema
import Dependencies
import Foundation
import MapPlacesKit
import Observation

@MainActor
@Observable
public final class ListImportModel {
  public enum NeighborhoodLookup: Equatable, Sendable { case name(String); case none }
  public enum Destination: Identifiable, Equatable {
    case search(UUID)
    case chooseLabels(UUID)
    case error(String)
    public var id: String { switch self { case let .search(id): "search-\(id)"; case .chooseLabels: "labels"; case .error: "error" } }
  }
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  @ObservationIgnored @Dependency(\.date.now) private var dateNow

  public private(set) var incoming: IncomingPlaces
  public let rung: ListExtractionResult.Rung
  public let ratingsFromText: Bool
  public let extractionWarnings: [String]
  public var title: String
  public var publisher: String
  public var addNeighborhoods = true
  public private(set) var labelIDs: Set<UUID> = []
  public private(set) var updatingList: PlaceList?
  public private(set) var isImporting = false
  public private(set) var destination: Destination?
  private let pageURL: String
  private var preparedEntries: [PlaceListEntry] = []
  private var preparedPlaces: [Place] = []
  private var neighborhoodByRowID: [UUID: NeighborhoodLookup] = [:]
  @ObservationIgnored private var neighborhoodByCoordinate: [String: NeighborhoodLookup] = [:]

  public var rowsForReview: [IncomingPlaceRow] {
    incoming.orderedRows.filter { updatingList == nil || $0.existingListEntry == nil }
  }
  public var leftEntries: [PlaceListEntry] {
    guard let updatingList else { return [] }
    let referencedIDs = Set(incoming.rows.compactMap { row -> UUID? in
      guard let place = row.matchedPlace else { return nil }
      if let id = row.savedPlaceID { return id }
      if preparedPlaces.contains(where: { $0.id == place.id }) { return place.id }
      if let mapID = place.mapItemIdentifier {
        return preparedPlaces.first(where: { $0.mapItemIdentifier == mapID })?.id
      }
      return nil
    })
    let existingEntryIDs = Set(incoming.rows.compactMap { row in
      row.matchedPlace == nil ? nil : row.existingListEntry?.id
    })
    return preparedEntries.filter {
      $0.listID == updatingList.id && $0.leftOn == nil
        && !existingEntryIDs.contains($0.id) && !referencedIDs.contains($0.placeID)
    }.sorted { ($0.rank ?? Int.max, $0.nameAsListed) < ($1.rank ?? Int.max, $1.nameAsListed) }
  }
  public var knownUpdateCount: Int { incoming.rows.filter { $0.existingListEntry != nil }.count }
  public var importButtonTitle: String {
    guard updatingList != nil else { return "Import \(incoming.writeCount)" }
    let changeCount = rowsForReview.count + leftEntries.count
    return changeCount == 0 ? "Update" : "Update \(changeCount)"
  }

  public init(extraction: ListExtractionResult, matching: ListMatchingResult, pageURL: String) {
    self.pageURL = pageURL
    rung = extraction.rung
    ratingsFromText = extraction.ratingsFromText
    extractionWarnings = extraction.warnings
    title = extraction.title ?? ""
    publisher = extraction.publisher ?? ""
    let rows = extraction.entries.enumerated().map { index, entry in
      let match: IncomingPlaceMatch = matching.matches.indices.contains(index)
        ? Self.incomingMatch(matching.matches[index], foundAt: matching.foundAt.indices.contains(index) ? matching.foundAt[index] : nil)
        : .notFound
      return IncomingPlaceRow(entry: entry, match: match)
    }
    incoming = IncomingPlaces(origin: .list(pageURL: pageURL, title: extraction.title,
      publisher: extraction.publisher, updating: nil), rows: rows)
    cacheNeighborhoods()
  }

  public func neighborhoodName(for rowID: UUID) -> String? {
    guard case let .name(name)? = neighborhoodByRowID[rowID] else { return nil }
    return name
  }

  /// The map's name for any point, looked up once. A saved place's stored point can differ from its
  /// Apple Maps match's, and the write looks up the stored one, so the preview has to as well.
  public func neighborhoodName(at latitude: Double, longitude: Double) -> String? {
    let key = "\(latitude)|\(longitude)"
    let lookup = neighborhoodByCoordinate[key] ?? {
      let found = NYCNeighborhoods.name(at: latitude, longitude: longitude).map(NeighborhoodLookup.name) ?? .none
      neighborhoodByCoordinate[key] = found
      return found
    }()
    guard case let .name(name) = lookup else { return nil }
    return name
  }

  public func placesForLabelPreview(householdID: UUID) -> [Place] {
    var seen = Set<String>()
    var result: [Place] = []
    for row in rowsForReview {
      guard let matched = row.matchedPlace else { continue }
      let prepared = row.savedPlaceID.flatMap { id in preparedPlaces.first { $0.id == id } }
        ?? matched.mapItemIdentifier.flatMap { mapID in preparedPlaces.first { $0.mapItemIdentifier == mapID } }
      let savedID = row.savedPlaceID ?? prepared?.id
      let identity: String
      if let savedID { identity = "saved:\(savedID.uuidString)" }
      else if let mapID = matched.mapItemIdentifier { identity = "map:\(mapID)" }
      else { identity = "row:\(row.id.uuidString)" }
      guard seen.insert(identity).inserted else { continue }
      if let prepared { result.append(prepared) }
      else {
        result.append(Place(id: savedID ?? matched.id, householdID: householdID, name: matched.name,
          latitude: matched.latitude, longitude: matched.longitude, address: matched.address,
          mapItemIdentifier: matched.mapItemIdentifier))
      }
    }
    return result
  }

  public func prepareReimport(lists: [PlaceList], entries: [PlaceListEntry], places: [Place]) {
    preparedEntries = entries
    preparedPlaces = places
    let canonical = PlaceListPageIdentity.canonical(pageURL)
    guard let list = lists.filter({ PlaceListPageIdentity.canonical($0.pageURL) == canonical })
      .sorted(by: PlaceList.order).first else { return }
    updatingList = list
    title = list.title
    publisher = list.publisher ?? ""
    let oldEntries = entries.filter { $0.listID == list.id }
    let known = IncomingPlaces.existingEntries(for: incoming.rows.map(\.entry), among: oldEntries)
    for (index, oldEntry) in known {
      guard incoming.rows.indices.contains(index), let place = places.first(where: { $0.id == oldEntry.placeID }) else { continue }
      incoming.applyExisting(rowID: incoming.rows[index].id, entry: oldEntry, place: Self.mapPlace(place), standing: place.standing)
      incoming.setSavedPlaceID(rowID: incoming.rows[index].id, place.id)
    }
    for row in incoming.rows where row.existingListEntry == nil {
      guard let matched = row.matchedPlace,
        let place = places.first(where: { $0.mapItemIdentifier != nil && $0.mapItemIdentifier == matched.mapItemIdentifier })
      else { continue }
      incoming.setStanding(rowID: row.id, place.standing)
      incoming.setSavedPlaceID(rowID: row.id, place.id)
    }
    cacheNeighborhoods()
    if case let .list(pageURL, title, publisher, _) = incoming.origin {
      incoming.setOrigin(.list(pageURL: pageURL, title: title, publisher: publisher, updating: list))
    }
  }

  public func resolve(rowID: UUID, to place: MapPlace) {
    incoming.resolve(rowID: rowID, to: place)
    let saved = preparedPlaces.first { candidate in
      if place.id == candidate.id { return true }
      if let mapID = place.mapItemIdentifier, mapID == candidate.mapItemIdentifier { return true }
      return PlaceNameNormalization.normalized(place.name) == PlaceNameNormalization.normalized(candidate.name)
        && abs(place.latitude - candidate.latitude) < 0.0001 && abs(place.longitude - candidate.longitude) < 0.0001
    }
    incoming.setSavedPlaceID(rowID: rowID, saved?.id)
    if let saved { incoming.setStanding(rowID: rowID, saved.standing) }
    cacheNeighborhood(rowID: rowID, place: place)
    destination = nil
  }
  public func search(rowID: UUID) { destination = .search(rowID) }
  public func chooseLabels(householdID: UUID) { destination = .chooseLabels(householdID) }
  public func showError(_ message: String) { destination = .error(message) }
  public func dismissDestination() { destination = nil }
  public func skip(rowID: UUID) { incoming.skip(rowID: rowID) }
  public func undoSkip(rowID: UUID) { incoming.undoSkip(rowID: rowID) }
  public func setBeen(rowID: UUID, _ been: Bool) { incoming.setBeen(rowID: rowID, been) }
  public func setAddNeighborhoods(_ value: Bool) { addNeighborhoods = value }
  public func setLabelIDs(_ value: Set<UUID>) { labelIDs = value }
  public func needsReview(rowID: UUID) -> Bool { incoming.needsReview(rowID: rowID) }
  public func duplicateRank(rowID: UUID) -> Int? { incoming.duplicateRank(for: rowID) }

  @discardableResult
  public func importButtonTapped(householdID: UUID, authorID: UUID? = nil) async throws -> PlaceListImportResult {
    guard incoming.canImport else { throw ListImportError.unresolvedRows }
    isImporting = true
    defer { isImporting = false }
    let now = dateNow
    let listID = updatingList?.id ?? uuid()
    let listTitle = updatingList?.title ?? (title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Imported list" : title)
    let trimmedPublisher = publisher.trimmingCharacters(in: .whitespacesAndNewlines)
    let listPublisher = updatingList?.publisher ?? (trimmedPublisher.isEmpty ? nil : trimmedPublisher)
    let pageURL = self.pageURL
    let idGenerator = uuid
    let labeling = PlaceListLabeling(addNeighborhoods: addNeighborhoods, labelIDs: Array(labelIDs))
    let rows = incoming.importableRows.compactMap { row -> PlaceListImportEntry? in
      guard let place = row.matchedPlace else { return nil }
      return PlaceListImportEntry(place: place, savedPlaceID: row.savedPlaceID ?? row.existingListEntry?.placeID,
        kind: PlaceKind(pointOfInterestCategory: place.pointOfInterestCategory),
        rank: row.entry.rank, nameAsListed: row.entry.name, ratingAsListed: row.entry.rating, detailsAsListed: row.entry.details,
        addressAsListed: row.entry.address, blurb: row.entry.blurb,
        imageURL: row.entry.imageURL, been: row.been)
    }
    return try await database.write { db in
      try PlaceListOperations.importList(householdID: householdID, listID: listID, title: listTitle,
        publisher: listPublisher, pageURL: pageURL, entries: rows,
        labeling: labeling,
        neighborhoodName: NYCNeighborhoods.name(at:longitude:), authorID: authorID, now: now,
        ids: { idGenerator() }, in: db)
    }
  }


  private static func mapPlace(_ place: Place) -> MapPlace {
    MapPlace(id: place.id, name: place.name, latitude: place.latitude, longitude: place.longitude,
      pointOfInterestCategory: place.kind.rawValue, url: place.websiteURL, address: place.address,
      mapItemIdentifier: place.mapItemIdentifier)
  }

  private func cacheNeighborhoods() {
    for row in incoming.rows {
      if let place = row.matchedPlace { cacheNeighborhood(rowID: row.id, place: place) }
      else { neighborhoodByRowID.removeValue(forKey: row.id) }
    }
  }

  private func cacheNeighborhood(rowID: UUID, place: MapPlace) {
    neighborhoodByRowID[rowID] = NYCNeighborhoods.name(at: place.latitude, longitude: place.longitude).map(NeighborhoodLookup.name) ?? .none
  }


  private static func incomingMatch(_ match: ListMatch, foundAt: ListSearchStep?) -> IncomingPlaceMatch {
    switch match {
    case let .matched(place): .matched(place, foundBy: foundAt)
    case let .uncertain(places): .uncertain(places)
    case .notFound: .notFound
    case .searchFailed: .searchFailed
    }
  }
}

public enum ListImportError: Error { case unresolvedRows }

public enum PlaceListImportConfirmation {
  public static func message(for result: PlaceListImportResult, isUpdate: Bool) -> String {
    var parts = ["\(result.addedCount + result.updatedCount) places"]
    if isUpdate, result.addedCount > 0 { parts.append("\(result.addedCount) new") }
    if result.leftCount > 0 { parts.append("\(result.leftCount) left") }
    if result.ratedCount > 0 { parts.append("\(result.ratedCount) rated") }
    return "\(isUpdate ? "Updated" : "Imported") \(result.list.title) · " + parts.joined(separator: " · ")
  }
}
