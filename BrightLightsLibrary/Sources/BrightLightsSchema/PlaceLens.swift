import Foundation
import SQLiteData

@Table
public struct PlaceLens: Identifiable, Equatable, Sendable {
  public let id: UUID
  public var householdID: UUID
  public var name: String
  public var baseQuery: String
  public var showsRemainder: Bool
  public var position: Int
  public var createdAt: Date
  public var updatedAt: Date

  public init(id: UUID, householdID: UUID, name: String, baseQuery: String, showsRemainder: Bool = true,
    position: Int, createdAt: Date, updatedAt: Date) {
    self.id = id; self.householdID = householdID; self.name = name; self.baseQuery = baseQuery
    self.showsRemainder = showsRemainder; self.position = position; self.createdAt = createdAt; self.updatedAt = updatedAt
  }
}

@Table("placeLensShelves")
public struct PlaceLensShelf: Identifiable, Equatable, Sendable {
  public let id: UUID
  public var lensID: UUID
  public var title: String?
  public var query: String
  public var position: Int
  public var createdAt: Date
  public var updatedAt: Date

  public init(id: UUID, lensID: UUID, title: String? = nil, query: String, position: Int,
    createdAt: Date, updatedAt: Date) {
    self.id = id; self.lensID = lensID; self.title = title; self.query = query; self.position = position
    self.createdAt = createdAt; self.updatedAt = updatedAt
  }
}

public enum PlaceLensOperations {
  public static func create(id: UUID, householdID: UUID, name: String, baseQuery: String, now: Date, in db: Database) throws -> PlaceLens {
    let position = (try PlaceLens.where { $0.householdID.eq(householdID) }.fetchAll(db).map(\.position).max() ?? -1) + 1
    let lens = PlaceLens(id: id, householdID: householdID, name: name, baseQuery: baseQuery, position: position,
      createdAt: now, updatedAt: now)
    try PlaceLens.insert { PlaceLens.Draft(lens) }.execute(db)
    return lens
  }

  public static func rename(_ id: UUID, name: String, now: Date, in db: Database) throws {
    try PlaceLens.where { $0.id.eq(id) }.update { $0.name = #bind(name); $0.updatedAt = #bind(now) }.execute(db)
  }

  public static func delete(_ id: UUID, in db: Database) throws { try PlaceLens.find(id).delete().execute(db) }

  public static func setShowsRemainder(_ id: UUID, _ value: Bool, now: Date, in db: Database) throws {
    try PlaceLens.where { $0.id.eq(id) }.update { $0.showsRemainder = #bind(value); $0.updatedAt = #bind(now) }.execute(db)
  }

  public static func setBaseQuery(_ id: UUID, query: String, now: Date, in db: Database) throws {
    try PlaceLens.where { $0.id.eq(id) }.update { $0.baseQuery = #bind(query); $0.updatedAt = #bind(now) }.execute(db)
  }

  public static func addShelf(id: UUID, lensID: UUID, query: String, title: String? = nil, now: Date, in db: Database) throws -> PlaceLensShelf {
    let shelves = try PlaceLensShelf.where { $0.lensID.eq(lensID) }.fetchAll(db)
    let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
    let shelf = PlaceLensShelf(id: id, lensID: lensID, title: trimmedTitle?.isEmpty == false ? trimmedTitle : nil,
      query: query, position: (shelves.map(\.position).max() ?? -1) + 1,
      createdAt: now, updatedAt: now)
    try PlaceLensShelf.insert { PlaceLensShelf.Draft(shelf) }.execute(db)
    try touch(lensID, now: now, in: db)
    return shelf
  }

  public static func renameShelf(_ id: UUID, title: String, now: Date, in db: Database) throws {
    guard let shelf = try PlaceLensShelf.find(id).fetchOne(db) else { return }
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    try PlaceLensShelf.where { $0.id.eq(id) }.update {
      $0.title = #bind(trimmed.isEmpty ? nil : trimmed); $0.updatedAt = #bind(now)
    }.execute(db)
    try touch(shelf.lensID, now: now, in: db)
  }

  public static func setShelfQuery(_ id: UUID, query: String, title: String, now: Date, in db: Database) throws {
    guard let shelf = try PlaceLensShelf.find(id).fetchOne(db) else { return }
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    try PlaceLensShelf.where { $0.id.eq(id) }.update {
      $0.query = #bind(query); $0.title = #bind(trimmed.isEmpty ? nil : trimmed); $0.updatedAt = #bind(now)
    }.execute(db)
    try touch(shelf.lensID, now: now, in: db)
  }

  public static func removeShelf(_ id: UUID, now: Date, in db: Database) throws {
    guard let shelf = try PlaceLensShelf.find(id).fetchOne(db) else { return }
    try PlaceLens.find(shelf.lensID).update { $0.updatedAt = #bind(now) }.execute(db)
    try PlaceLensShelf.find(id).delete().execute(db)
  }

  public static func moveShelf(_ id: UUID, to offset: Int, now: Date, in db: Database) throws {
    guard let selected = try PlaceLensShelf.find(id).fetchOne(db) else { return }
    var shelves = try PlaceLensShelf.where { $0.lensID.eq(selected.lensID) }.fetchAll(db).sorted(by: order)
    guard let source = shelves.firstIndex(where: { $0.id == id }) else { return }
    let shelf = shelves.remove(at: source)
    shelves.insert(shelf, at: max(0, min(offset, shelves.count)))
    for (position, row) in shelves.enumerated() where row.position != position {
      try PlaceLensShelf.where { $0.id.eq(row.id) }.update { $0.position = #bind(position); $0.updatedAt = #bind(now) }.execute(db)
    }
    try touch(selected.lensID, now: now, in: db)
  }

  public static func reorderShelves(_ ids: [UUID], lensID: UUID, now: Date, in db: Database) throws {
    let current = ordered(try PlaceLensShelf.where { $0.lensID.eq(lensID) }.fetchAll(db))
    let byID = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
    guard ids.count == current.count, Set(ids) == Set(byID.keys) else { return }
    for (position, id) in ids.enumerated() where byID[id]?.position != position {
      try PlaceLensShelf.where { $0.id.eq(id) }.update { $0.position = #bind(position); $0.updatedAt = #bind(now) }.execute(db)
    }
    try touch(lensID, now: now, in: db)
  }

  public static func ordered(_ shelves: [PlaceLensShelf]) -> [PlaceLensShelf] { shelves.sorted(by: order) }

  /// The gallery's order: `position`, then `createdAt`, then `id`, as shelves are ordered.
  public static func ordered(_ lenses: [PlaceLens]) -> [PlaceLens] {
    lenses.sorted { lhs, rhs in
      if lhs.position != rhs.position { return lhs.position < rhs.position }
      if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
      return lhs.id.uuidString < rhs.id.uuidString
    }
  }

  public static func order(_ lhs: PlaceLensShelf, _ rhs: PlaceLensShelf) -> Bool {
    if lhs.position != rhs.position { return lhs.position < rhs.position }
    if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
    return lhs.id.uuidString < rhs.id.uuidString
  }

  /// Repoints IDs after a merge. Unreadable queries are preserved for later repair.
  public static func repoint(householdID: UUID, labelID: UUID? = nil, listID: UUID? = nil,
    to survivorID: UUID, now: Date, in db: Database) throws {
    let lenses = try PlaceLens.where { $0.householdID.eq(householdID) }.fetchAll(db)
    for lens in lenses {
      if let query = try? PlaceQuery.decode(lens.baseQuery), let rewritten = rewrite(query, labelID: labelID, listID: listID, to: survivorID),
        let encoded = try? rewritten.encode() {
        try PlaceLens.where { $0.id.eq(lens.id) }.update { $0.baseQuery = #bind(encoded); $0.updatedAt = #bind(now) }.execute(db)
      }
      for shelf in try PlaceLensShelf.where({ $0.lensID.eq(lens.id) }).fetchAll(db) {
        if let query = try? PlaceQuery.decode(shelf.query), let rewritten = rewrite(query, labelID: labelID, listID: listID, to: survivorID),
          let encoded = try? rewritten.encode() {
          try PlaceLensShelf.where { $0.id.eq(shelf.id) }.update { $0.query = #bind(encoded); $0.updatedAt = #bind(now) }.execute(db)
        }
      }
    }
  }

  private static func rewrite(_ query: PlaceQuery, labelID: UUID?, listID: UUID?, to survivorID: UUID) -> PlaceQuery? {
    var result = query
    if let labelID, result.labelIDs.remove(labelID) != nil { result.labelIDs.insert(survivorID); return result }
    if let listID, result.listIDs.remove(listID) != nil { result.listIDs.insert(survivorID); return result }
    return nil
  }

  private static func touch(_ id: UUID, now: Date, in db: Database) throws {
    try PlaceLens.find(id).update { $0.updatedAt = #bind(now) }.execute(db)
  }
}
