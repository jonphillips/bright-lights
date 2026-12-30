import Foundation
import SQLiteData

extension PlaceListEntry {
  public static func coalesced(keeping current: Self, with other: Self, id: UUID, listID: UUID,
    placeID: UUID, updatedAt: Date) -> Self {
    let preferred = current.leftOn != nil && other.leftOn == nil ? other : current
    let fallback = current.leftOn != nil && other.leftOn == nil ? current : other
    return Self(id: id, listID: listID, placeID: placeID, rank: preferred.rank ?? fallback.rank,
      nameAsListed: preferred.nameAsListed, ratingAsListed: preferred.ratingAsListed ?? fallback.ratingAsListed,
      detailsAsListed: preferred.detailsAsListed ?? fallback.detailsAsListed,
      addressAsListed: preferred.addressAsListed ?? fallback.addressAsListed, blurb: preferred.blurb ?? fallback.blurb,
      firstSeenOn: Swift.min(current.firstSeenOn, other.firstSeenOn),
      leftOn: current.leftOn.flatMap { left in other.leftOn.map { Swift.min(left, $0) } },
      createdAt: current.createdAt, updatedAt: updatedAt,
      mentions: { let value = Swift.max(current.mentions ?? 0, other.mentions ?? 0); return value == 0 ? nil : value }(),
      pageURL: (current.leftOn == nil) != (other.leftOn == nil) ? preferred.pageURL : preferred.pageURL ?? fallback.pageURL)
  }
}

extension PlaceListOperations {
  public static func addEntry(_ fields: PlaceListEntryFields, placeID: UUID, listID: UUID,
    now: Date, in db: Database) throws {
    guard let list = try PlaceList.find(listID).fetchOne(db), list.coverage == nil,
      let place = try Place.find(placeID).fetchOne(db), place.householdID == list.householdID
    else { throw PlaceListEntryError.invalidList }
    let fields = try fields.normalized(for: list)
    let id = PlaceListEntry.id(listID: listID, placeID: placeID)
    var entry = try PlaceListEntry.find(id).fetchOne(db) ?? PlaceListEntry(id: id, listID: listID,
      placeID: placeID, rank: nil, nameAsListed: fields.nameAsListed,
      firstSeenOn: StayRules.normalized(now, calendar: Calendar(identifier: .gregorian)),
      createdAt: now, updatedAt: now)
    entry.leftOn = nil
    entry.apply(fields, now: now)
    try PlaceListEntry.upsert { PlaceListEntry.Draft(entry) }.execute(db)
  }

  public static func editEntry(_ entryID: UUID, fields: PlaceListEntryFields, now: Date, in db: Database) throws {
    guard var entry = try PlaceListEntry.find(entryID).fetchOne(db),
      let list = try PlaceList.find(entry.listID).fetchOne(db) else { throw PlaceListEntryError.invalidList }
    var normalized = try fields.normalized(for: list)
    if !fields.ratingEdited { normalized.ratingAsListed = entry.ratingAsListed }
    entry.apply(normalized, now: now)
    try PlaceListEntry.upsert { PlaceListEntry.Draft(entry) }.execute(db)
    if fields.ratingEdited && normalized.ratingAsListed == nil {
      let lists = try PlaceList.where { $0.householdID.eq(list.householdID) }.fetchAll(db)
      let survivors = PlaceListSurvivors.survivorIDs(in: lists)
      let copies = try PlaceListEntry.where { $0.placeID.eq(entry.placeID) }.fetchAll(db)
      for var copy in copies where copy.id != entry.id && copy.ratingAsListed != nil
        && survivors[copy.listID] != nil && survivors[copy.listID] == survivors[list.id] {
        copy.ratingAsListed = nil
        copy.updatedAt = now
        try PlaceListEntry.upsert { PlaceListEntry.Draft(copy) }.execute(db)
      }
    }
  }

}

public enum PlaceListEntryError: Error { case blankName, invalidList }

public struct PlaceListEntryFields: Equatable, Sendable {
  public var nameAsListed: String
  public var rank: Int? = nil
  public var ratingAsListed: String? = nil {
    didSet { ratingEdited = true }
  }
  public var ratingEdited = true
  public var detailsAsListed: String? = nil
  public var blurb: String? = nil
  public var pageURL: String? = nil

  public init(nameAsListed: String, rank: Int? = nil, ratingAsListed: String? = nil,
    detailsAsListed: String? = nil, blurb: String? = nil, pageURL: String? = nil) {
    self.nameAsListed = nameAsListed; self.rank = rank; self.ratingAsListed = ratingAsListed
    self.detailsAsListed = detailsAsListed; self.blurb = blurb; self.pageURL = pageURL
  }

  public init(_ entry: PlaceListEntry) {
    self.init(nameAsListed: entry.nameAsListed, rank: entry.rank, ratingAsListed: entry.ratingAsListed,
      detailsAsListed: entry.detailsAsListed, blurb: entry.blurb, pageURL: entry.pageURL)
    ratingEdited = false
  }

  fileprivate func normalized(for list: PlaceList) throws -> Self {
    func clean(_ value: String?) -> String? {
      value.flatMap {
        let trimmed = $0.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
      }
    }
    guard let name = clean(nameAsListed) else { throw PlaceListEntryError.blankName }
    var result = self
    result.nameAsListed = name
    result.ratingAsListed = clean(ratingAsListed)
    result.detailsAsListed = clean(detailsAsListed)
    result.blurb = clean(blurb)
    let page = clean(pageURL).map(PlaceListPageIdentity.canonical)
    result.pageURL = page == PlaceListPageIdentity.canonical(list.pageURL) ? nil : page
    return result
  }
}

extension PlaceListEntry {
  fileprivate mutating func apply(_ fields: PlaceListEntryFields, now: Date) {
    nameAsListed = fields.nameAsListed; rank = fields.rank; ratingAsListed = fields.ratingAsListed
    detailsAsListed = fields.detailsAsListed; blurb = fields.blurb; pageURL = fields.pageURL; updatedAt = now
  }
}

extension PlaceListPages {
  public static func pages(of list: PlaceList, entries: [PlaceListEntry]) -> [String] {
    var pages = [PlaceListPageIdentity.canonical(list.pageURL)]
    for entry in entries.sorted(by: { $0.firstSeenOn == $1.firstSeenOn
      ? $0.id.uuidString < $1.id.uuidString : $0.firstSeenOn < $1.firstSeenOn }) {
      if let page = entry.pageURL.map(PlaceListPageIdentity.canonical), !pages.contains(page) { pages.append(page) }
    }
    return pages
  }
}
