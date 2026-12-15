import CryptoKit
import BrightLightsExtraction
import Foundation
import MapPlacesKit
import SQLiteData

@Table
public struct PlaceList: Identifiable, Equatable, Sendable {
  public let id: UUID
  public var householdID: Household.ID
  public var title: String
  public var publisher: String?
  public var shortName: String?
  public var coverage: CrowdCoverage?
  public var pageURL: String
  public var importedAt: Date
  public var createdAt: Date
  public var updatedAt: Date

  public init(id: UUID, householdID: UUID, title: String, publisher: String? = nil, shortName: String? = nil, pageURL: String,
    importedAt: Date, createdAt: Date, updatedAt: Date, coverage: CrowdCoverage? = nil) {
    self.id = id; self.householdID = householdID; self.title = title; self.publisher = publisher
    self.shortName = shortName; self.coverage = coverage; self.pageURL = pageURL; self.importedAt = importedAt; self.createdAt = createdAt; self.updatedAt = updatedAt
  }
}

@Table
public struct PlaceListEntry: Identifiable, Equatable, Sendable {
  public let id: UUID
  public var listID: PlaceList.ID
  public var placeID: UUID
  public var rank: Int?
  public var mentions: Int?
  public var pageURL: String?
  public var nameAsListed: String
  public var ratingAsListed: String?
  public var detailsAsListed: String?
  public var addressAsListed: String?
  public var blurb: String?
  public var firstSeenOn: Date
  public var leftOn: Date?
  public var createdAt: Date
  public var updatedAt: Date

  public init(id: UUID, listID: UUID, placeID: UUID, rank: Int?, nameAsListed: String,
    ratingAsListed: String? = nil, detailsAsListed: String? = nil, addressAsListed: String? = nil, blurb: String? = nil,
    firstSeenOn: Date, leftOn: Date? = nil, createdAt: Date, updatedAt: Date, mentions: Int? = nil, pageURL: String? = nil) {
    self.id = id; self.listID = listID; self.placeID = placeID; self.rank = rank
    self.mentions = mentions; self.pageURL = pageURL
    self.nameAsListed = nameAsListed; self.ratingAsListed = ratingAsListed; self.detailsAsListed = detailsAsListed
    self.addressAsListed = addressAsListed; self.blurb = blurb; self.firstSeenOn = firstSeenOn
    self.leftOn = leftOn; self.createdAt = createdAt; self.updatedAt = updatedAt
  }

  public static func id(listID: UUID, placeID: UUID) -> UUID {
    let input = "\(listID.uuidString.lowercased())|\(placeID.uuidString.lowercased())"
    var bytes = Array(SHA256.hash(data: Data(input.utf8)).prefix(16))
    bytes[6] = (bytes[6] & 0x0f) | 0x80
    bytes[8] = (bytes[8] & 0x3f) | 0x80
    return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
      bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
  }
}

/// A resolved row accepted in the import review. Skipped rows are omitted.
public struct PlaceListImportEntry: Sendable, Equatable {
  public var place: MapPlace
  public var savedPlaceID: UUID?
  public var kind: PlaceKind
  public var rank: Int?
  public var mentions: Int?
  public var nameAsListed: String
  public var ratingAsListed: String?
  public var detailsAsListed: String?
  public var addressAsListed: String?
  public var blurb: String?
  public var imageURL: String?
  public var been: Bool

  public init(place: MapPlace, savedPlaceID: UUID? = nil, kind: PlaceKind, rank: Int?, nameAsListed: String,
    ratingAsListed: String? = nil, detailsAsListed: String? = nil, addressAsListed: String? = nil, blurb: String? = nil,
    imageURL: String? = nil, been: Bool = false, mentions: Int? = nil) {
    self.place = place; self.savedPlaceID = savedPlaceID; self.kind = kind; self.rank = rank; self.nameAsListed = nameAsListed
    self.ratingAsListed = ratingAsListed; self.detailsAsListed = detailsAsListed; self.addressAsListed = addressAsListed
    self.blurb = blurb; self.imageURL = imageURL; self.been = been; self.mentions = mentions
  }
}

public enum CrowdCoverage: String, Sendable, Equatable, Codable, QueryBindable { case whole, partial }
public enum PlaceListImportKind: Sendable, Equatable { case published, crowd(CrowdCoverage) }

public struct PlaceListPhoto: Sendable, Equatable {
  public var placeID: UUID
  public var imageURL: String

  public init(placeID: UUID, imageURL: String) { self.placeID = placeID; self.imageURL = imageURL }
}

public struct PlaceListImportResult: Sendable, Equatable {
  public var list: PlaceList
  public var photos: [PlaceListPhoto]
  public var addedCount: Int
  public var updatedCount: Int
  public var leftCount: Int
  public var ratedCount: Int

  public init(list: PlaceList, photos: [PlaceListPhoto], addedCount: Int = 0, updatedCount: Int = 0,
    leftCount: Int = 0, ratedCount: Int = 0) {
    self.list = list; self.photos = photos; self.addedCount = addedCount; self.updatedCount = updatedCount
    self.leftCount = leftCount; self.ratedCount = ratedCount
  }
}

extension PlaceList {
  /// Lists' one order: oldest first, then by ID.
  public static func order(_ lhs: PlaceList, _ rhs: PlaceList) -> Bool {
    if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
    return lhs.id.uuidString < rhs.id.uuidString
  }
}

public enum PlaceListPages {
  public static func page(of entry: PlaceListEntry, in list: PlaceList) -> String {
    entry.pageURL ?? PlaceListPageIdentity.canonical(list.pageURL)
  }

  public static func list(for pageURL: String, lists: [PlaceList], entries: [PlaceListEntry]) -> PlaceList? {
    let page = PlaceListPageIdentity.canonical(pageURL)
    let ordered = lists.sorted(by: PlaceList.order)
    if let own = ordered.first(where: { PlaceListPageIdentity.canonical($0.pageURL) == page }) { return own }
    let owners = Set(entries.filter { $0.pageURL == page }.map(\.listID))
    return ordered.first { owners.contains($0.id) }
  }
}

public enum PlaceListOperations {
  /// Imports or updates a list and reconciles its rows in one database transaction.
  @discardableResult
  public static func importList(
    householdID: UUID, listID: UUID, title: String, publisher: String?, pageURL: String,
    addingTo targetListID: PlaceList.ID? = nil,
    entries: [PlaceListImportEntry], labeling: PlaceListLabeling = .init(), kind: PlaceListImportKind = .published,
    neighborhoodName: @Sendable (Double, Double) -> String? = { _, _ in nil }, authorID: UUID? = nil,
    now: Date, ids: () -> UUID, in db: Database
  ) throws -> PlaceListImportResult {
    try converge(householdID: householdID, now: now, in: db)
    let canonicalURL = PlaceListPageIdentity.canonical(pageURL)
    let allLists = try PlaceList.where { $0.householdID.eq(householdID) }.fetchAll(db)
    let pagedEntries = try PlaceListEntry.where { $0.pageURL.isNot(nil) }.fetchAll(db)
    let matched = PlaceListPages.list(for: canonicalURL, lists: allLists, entries: pagedEntries)
    let target = allLists.first { $0.id == targetListID && $0.coverage == nil }
    let list = matched ?? target
    let current = list ?? PlaceList(id: listID, householdID: householdID, title: title,
      publisher: publisher, pageURL: canonicalURL, importedAt: now, createdAt: now, updatedAt: now)
    var updated = current
    updated.importedAt = now
    updated.updatedAt = now
    if list == nil { updated.title = title; updated.publisher = publisher; updated.pageURL = canonicalURL }
    if case let .crowd(coverage) = kind {
      updated.coverage = updated.coverage == .whole || coverage == .whole ? .whole : .partial
    }
    try PlaceList.upsert { PlaceList.Draft(updated) }.execute(db)

    let reconciliation = try reconcileEntries(list: updated, entries: entries, pageURL: canonicalURL, kind: kind, householdID: householdID, now: now, ids: ids, in: db)
    if labeling.addNeighborhoods || !labeling.labelIDs.isEmpty {
      _ = try PlaceLabelOperations.applyBulk(labeling, to: reconciliation.newPlaces, householdID: householdID,
        neighborhoodName: neighborhoodName, authorID: authorID, now: now, ids: ids, in: db)
    }
    return PlaceListImportResult(list: updated, photos: reconciliation.photos, addedCount: reconciliation.addedCount,
      updatedCount: reconciliation.updatedCount, leftCount: reconciliation.leftCount, ratedCount: reconciliation.ratedCount)
  }

  /// Merges lists that represent the same canonical page. Call from a database write so the
  /// reference updates and loser deletes commit together.
  public static func converge(householdID: UUID, now: Date, in db: Database) throws {
    let lists = try PlaceList.where { $0.householdID.eq(householdID) }.fetchAll(db)
    let survivorIDs = PlaceListSurvivors.survivorIDs(in: lists)
    let grouped = Dictionary(grouping: lists) { survivorIDs[$0.id] ?? $0.id }

    for group in grouped.values where group.count > 1 {
      let ordered = group.sorted(by: PlaceList.order)
      guard let survivor = ordered.first else { continue }
      let losers = Array(ordered.dropFirst())
      try mergeListMetadata(survivor, losers: losers, in: db)

      let survivorEntries = try PlaceListEntry.where { $0.listID.eq(survivor.id) }.fetchAll(db)
      var entryByPlace: [UUID: PlaceListEntry] = [:]
      for entry in survivorEntries.sorted(by: { $0.id.uuidString < $1.id.uuidString }) where entryByPlace[entry.placeID] == nil {
        entryByPlace[entry.placeID] = entry
      }

      for loser in losers {
        let loserEntries = try PlaceListEntry.where { $0.listID.eq(loser.id) }.fetchAll(db)
        for entry in loserEntries {
          if let current = entryByPlace[entry.placeID] {
            let merged = PlaceListEntry(id: current.id, listID: survivor.id, placeID: current.placeID,
              rank: current.rank ?? entry.rank, nameAsListed: current.nameAsListed,
              ratingAsListed: current.ratingAsListed ?? entry.ratingAsListed,
              detailsAsListed: current.detailsAsListed ?? entry.detailsAsListed,
              addressAsListed: current.addressAsListed ?? entry.addressAsListed,
              blurb: current.blurb ?? entry.blurb,
              firstSeenOn: min(current.firstSeenOn, entry.firstSeenOn),
              leftOn: current.leftOn == nil || entry.leftOn == nil ? nil : min(current.leftOn!, entry.leftOn!),
              createdAt: current.createdAt, updatedAt: now,
              mentions: max(current.mentions ?? 0, entry.mentions ?? 0).nonZero, pageURL: current.pageURL ?? entry.pageURL)
            try PlaceListEntry.upsert { PlaceListEntry.Draft(merged) }.execute(db)
            entryByPlace[entry.placeID] = merged
          } else {
            let moved = PlaceListEntry(id: PlaceListEntry.id(listID: survivor.id, placeID: entry.placeID),
              listID: survivor.id, placeID: entry.placeID,
              rank: entry.rank, nameAsListed: entry.nameAsListed, ratingAsListed: entry.ratingAsListed,
              detailsAsListed: entry.detailsAsListed, addressAsListed: entry.addressAsListed, blurb: entry.blurb,
              firstSeenOn: entry.firstSeenOn, leftOn: entry.leftOn, createdAt: entry.createdAt, updatedAt: now, mentions: entry.mentions, pageURL: entry.pageURL)
            try PlaceListEntry.upsert { PlaceListEntry.Draft(moved) }.execute(db)
            try PlaceListEntry.find(entry.id).delete().execute(db)
            entryByPlace[entry.placeID] = moved
          }
        }
      }

      for loser in losers {
        // Entry references have been moved or coalesced above; ON DELETE CASCADE removes any leftovers.
        try PlaceLensOperations.repoint(householdID: loser.householdID, listID: loser.id, to: survivor.id, now: now, in: db)
        try PlaceList.find(loser.id).delete().execute(db)
      }
    }
  }

  private static func mergeListMetadata(_ survivor: PlaceList, losers: [PlaceList], in db: Database) throws {
    let latestImportedAt = losers.map(\.importedAt).reduce(survivor.importedAt, max)
    let shortName = survivor.shortName ?? losers.compactMap(\.shortName).first
    let coverage = losers.contains { $0.coverage == .whole } || survivor.coverage == .whole
      ? CrowdCoverage.whole : survivor.coverage ?? losers.compactMap(\.coverage).first
    guard latestImportedAt != survivor.importedAt || shortName != survivor.shortName || coverage != survivor.coverage else { return }
    try PlaceList.find(survivor.id).update {
      $0.importedAt = #bind(latestImportedAt)
      $0.shortName = #bind(shortName)
      $0.coverage = #bind(coverage)
    }.execute(db)
  }

  private struct ReconciliationResult {
    var photos: [PlaceListPhoto]
    var newPlaces: [Place]
    var addedCount: Int
    var updatedCount: Int
    var leftCount: Int
    var ratedCount: Int
  }

  private static func reconcileEntries(
    list: PlaceList, entries: [PlaceListImportEntry], pageURL: String, kind: PlaceListImportKind, householdID: UUID, now: Date,
    ids: () -> UUID, in db: Database
  ) throws -> ReconciliationResult {
    let today = StayRules.normalized(now, calendar: Calendar(identifier: .gregorian))
    let oldEntries = try PlaceListEntry.where { $0.listID.eq(list.id) }.fetchAll(db)
    var oldByPlace: [UUID: PlaceListEntry] = [:]
    for entry in oldEntries where oldByPlace[entry.placeID] == nil { oldByPlace[entry.placeID] = entry }
    var resolved: [(PlaceListImportEntry, Place)] = []
    for incoming in entries {
      let place = try importPlace(incoming, householdID: householdID, now: now, ids: ids, in: db)
      resolved.append((incoming, place))
    }
    var winners: [UUID: (PlaceListImportEntry, Place)] = [:]
    for candidate in resolved {
      let placeID = candidate.1.id
      guard let current = winners[placeID] else { winners[placeID] = candidate; continue }
      let existingName = oldByPlace[placeID].map { PlaceNameNormalization.normalized($0.nameAsListed) }
      let candidateKnown = existingName == PlaceNameNormalization.normalized(candidate.0.nameAsListed)
      let currentKnown = existingName == PlaceNameNormalization.normalized(current.0.nameAsListed)
      if candidateKnown != currentKnown {
        if candidateKnown { winners[placeID] = candidate }
      } else if Self.importOrder(candidate.0, current.0) {
        winners[placeID] = candidate
      }
    }
    var keptIDs = Set<UUID>()
    var resolvedPlaceIDs = Set<UUID>()
    var photos: [PlaceListPhoto] = []
    var newPlaces: [Place] = []
    var updatedCount = 0
    var ratedCount = 0
    let orderedWinners = winners.values.sorted { Self.importOrder($0.0, $1.0) }
    for (incoming, place) in orderedWinners {
      resolvedPlaceIDs.insert(place.id)
      let entryID = PlaceListEntry.id(listID: list.id, placeID: place.id)
      keptIDs.insert(entryID)
      let existing = oldByPlace[place.id]
      if existing == nil { newPlaces.append(place) }
      else { updatedCount += 1 }
      if incoming.ratingAsListed?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false { ratedCount += 1 }
      if existing == nil, let imageURL = incoming.imageURL?.trimmingCharacters(in: .whitespacesAndNewlines), !imageURL.isEmpty {
        photos.append(PlaceListPhoto(placeID: place.id, imageURL: imageURL))
      }
      let row = makeEntry(incoming, existing: existing, id: entryID, listID: list.id, placeID: place.id,
        pageURL: isCrowd(kind) || pageURL == PlaceListPageIdentity.canonical(list.pageURL) ? nil : pageURL,
        kind: kind, today: today, now: now)
      try PlaceListEntry.upsert { PlaceListEntry.Draft(row) }.execute(db)
      if incoming.been, case .toTry = place.standing {
        try PlaceOperations.setStanding(.tried(nil), authorID: nil, now: now, for: place.id, in: db)
      }
    }
    var leftCount = 0
    for row in oldEntries where !isCrowd(kind) && PlaceListPages.page(of: row, in: list) == pageURL && !keptIDs.contains(row.id) && row.leftOn == nil && !resolvedPlaceIDs.contains(row.placeID) {
      leftCount += 1
      try PlaceListEntry.find(row.id).update { $0.leftOn = #bind(today); $0.updatedAt = #bind(now) }.execute(db)
    }
    return ReconciliationResult(photos: photos, newPlaces: newPlaces, addedCount: newPlaces.count,
      updatedCount: updatedCount, leftCount: leftCount, ratedCount: ratedCount)
  }

  private static func makeEntry(_ incoming: PlaceListImportEntry, existing: PlaceListEntry?, id: UUID,
    listID: UUID, placeID: UUID, pageURL: String?, kind: PlaceListImportKind, today: Date, now: Date) -> PlaceListEntry {
    let crowd = isCrowd(kind)
    let mentions = crowd ? max(existing?.mentions ?? 0, incoming.mentions ?? 0) : (incoming.mentions ?? 0)
    return PlaceListEntry(id: id, listID: listID, placeID: placeID, rank: incoming.rank,
      nameAsListed: incoming.nameAsListed,
      ratingAsListed: incoming.ratingAsListed.flatMap {
        $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0
      } ?? existing?.ratingAsListed,
      detailsAsListed: crowd && incoming.detailsAsListed == nil ? existing?.detailsAsListed : incoming.detailsAsListed,
      addressAsListed: incoming.addressAsListed,
      blurb: crowd && incoming.blurb == nil ? existing?.blurb : incoming.blurb,
      firstSeenOn: existing?.firstSeenOn ?? today, leftOn: crowd ? existing?.leftOn : nil,
      createdAt: existing?.createdAt ?? now, updatedAt: now, mentions: mentions == 0 ? nil : mentions, pageURL: pageURL)
  }

  private static func isCrowd(_ kind: PlaceListImportKind) -> Bool {
    if case .crowd = kind { return true }
    return false
  }

  private static func importPlace(_ incoming: PlaceListImportEntry, householdID: UUID, now: Date,
    ids: () -> UUID, in db: Database) throws -> Place {
    if let savedPlaceID = incoming.savedPlaceID, let saved = try Place.find(savedPlaceID).fetchOne(db),
      saved.householdID == householdID { return saved }
    return try PlaceOperations.add(incoming.place, kind: incoming.kind, householdID: householdID,
      standing: .toTry(.someday), now: now, id: ids(), in: db)
  }

  /// Renames a list. A short name that's blank, the worked-out name, or the worked-out name the field
  /// was filled with (the list had none stored) is stored as nil, so the list keeps following its fields.
  public static func rename(_ id: UUID, title: String, publisher: String?, shortName: String? = nil, now: Date, in db: Database) throws {
    let existing = try PlaceList.find(id).fetchOne(db)
    let normalizedShortName = shortName?.trimmingCharacters(in: .whitespacesAndNewlines)
    let storedShortName = normalizedShortName.flatMap { typed -> String? in
      if typed.isEmpty || typed == PlaceListShortName.derived(title: title, publisher: publisher) { return nil }
      if let existing, existing.shortName == nil,
        typed == PlaceListShortName.derived(title: existing.title, publisher: existing.publisher) { return nil }
      return typed
    }
    try PlaceList.find(id).update {
      $0.title = #bind(title); $0.publisher = #bind(publisher); $0.shortName = #bind(storedShortName)
      $0.updatedAt = #bind(now)
    }.execute(db)
  }

  public static func setRating(_ rating: String?, entryID: UUID, now: Date, in db: Database) throws {
    let trimmed = rating?.trimmingCharacters(in: .whitespacesAndNewlines)
    let value = trimmed.flatMap { $0.isEmpty ? nil : $0 }
    try PlaceListEntry.find(entryID).update {
      $0.ratingAsListed = #bind(value)
      $0.updatedAt = #bind(now)
    }.execute(db)
  }

  public static func delete(_ id: UUID, in db: Database) throws {
    try PlaceList.find(id).delete().execute(db)
  }


  private static func importOrder(_ lhs: PlaceListImportEntry, _ rhs: PlaceListImportEntry) -> Bool {
    switch (lhs.rank, rhs.rank) {
    case let (left?, right?) where left != right: return left < right
    case (_?, nil): return true
    case (nil, _?): return false
    default: return lhs.nameAsListed.localizedStandardCompare(rhs.nameAsListed) == .orderedAscending
    }
  }
}

/// The shared, read-only identity rule for duplicate list rows received through sync.
public enum PlaceListSurvivors {
  public static func survivorIDs(in lists: [PlaceList]) -> [UUID: UUID] {
    let groups = Dictionary(grouping: lists) { list in
      "\(list.householdID.uuidString.lowercased())|\(PlaceListPageIdentity.canonical(list.pageURL))"
    }
    var result: [UUID: UUID] = [:]
    for group in groups.values {
      guard let survivor = group.min(by: PlaceList.order) else { continue }
      for list in group { result[list.id] = survivor.id }
    }
    return result
  }

  public static func uniqueLists(_ lists: [PlaceList]) -> [PlaceList] {
    let ids = survivorIDs(in: lists)
    let grouped = Dictionary(grouping: lists) { ids[$0.id] ?? $0.id }
    return grouped.values.compactMap { group in
      guard var survivor = group.first(where: { ids[$0.id] == $0.id }) else { return nil }
      if group.contains(where: { $0.coverage == .whole }) { survivor.coverage = .whole }
      else if survivor.coverage == nil { survivor.coverage = group.first(where: { $0.coverage != nil })?.coverage }
      return survivor
    }.sorted(by: PlaceList.order)
  }

  /// Projects all entries onto survivor IDs and keeps one merged row per survivor and place.
  public static func entriesBySurvivor(lists: [PlaceList], entries: [PlaceListEntry]) -> [UUID: [PlaceListEntry]] {
    let ids = survivorIDs(in: lists)
    let listByID = Dictionary(uniqueKeysWithValues: lists.map { ($0.id, $0) })
    let orderedEntries = entries.sorted { lhs, rhs in
      let leftSurvivor = ids[lhs.listID] == lhs.listID
      let rightSurvivor = ids[rhs.listID] == rhs.listID
      if leftSurvivor != rightSurvivor { return leftSurvivor }
      let leftList = listByID[lhs.listID]
      let rightList = listByID[rhs.listID]
      if let leftList, let rightList, leftList.id != rightList.id { return PlaceList.order(leftList, rightList) }
      return lhs.id.uuidString < rhs.id.uuidString
    }
    var result: [UUID: [UUID: PlaceListEntry]] = [:]
    for entry in orderedEntries {
      guard let survivorID = ids[entry.listID] else { continue }
      if let current = result[survivorID]?[entry.placeID] {
        result[survivorID]?[entry.placeID] = PlaceListEntry(id: current.id, listID: survivorID, placeID: current.placeID,
          rank: current.rank ?? entry.rank, nameAsListed: current.nameAsListed,
          ratingAsListed: current.ratingAsListed ?? entry.ratingAsListed,
          detailsAsListed: current.detailsAsListed ?? entry.detailsAsListed,
          addressAsListed: current.addressAsListed ?? entry.addressAsListed,
          blurb: current.blurb ?? entry.blurb, firstSeenOn: min(current.firstSeenOn, entry.firstSeenOn),
          leftOn: current.leftOn == nil || entry.leftOn == nil ? nil : min(current.leftOn!, entry.leftOn!),
          createdAt: current.createdAt, updatedAt: current.updatedAt,
          mentions: max(current.mentions ?? 0, entry.mentions ?? 0).nonZero, pageURL: current.pageURL ?? entry.pageURL)
      } else {
        result[survivorID, default: [:]][entry.placeID] = PlaceListEntry(id: entry.id, listID: survivorID,
          placeID: entry.placeID, rank: entry.rank, nameAsListed: entry.nameAsListed,
          ratingAsListed: entry.ratingAsListed, detailsAsListed: entry.detailsAsListed,
          addressAsListed: entry.addressAsListed, blurb: entry.blurb, firstSeenOn: entry.firstSeenOn,
          leftOn: entry.leftOn, createdAt: entry.createdAt, updatedAt: entry.updatedAt, mentions: entry.mentions, pageURL: entry.pageURL)
      }
    }
    return result.mapValues { $0.values.sorted { $0.placeID.uuidString < $1.placeID.uuidString } }
  }
}

public enum PlaceListShortName {
  // S4 defines a 16-character title fallback when there is no publisher.
  private static let titleFallbackCharacterLimit = 16

  /// Derives the compact label used on maps and badges when a list has no explicit name.
  public static func derived(title: String, publisher: String?) -> String {
    let publisher = publisher?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !publisher.isEmpty {
      let withoutArticle = publisher.replacingOccurrences(
        of: #"(?i)^the\s+"#, with: "", options: .regularExpression
      )
      let words = withoutArticle.split(whereSeparator: \.isWhitespace)
      let name = words.count <= 1 ? withoutArticle : String(words.compactMap(\.first).map(String.init).joined())
      if let number = title.range(of: #"\d+"#, options: .regularExpression).map({ String(title[$0]) }) {
        return "\(name) \(number)"
      }
      return name
    }
    return String(title.prefix(titleFallbackCharacterLimit))
  }

  public static func value(for list: PlaceList) -> String {
    if let shortName = list.shortName {
      let trimmed = shortName.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmed.isEmpty { return trimmed }
    }
    return derived(title: list.title, publisher: list.publisher)
  }
}

public enum PlaceListPageIdentity {
  public static func canonical(_ rawValue: String) -> String {
    guard var components = URLComponents(string: rawValue) else { return rawValue.lowercased() }
    components.fragment = nil
    components.query = nil
    if let scheme = components.scheme { components.scheme = scheme.lowercased() }
    if let host = components.host?.lowercased() {
      let redditHosts = ["reddit.com", "www.reddit.com", "old.reddit.com", "new.reddit.com", "np.reddit.com"]
      if redditHosts.contains(host) {
        components.host = "www.reddit.com"
        let pieces = components.path.split(separator: "/")
        if pieces.count >= 4, pieces[0].lowercased() == "r", pieces[2].lowercased() == "comments" {
          components.path = "/r/\(pieces[1].lowercased())/comments/\(pieces[3].lowercased())"
        }
      } else { components.host = host }
    }
    var path = components.path
    while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
    components.path = path
    return components.string ?? rawValue
  }
}

private extension Int {
  var nonZero: Int? { self == 0 ? nil : self }
}
