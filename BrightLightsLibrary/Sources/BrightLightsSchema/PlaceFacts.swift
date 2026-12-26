import BookingWindowKit
import Foundation
import SQLiteData

public enum PlaceBusinessStatus: String, Codable, QueryBindable, CaseIterable, Sendable {
  case open
  case temporarilyClosed
  case closed
}

public struct PlaceSource: Codable, Equatable, Sendable {
  public var url: String
  public var quote: String?
  public var at: Date

  public init(url: String, quote: String? = nil, at: Date) {
    self.url = url
    self.quote = quote
    self.at = at
  }
}

public struct PlaceSourcedText: Codable, Equatable, Identifiable, Sendable {
  public var value: String
  public var source: PlaceSource
  public var id: String { "\(value):\(source.url):\(source.at.timeIntervalSince1970)" }

  public init(value: String, source: PlaceSource) {
    self.value = value
    self.source = source
  }
}

public struct PlaceRating: Codable, Equatable, Sendable, Identifiable {
  public var site: String
  public var value: Double
  public var scale: Double
  public var count: Int
  public var url: String
  public var seenAt: Date
  public var id: String { site }

  public init(site: String, value: Double, scale: Double, count: Int, url: String, seenAt: Date) {
    self.site = site
    self.value = value
    self.scale = scale
    self.count = count
    self.url = url
    self.seenAt = seenAt
  }
}

public enum RefreshField: String, Codable, CaseIterable, Sendable {
  case status, hours, website, price, knownFor = "known_for", ratings, menu, booking
}

public struct PlaceDossier: Codable, Equatable, Sendable {
  public struct Sources: Codable, Equatable, Sendable {
    public var businessStatus: PlaceSource?
    public var priceLevel: PlaceSource?
    public var websiteURL: PlaceSource?
    public var bookingURL: PlaceSource?

    public init(businessStatus: PlaceSource? = nil, priceLevel: PlaceSource? = nil,
      websiteURL: PlaceSource? = nil, bookingURL: PlaceSource? = nil) {
      self.businessStatus = businessStatus
      self.priceLevel = priceLevel
      self.websiteURL = websiteURL
      self.bookingURL = bookingURL
    }
  }

  public struct Declined: Codable, Equatable, Sendable, Identifiable {
    public var field: String
    public var valueKey: String
    public var at: Date
    public var id: String { "\(field):\(valueKey):\(at.timeIntervalSince1970)" }

    public init(field: String, valueKey: String, at: Date) {
      self.field = field
      self.valueKey = valueKey
      self.at = at
    }
  }

  public let version: Int
  public var knownFor: PlaceSourcedText?
  public var dishes: [PlaceSourcedText]
  public var ratings: [PlaceRating]
  public var menuURL: PlaceSourcedText?
  public var walkInOnly: Bool
  public var sources: Sources
  public var declined: [Declined]
  public var lookedUp: [RefreshField: Date]

  private enum CodingKeys: String, CodingKey {
    case version = "v", knownFor, dishes, ratings, menuURL, walkInOnly, sources, declined, lookedUp
  }

  public static let empty = PlaceDossier()

  public init(knownFor: PlaceSourcedText? = nil, dishes: [PlaceSourcedText] = [],
    ratings: [PlaceRating] = [], menuURL: PlaceSourcedText? = nil, walkInOnly: Bool = false,
    sources: Sources = Sources(), declined: [Declined] = [], lookedUp: [RefreshField: Date] = [:]) {
    version = 1
    self.knownFor = knownFor
    self.dishes = Array(dishes.prefix(5))
    self.ratings = ratings
    self.menuURL = menuURL
    self.walkInOnly = walkInOnly
    self.sources = sources
    self.declined = declined
    self.lookedUp = lookedUp
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    version = try c.decode(Int.self, forKey: .version)
    knownFor = try c.decodeIfPresent(PlaceSourcedText.self, forKey: .knownFor)
    dishes = try c.decode([PlaceSourcedText].self, forKey: .dishes)
    ratings = try c.decode([PlaceRating].self, forKey: .ratings)
    menuURL = try c.decodeIfPresent(PlaceSourcedText.self, forKey: .menuURL)
    walkInOnly = try c.decode(Bool.self, forKey: .walkInOnly)
    sources = try c.decode(Sources.self, forKey: .sources)
    declined = try c.decode([Declined].self, forKey: .declined)
    lookedUp = try c.decodeIfPresent([RefreshField: Date].self, forKey: .lookedUp) ?? [:]
  }

  public var isEmpty: Bool {
    knownFor == nil && dishes.isEmpty && ratings.isEmpty && menuURL == nil && !walkInOnly
      && sources == Sources() && declined.isEmpty && lookedUp.isEmpty
  }

  public static func decode(_ encoded: String?) -> Self {
    guard let encoded, let data = encoded.data(using: .utf8),
      let dossier = try? JSONDecoder().decode(Self.self, from: data), dossier.version == 1
    else { return .empty }
    return dossier
  }

  public func encoded() -> String? {
    guard !isEmpty, let data = try? JSONEncoder().encode(self) else { return nil }
    return String(data: data, encoding: .utf8)
  }
}

public struct PlaceBookingWindow: Codable, Equatable, Sendable {
  public enum Source: String, Codable, Sendable {
    case chat
    case hand
  }

  public var rule: BookingWindowRule
  public var timeZoneID: String
  public var source: Source
  public var sourceURL: String?
  public var quote: String?
  public var foundAt: Date

  public init(rule: BookingWindowRule, timeZoneID: String, source: Source,
    sourceURL: String? = nil, quote: String? = nil, foundAt: Date) {
    self.rule = rule
    self.timeZoneID = timeZoneID
    self.source = source
    self.sourceURL = source == .chat ? sourceURL : nil
    self.quote = source == .chat ? quote : nil
    self.foundAt = foundAt
  }

  public static func decode(_ encoded: String?) -> Self? {
    guard let encoded, let data = encoded.data(using: .utf8) else { return nil }
    return try? JSONDecoder().decode(Self.self, from: data)
  }

  public func encoded() -> String? {
    guard let data = try? JSONEncoder().encode(self) else { return nil }
    return String(data: data, encoding: .utf8)
  }
}

public struct PlaceFacts: Equatable, Sendable {
  public var businessStatus: PlaceBusinessStatus?
  public var priceLevel: Int?
  public var bookingWindow: PlaceBookingWindow?
  public var bookingURL: String?
  public var dossier: PlaceDossier
  public var refreshedAt: Date?

  public init?(businessStatus: PlaceBusinessStatus? = nil, priceLevel: Int? = nil,
    bookingWindow: PlaceBookingWindow? = nil, bookingURL: String? = nil,
    dossier: PlaceDossier = .empty, refreshedAt: Date? = nil) {
    guard businessStatus == nil || dossier.sources.businessStatus != nil,
      priceLevel == nil || dossier.sources.priceLevel != nil,
      bookingURL == nil || dossier.sources.bookingURL != nil,
      priceLevel.map({ (1...4).contains($0) }) ?? true
    else { return nil }
    self.businessStatus = businessStatus
    self.priceLevel = priceLevel
    self.bookingWindow = bookingWindow
    self.bookingURL = bookingURL
    self.dossier = dossier
    self.refreshedAt = refreshedAt
  }

  public static let empty = PlaceFacts()!
}

extension PlaceFacts {
  /// Combines facts for the same place, keeping each existing value and its source together.
  public func fillingMissing(from other: Self) -> Self {
    var result = self
    if businessStatus == nil {
      result.businessStatus = other.businessStatus
      result.dossier.sources.businessStatus = other.dossier.sources.businessStatus
    }
    if priceLevel == nil {
      result.priceLevel = other.priceLevel
      result.dossier.sources.priceLevel = other.dossier.sources.priceLevel
    }
    if bookingURL == nil {
      result.bookingURL = other.bookingURL
      result.dossier.sources.bookingURL = other.dossier.sources.bookingURL
    }
    if bookingWindow == nil && !dossier.walkInOnly {
      result.bookingWindow = other.bookingWindow
      result.dossier.walkInOnly = other.dossier.walkInOnly
    }
    result.dossier.knownFor = dossier.knownFor ?? other.dossier.knownFor
    if dossier.dishes.isEmpty { result.dossier.dishes = other.dossier.dishes }
    result.dossier.menuURL = dossier.menuURL ?? other.dossier.menuURL
    for rating in other.dossier.ratings where !result.dossier.ratings.contains(where: {
      $0.site.localizedCaseInsensitiveCompare(rating.site) == .orderedSame
    }) {
      result.dossier.ratings.append(rating)
    }
    var declined = Set(dossier.declined.map { "\($0.field)|\($0.valueKey)" })
    for item in other.dossier.declined where declined.insert("\(item.field)|\(item.valueKey)").inserted {
      result.dossier.declined.append(item)
    }
    for (field, date) in other.dossier.lookedUp {
      result.dossier.lookedUp[field] = max(result.dossier.lookedUp[field] ?? date, date)
    }
    result.refreshedAt = [refreshedAt, other.refreshedAt].compactMap { $0 }.max()
    return result
  }
}

public enum PlaceFact: Equatable, Sendable {
  case businessStatus
  case priceLevel
  case knownFor
  case dishes
  case rating(site: String)
  case bookingWindow
  case bookingURL
  case menuURL
  case walkInOnly

  var field: String {
    switch self {
    case .businessStatus: "businessStatus"
    case .priceLevel: "priceLevel"
    case .knownFor: "knownFor"
    case .dishes: "dishes"
    case let .rating(site): "rating:\(site)"
    case .bookingWindow: "bookingWindow"
    case .bookingURL: "bookingURL"
    case .menuURL: "menuURL"
    case .walkInOnly: "walkInOnly"
    }
  }
}

// The values travel with their sources in the synced dossier. The columns remain
// available to older builds and queries.
extension PlaceFacts {
  private struct StoredDossier: Codable {
    struct Values: Codable {
      var businessStatus: String?
      var priceLevel: Int?
      var bookingURL: String?
    }
    var values: Values?
    var dossier: PlaceDossier

    private enum CodingKeys: String, CodingKey { case values }

    init(dossier: PlaceDossier, values: Values) {
      self.dossier = dossier
      self.values = values
    }

    init(from decoder: any Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      values = try? c.decodeIfPresent(Values.self, forKey: .values)
      dossier = try PlaceDossier(from: decoder)
    }

    func encode(to encoder: any Encoder) throws {
      try dossier.encode(to: encoder)
      var c = encoder.container(keyedBy: CodingKeys.self)
      try c.encodeIfPresent(values, forKey: .values)
    }
  }

  public func encodedDossier() -> String? {
    guard !dossier.isEmpty else { return nil }
    let values = StoredDossier.Values(businessStatus: businessStatus?.rawValue,
      priceLevel: priceLevel, bookingURL: bookingURL)
    guard let data = try? JSONEncoder().encode(StoredDossier(dossier: dossier, values: values)) else { return nil }
    return String(decoding: data, as: UTF8.self)
  }

  public static func read(businessStatus: PlaceBusinessStatus?, priceLevel: Int?,
    bookingWindow: PlaceBookingWindow?, bookingURL: String?, dossierEncoded: String?, refreshedAt: Date?) -> Self {
    let stored = dossierEncoded.flatMap { try? JSONDecoder().decode(StoredDossier.self, from: Data($0.utf8)) }
    let dossier = stored.flatMap { $0.dossier.version == 1 ? $0.dossier : nil } ?? .empty
    let values = stored?.dossier.version == 1 ? stored?.values : nil
    let status = values?.businessStatus.map { PlaceBusinessStatus(rawValue: $0) } ?? businessStatus
    let price = values?.priceLevel ?? priceLevel
    return Self(businessStatus: dossier.sources.businessStatus == nil ? nil : status,
      priceLevel: dossier.sources.priceLevel == nil ? nil : price.flatMap { (1...4).contains($0) ? $0 : nil },
      bookingWindow: dossier.walkInOnly ? nil : bookingWindow,
      bookingURL: dossier.sources.bookingURL == nil ? nil : values?.bookingURL ?? bookingURL,
      dossier: dossier, refreshedAt: refreshedAt) ?? .empty
  }
}
