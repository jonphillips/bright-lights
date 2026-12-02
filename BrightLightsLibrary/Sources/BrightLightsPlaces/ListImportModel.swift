import BrightLightsExtraction
import BrightLightsSchema
import Dependencies
import Foundation
import MapPlacesKit
import Observation

@MainActor
@Observable
public final class ListImportModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  @ObservationIgnored @Dependency(\.date.now) private var dateNow

  public private(set) var incoming: IncomingPlaces
  public var title: String
  public var publisher: String
  public private(set) var updatingList: PlaceList?
  public private(set) var leftEntries: [PlaceListEntry] = []
  public private(set) var isImporting = false
  public var errorMessage: String?
  private let pageURL: String

  public var rowsForReview: [IncomingPlaceRow] {
    incoming.orderedRows.filter { updatingList == nil || $0.existingListEntry == nil }
  }
  public var knownUpdateCount: Int { incoming.rows.filter { $0.existingListEntry != nil }.count }
  public var importButtonTitle: String {
    guard updatingList != nil else { return "Import \(incoming.writeCount)" }
    return rowsForReview.isEmpty && leftEntries.isEmpty ? "Update" : "Update \(rowsForReview.count)"
  }

  public init(extraction: ListExtractionResult, matching: ListMatchingResult, pageURL: String) {
    self.pageURL = pageURL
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
  }

  public func prepareReimport(lists: [PlaceList], entries: [PlaceListEntry], places: [Place]) {
    let canonical = PlaceListPageIdentity.canonical(pageURL)
    guard let list = lists.filter({ PlaceListPageIdentity.canonical($0.pageURL) == canonical })
      .sorted(by: Self.listOrder).first else { return }
    updatingList = list
    title = list.title
    publisher = list.publisher ?? ""
    let oldEntries = entries.filter { $0.listID == list.id }
    let known = IncomingPlaces.existingEntries(for: incoming.rows.map(\.entry), among: oldEntries)
    let knownIDs = Set(known.values.map(\.id))
    let resolvedMapIDs = Set(incoming.rows.compactMap { $0.matchedPlace?.mapItemIdentifier })
    let resolvedPlaceIDs = Set(places.filter { $0.mapItemIdentifier.map(resolvedMapIDs.contains) == true }.map(\.id))
    leftEntries = oldEntries.filter { $0.leftOn == nil && !knownIDs.contains($0.id) && !resolvedPlaceIDs.contains($0.placeID) }
    for (index, oldEntry) in known {
      guard incoming.rows.indices.contains(index), let place = places.first(where: { $0.id == oldEntry.placeID }) else { continue }
      incoming.applyExisting(rowID: incoming.rows[index].id, entry: oldEntry, place: Self.mapPlace(place), standing: place.standing)
    }
    for row in incoming.rows where row.existingListEntry == nil {
      guard let matched = row.matchedPlace,
        let place = places.first(where: { $0.mapItemIdentifier != nil && $0.mapItemIdentifier == matched.mapItemIdentifier })
      else { continue }
      incoming.setStanding(rowID: row.id, place.standing)
    }
    if case let .list(pageURL, title, publisher, _) = incoming.origin {
      incoming.setOrigin(.list(pageURL: pageURL, title: title, publisher: publisher, updating: list))
    }
  }

  public func resolve(rowID: UUID, to place: MapPlace) { incoming.resolve(rowID: rowID, to: place) }
  public func skip(rowID: UUID) { incoming.skip(rowID: rowID) }
  public func undoSkip(rowID: UUID, previous: IncomingPlaceMatch) { incoming.undoSkip(rowID: rowID, previous: previous) }
  public func setBeen(rowID: UUID, _ been: Bool) { incoming.setBeen(rowID: rowID, been) }
  public func needsReview(rowID: UUID) -> Bool { incoming.needsReview(rowID: rowID) }
  public func duplicateRank(rowID: UUID) -> Int? { incoming.duplicateRank(for: rowID) }

  @discardableResult
  public func importButtonTapped(householdID: UUID) async throws -> PlaceList {
    guard incoming.canImport else { throw ListImportError.unresolvedRows }
    isImporting = true
    defer { isImporting = false }
    let now = dateNow
    let listID = updatingList?.id ?? uuid()
    let listTitle = updatingList?.title ?? (title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Imported list" : title)
    let listPublisher = updatingList?.publisher ?? (publisher.isEmpty ? nil : publisher)
    let pageURL = self.pageURL
    let idGenerator = uuid
    let rows = incoming.importableRows.compactMap { row -> PlaceListImportEntry? in
      guard let place = row.matchedPlace else { return nil }
      return PlaceListImportEntry(place: place, kind: PlaceKind(pointOfInterestCategory: place.pointOfInterestCategory),
        rank: row.entry.rank, nameAsListed: row.entry.name, detailsAsListed: row.entry.details,
        addressAsListed: row.entry.address, blurb: row.entry.blurb, been: row.been)
    }
    return try await database.write { db in
      try PlaceListOperations.importList(householdID: householdID, listID: listID, title: listTitle,
        publisher: listPublisher, pageURL: pageURL, entries: rows, now: now,
        ids: { idGenerator() }, in: db)
    }
  }

  private static func mapPlace(_ place: Place) -> MapPlace {
    MapPlace(id: place.id, name: place.name, latitude: place.latitude, longitude: place.longitude,
      pointOfInterestCategory: place.kind.rawValue, url: place.websiteURL, address: place.address,
      mapItemIdentifier: place.mapItemIdentifier)
  }

  private static func listOrder(_ lhs: PlaceList, _ rhs: PlaceList) -> Bool {
    if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
    return lhs.id.uuidString < rhs.id.uuidString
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
