import Foundation
import ImagingKit
import SQLiteData

public enum PlaceImageSource: String, QueryBindable, CaseIterable, Sendable {
  case list
  case website
  case chat
  case photos
}

@Table
public struct PlaceImage: Identifiable, Equatable, Sendable {
  public let id: UUID
  public var placeID: Place.ID
  public var display: Data
  public var thumbnail: Data
  public var width: Int
  public var height: Int
  public var sourceKind: PlaceImageSource
  public var sourceURL: String?
  public var position: Int
  public var createdAt: Date

  public init(id: UUID, placeID: UUID, image: ProcessedImage, sourceKind: PlaceImageSource,
    sourceURL: String? = nil, position: Int = 0, createdAt: Date) {
    self.id = id; self.placeID = placeID; display = image.display; thumbnail = image.thumbnail
    width = image.width; height = image.height; self.sourceKind = sourceKind
    self.sourceURL = sourceURL; self.position = position; self.createdAt = createdAt
  }
}

public enum PlaceImageError: Error, LocalizedError, Equatable, Sendable {
  case full
  case placeMissing

  public var errorDescription: String? {
    switch self {
    case .full: "A place can have up to \(PlaceImageOperations.limit) pictures."
    case .placeMissing: "This place has been deleted."
    }
  }
}

public protocol PlaceImageOrderable {
  var id: UUID { get }
  var position: Int { get }
  var createdAt: Date { get }
}

extension PlaceImage: PlaceImageOrderable {}

public enum PlaceImageOrder {
  public static func sorted<Image: PlaceImageOrderable>(_ images: [Image]) -> [Image] {
    images.sorted {
      if $0.position != $1.position { return $0.position < $1.position }
      if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
      return $0.id.uuidString < $1.id.uuidString
    }
  }

  /// The order to show while a gesture's write catches up with the fetch: `localOrder` first, then any fetched
  /// image it doesn't name (a picture added or synced meanwhile), so a stale local order never hides a row.
  public static func displayed<Image: PlaceImageOrderable>(_ images: [Image], localOrder: [UUID]?) -> [Image] {
    let fetched = sorted(images)
    guard let localOrder else { return fetched }
    let byID = Dictionary(uniqueKeysWithValues: fetched.map { ($0.id, $0) })
    let named = Set(localOrder)
    return localOrder.compactMap { byID[$0] } + fetched.filter { !named.contains($0.id) }
  }
}

public enum PlaceImageOperations {
  public static let limit = 4

  public struct FoundImage: Equatable, Sendable {
    public var image: ProcessedImage
    public var sourceURL: URL

    public init(image: ProcessedImage, sourceURL: URL) {
      self.image = image
      self.sourceURL = sourceURL
    }
  }

  @discardableResult
  public static func add(_ image: ProcessedImage, to placeID: UUID, source: PlaceImageSource,
    sourceURL: String? = nil, now: Date, id: UUID, in db: Database) throws -> PlaceImage {
    guard try Place.find(placeID).fetchOne(db) != nil else { throw PlaceImageError.placeMissing }
    let images = try images(for: placeID, in: db)
    guard images.count < limit else { throw PlaceImageError.full }
    let row = PlaceImage(id: id, placeID: placeID, image: image, sourceKind: source,
      sourceURL: sourceURL, position: images.count, createdAt: now)
    try save(images, in: db)
    try PlaceImage.upsert { PlaceImage.Draft(row) }.execute(db)
    return row
  }

  @discardableResult
  public static func addIfNone(_ image: ProcessedImage, to placeID: UUID, source: PlaceImageSource,
    sourceURL: String? = nil, now: Date, id: UUID, in db: Database) throws -> PlaceImage? {
    guard try Place.find(placeID).fetchOne(db) != nil, try images(for: placeID, in: db).isEmpty else { return nil }
    let row = PlaceImage(id: id, placeID: placeID, image: image, sourceKind: source,
      sourceURL: sourceURL, position: 0, createdAt: now)
    try PlaceImage.upsert { PlaceImage.Draft(row) }.execute(db)
    return row
  }

  /// Adds discovered website pictures only when the place still has no pictures.
  /// The existence and empty-gallery checks share the caller's transaction.
  @discardableResult
  public static func addFoundIfNone(
    _ foundImages: [FoundImage], to placeID: UUID, source: PlaceImageSource, now: Date,
    makeID: @Sendable () -> UUID, in db: Database
  ) throws -> [PlaceImage] {
    guard try Place.find(placeID).fetchOne(db) != nil,
      try images(for: placeID, in: db).isEmpty
    else { return [] }

    var added: [PlaceImage] = []
    var seen = Set<String>()
    for found in foundImages.prefix(limit) where seen.insert(found.sourceURL.absoluteString).inserted {
      added.append(try add(
        found.image, to: placeID, source: source, sourceURL: found.sourceURL.absoluteString,
        now: now, id: makeID(), in: db
      ))
    }
    return added
  }

  /// Appends discovered pictures in order, skipping URLs already present and
  /// stopping when the place reaches its four-picture limit.
  @discardableResult
  public static func addFound(
    _ foundImages: [FoundImage], to placeID: UUID, source: PlaceImageSource, now: Date,
    makeID: @Sendable () -> UUID, in db: Database
  ) throws -> [PlaceImage] {
    guard try Place.find(placeID).fetchOne(db) != nil else { throw PlaceImageError.placeMissing }
    let existing = try images(for: placeID, in: db)
    var seen = Set(existing.compactMap(\.sourceURL))
    var added: [PlaceImage] = []
    for found in foundImages where added.count < limit - existing.count {
      guard seen.insert(found.sourceURL.absoluteString).inserted else { continue }
      let image = try add(
        found.image, to: placeID, source: source, sourceURL: found.sourceURL.absoluteString,
        now: now, id: makeID(), in: db
      )
      added.append(image)
    }
    return added
  }

  public static func makeCover(_ id: UUID, in db: Database) throws {
    guard let image = try PlaceImage.find(id).fetchOne(db) else { return }
    var rows = try images(for: image.placeID, in: db)
    guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
    rows.insert(rows.remove(at: index), at: 0)
    try save(rows, in: db)
  }

  public static func move(placeID: UUID, fromOffsets: IndexSet, toOffset: Int, in db: Database) throws {
    var rows = try images(for: placeID, in: db)
    let moving = fromOffsets.sorted().map { rows[$0] }
    for index in fromOffsets.sorted(by: >) { rows.remove(at: index) }
    let insertion = max(0, min(rows.count, toOffset - fromOffsets.filter { $0 < toOffset }.count))
    rows.insert(contentsOf: moving, at: insertion)
    try save(rows, in: db)
  }

  public static func remove(_ id: UUID, in db: Database) throws {
    guard let image = try PlaceImage.find(id).fetchOne(db) else { return }
    try PlaceImage.delete().where { $0.id.eq(id) }.execute(db)
    try save(try images(for: image.placeID, in: db), in: db)
  }

  public static func images(for placeID: UUID, in db: Database) throws -> [PlaceImage] {
    PlaceImageOrder.sorted(try PlaceImage.where { $0.placeID.eq(placeID) }.fetchAll(db))
  }

  /// Renumbers the place's pictures 0, 1, 2… in the given order. Only a row whose position changes is written,
  /// so an unchanged picture isn't re-sent to CloudKit.
  private static func save(_ images: [PlaceImage], in db: Database) throws {
    for (position, image) in images.enumerated() where image.position != position {
      try PlaceImage.where { $0.id.eq(image.id) }.update { $0.position = position }.execute(db)
    }
  }
}

public struct PlaceImageCover: Identifiable, Equatable, Sendable {
  public var id: UUID
  public var placeID: UUID
  public var thumbnail: Data
}

@Selection
public struct PlaceImageCoverRow: Identifiable, Equatable, Sendable, PlaceImageOrderable {
  public var id: UUID
  public var placeID: UUID
  public var thumbnail: Data
  public var position: Int
  public var createdAt: Date
}

public enum PlaceImageCoverProjection {
  public static let query = {
    PlaceImage.order(by: \.position)
      .select { PlaceImageCoverRow.Columns(
        id: $0.id, placeID: $0.placeID, thumbnail: $0.thumbnail,
        position: $0.position, createdAt: $0.createdAt
      ) }
  }()

  public static func make(_ images: [PlaceImageCoverRow]) -> [Place.ID: PlaceImageCover] {
    Dictionary(grouping: images, by: \.placeID).compactMapValues { rows in
      guard let first = PlaceImageOrder.sorted(rows).first else { return nil }
      return PlaceImageCover(id: first.id, placeID: first.placeID, thumbnail: first.thumbnail)
    }
  }
}
