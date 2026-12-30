import BrightLightsExtraction
import Foundation
import SQLiteData

public struct ListingReconcileCounts: Equatable, Sendable {
  public var new: Int
  public var changed: Int
  public var markedMissing: Int
  public var heldBack: Int
  public var written: Int { new + changed + markedMissing }

  public init(new: Int = 0, changed: Int = 0, markedMissing: Int = 0, heldBack: Int = 0) {
    self.new = new; self.changed = changed; self.markedMissing = markedMissing; self.heldBack = heldBack
  }
}

public extension Listing {
  /// Applies one completed extraction inside its caller's write transaction.
  /// Duplicate rows converge before any content changes are written.
  static func reconcile(
    _ extracted: [ExtractedListing],
    sourceID: Source.ID,
    capturedBy: ListingCaptureSource = .mac,
    complete: Bool,
    seenKeys: Set<String> = [],
    now: Date,
    makeID: () -> UUID,
    in db: Database
  ) throws -> ListingReconcileCounts {
    let existing = try Listing.where { $0.sourceID.eq(sourceID) }.fetchAll(db)
    let source = try Source.find(sourceID).fetchOne(db)
    let registryID = source?.registryID ?? ""
    let calendarAuthoritative = source?.adapter == "atgWhatsOn"
    let extractedKeys = Set(extracted.map(\.stableKey))
    var returnedKeys = seenKeys
    var removedIDs = Set<UUID>()
    var counts = ListingReconcileCounts()
    for item in extracted {
      returnedKeys.insert(item.stableKey)
      let current = try resolveListing(item, extracted: extracted, extractedKeys: extractedKeys,
        existing: existing, registryID: registryID, removedIDs: &removedIDs, in: db)
      if let current { returnedKeys.insert(current.stableKey) }

      let performers = String(decoding: try JSONEncoder().encode(item.performers), as: UTF8.self)
      let (startsAt, closesAt, rung) = effectiveTime(item, current: current, capturedBy: capturedBy, calendarAuthoritative: calendarAuthoritative)
      let status = ListingStatus(rawValue: item.status.rawValue) ?? .listed
      // An item keyed by a hash came from a page that gave no link, so it can't clear the ones a feed gave.
      let known = ExtractionEngine.isHashKey(item.stableKey, sourceID: registryID) ? current : nil
      let eventURL = item.eventURL?.absoluteString ?? known?.eventURL
      let ticketURL = item.ticketURL?.absoluteString ?? known?.ticketURL
      let onSaleAt = item.onSaleDate ?? known?.onSaleAt
      let provenance = current.map {
        capturedBy == .mac || $0.status == .missing ? capturedBy : $0.capturedBy
      } ?? capturedBy
      let row = Listing(
        id: current?.id ?? makeID(), sourceID: sourceID, stableKey: current?.stableKey ?? item.stableKey,
        title: item.title, performers: performers, room: item.room, eventURL: eventURL,
        ticketURL: ticketURL, onSaleAt: onSaleAt,
        startsAt: startsAt, closesAt: closesAt, status: status,
        rung: rung,
        capturedBy: provenance, firstSeenAt: current?.firstSeenAt ?? now, updatedAt: now
      )
      if let current, !contentChanged(from: current, to: row, capturedBy: capturedBy) { continue }
      if current == nil { try Listing.insert { Listing.Draft(row) }.execute(db) }
      else { try Listing.upsert { Listing.Draft(row) }.execute(db) }
      if current == nil { counts.new += 1 } else { counts.changed += 1 }
    }

    if capturedBy == .mac && !seenKeys.isEmpty {
      counts.changed += try promoteSeen(sourceID: sourceID, keys: seenKeys, now: now, in: db)
    }

    if complete && capturedBy == .mac {
      let result = try markMissing(sourceID: sourceID, returnedKeys: returnedKeys, now: now, in: db)
      counts.markedMissing = result.markedMissing
      counts.heldBack = result.heldBack
    }
    return counts
  }

  /// Separate statements, not one expression: as one, CI's compiler gave up type-checking it.
  private static func contentChanged(from current: Listing, to row: Listing, capturedBy: ListingCaptureSource) -> Bool {
    if current.status == .missing || current.status != row.status { return true }
    if current.title != row.title || current.performers != row.performers || current.room != row.room { return true }
    if current.eventURL != row.eventURL || current.ticketURL != row.ticketURL { return true }
    if current.onSaleAt != row.onSaleAt || current.startsAt != row.startsAt || current.closesAt != row.closesAt { return true }
    if current.capturedBy != row.capturedBy { return true }
    return capturedBy == .mac && row.rung == .jsonLD && current.rung != .jsonLD
  }

  private static func effectiveTime(
    _ item: ExtractedListing, current: Listing?, capturedBy: ListingCaptureSource, calendarAuthoritative: Bool
  ) -> (Date, Date?, ExtractionRung) {
    let rung = ExtractionRung(rawValue: item.rung.rawValue) ?? .model
    // The ATG calendar supplies the run dates; its detail page may report only a subset.
    if calendarAuthoritative, capturedBy == .browser, let current, current.capturedBy == .mac, let end = current.closesAt {
      return (current.startsAt, end, current.rung)
    }
    if case let .day(date) = item.time, let current, current.closesAt == nil,
      case .performance = current.time, ExtractedListing.Time.startOfNewYorkDay(current.startsAt) == date {
      return (current.startsAt, nil, current.rung)
    }
    switch item.time {
    case let .day(date): return (date, nil, rung)
    case let .run(opens, closes): return (opens, closes, rung)
    case let .performance(date): return (date, nil, rung)
    }
  }

  private static func markMissing(
    sourceID: UUID, returnedKeys: Set<String>, now: Date, in db: Database
  ) throws -> ListingReconcileCounts {
    var counts = ListingReconcileCounts()
    let live = try Listing.where { $0.sourceID.eq(sourceID) }.fetchAll(db).filter {
      $0.capturedBy == .mac && $0.status != .missing && ($0.closesAt ?? $0.startsAt) > now
    }
    let missing = live.filter { !returnedKeys.contains($0.stableKey) }
    // Since 2026-11-26 this would stop 9 checks, none valid; the largest honest change was 13% of 445.
    let minimumMissing = 5
    let maximumMissingFraction = 0.25
    if missing.count >= minimumMissing && Double(missing.count) > Double(live.count) * maximumMissingFraction {
      return ListingReconcileCounts(heldBack: missing.count)
    } else {
      for row in missing {
        try Listing.find(row.id).update {
          $0.status = #bind(ListingStatus.missing); $0.updatedAt = #bind(now)
        }.execute(db)
        counts.markedMissing += 1
      }
    }
    return counts
  }

  private static func promoteSeen(sourceID: UUID, keys: Set<String>, now: Date, in db: Database) throws -> Int {
    let rows = try Listing.where { $0.sourceID.eq(sourceID) }.fetchAll(db)
      .filter { $0.capturedBy == .browser && keys.contains($0.stableKey) }
    for row in rows {
      try Listing.find(row.id).update {
        $0.capturedBy = #bind(ListingCaptureSource.mac); $0.updatedAt = #bind(now)
      }.execute(db)
    }
    return rows.count
  }

  private static func resolveListing(
    _ item: ExtractedListing, extracted: [ExtractedListing], extractedKeys: Set<String>, existing: [Listing],
    registryID: String, removedIDs: inout Set<UUID>, in db: Database
  ) throws -> Listing? {
    func titleKey(_ title: String) -> String {
      title.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }
    func start(_ time: ExtractedListing.Time) -> Date {
      switch time {
      case let .day(date), let .performance(date): date
      case let .run(opens, _): opens
      }
    }
    let available = existing.filter { !removedIDs.contains($0.id) }
    let prefix = "\(registryID):"
    func identity(_ key: String) -> String {
      guard registryID == "kings-theatre", key.hasPrefix(prefix) else { return key }
      return prefix + ExtractionEngine.canonicalIdentity(String(key.dropFirst(prefix.count)))
    }
    let itemIdentity = identity(item.stableKey)
    let keyed = available.filter { identity($0.stableKey) == itemIdentity }.sorted {
      let leftConfirmed = registryID == "kings-theatre" && $0.capturedBy == .mac && $0.status != .missing
      let rightConfirmed = registryID == "kings-theatre" && $1.capturedBy == .mac && $1.status != .missing
      if leftConfirmed != rightConfirmed { return leftConfirmed }
      if ($0.stableKey == item.stableKey) != ($1.stableKey == item.stableKey) { return $0.stableKey == item.stableKey }
      return $0.firstSeenAt == $1.firstSeenAt ? $0.id.uuidString < $1.id.uuidString : $0.firstSeenAt < $1.firstSeenAt
    }
    // Cheapest tests first: this runs for every item against every row, inside the write transaction.
    let itemStart = start(item.time)
    let itemTitle = titleKey(item.title)
    let itemIsHash = ExtractionEngine.isHashKey(item.stableKey, sourceID: registryID)
    let twins = available.filter { row in
      row.startsAt == itemStart && !extractedKeys.contains(row.stableKey)
        && (itemIsHash || ExtractionEngine.isHashKey(row.stableKey, sourceID: registryID))
        && titleKey(row.title) == itemTitle
        && compatibleURLs(row: row, item: item, registryID: registryID)
    }
    let isOnlyItem = twins.count == 1
      && extracted.filter { start($0.time) == itemStart && titleKey($0.title) == itemTitle }.count == 1
    let twin = isOnlyItem ? twins.first : nil
    guard let current = keyed.first ?? twin else { return nil }
    let losers = Array(keyed.dropFirst()) + (keyed.first != nil ? twin.map { [$0] } ?? [] : [])
    for loser in losers {
      try mergeListing(loser, into: current, in: db)
      removedIDs.insert(loser.id)
    }
    return current
  }

  private static func compatibleURLs(row: Listing, item: ExtractedListing, registryID: String) -> Bool {
    func url(key: String, eventURL: String?) -> String? {
      let prefix = "\(registryID):"
      let identity = key.hasPrefix(prefix) ? String(key.dropFirst(prefix.count)) : ""
      if let eventURL { return eventURL }
      if let parsed = URL(string: identity), parsed.host != nil { return identity }
      return nil
    }
    let stored = url(key: row.stableKey, eventURL: row.eventURL)
    let incoming = url(key: item.stableKey, eventURL: item.eventURL?.absoluteString)
    guard let stored, let incoming else { return true }
    guard encodedFragment(stored) == encodedFragment(incoming) else { return false }
    return ExtractionEngine.canonicalIdentity(stored) == ExtractionEngine.canonicalIdentity(incoming)
  }

  private static func encodedFragment(_ url: String) -> String? {
    guard let fragment = URLComponents(string: url)?.percentEncodedFragment else { return nil }
    var bytes = Array(fragment.utf8)
    var index = 0
    while index + 2 < bytes.count {
      if bytes[index] == 37 {
        for offset in 1...2 where (97...102).contains(bytes[index + offset]) {
          bytes[index + offset] -= 32
        }
        index += 3
      } else {
        index += 1
      }
    }
    return String(decoding: bytes, as: UTF8.self)
  }

  private static func mergeListing(_ loser: Listing, into current: Listing, in db: Database) throws {
    let currentReactions = try Reaction.where { $0.listingID.eq(current.id) }.fetchAll(db)
    let loserReactions = try Reaction.where { $0.listingID.eq(loser.id) }.fetchAll(db)
    let reactions = (currentReactions + loserReactions).sorted { lhs, rhs in
      lhs.updatedAt == rhs.updatedAt ? lhs.id.uuidString < rhs.id.uuidString : lhs.updatedAt > rhs.updatedAt
    }
    if let winner = reactions.first {
      for other in reactions.dropFirst() { try Reaction.find(other.id).delete().execute(db) }
      if winner.listingID != current.id {
        try Reaction.find(winner.id).update { $0.listingID = #bind(current.id) }.execute(db)
      }
    }
    try Listing.find(loser.id).delete().execute(db)
  }

  /// Removes listings 30 days after their end date. Taste records keep decisions alive.
  static func pruneExpired(before cutoff: Date, in db: Database) throws {
    _ = try TasteRecord.backfill(in: db)
    try #sql(
      """
      DELETE FROM \(Listing.self)
      WHERE COALESCE(\(Listing.closesAt), \(Listing.startsAt)) < \(cutoff)
      """
    ).execute(db)
  }
}
