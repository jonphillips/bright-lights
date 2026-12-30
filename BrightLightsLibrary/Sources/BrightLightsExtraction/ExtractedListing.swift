import Foundation

public struct ExtractedListing: Codable, Sendable, Equatable, Identifiable {
  public enum Time: Codable, Sendable, Equatable {
    case day(Date)
    case performance(Date)
    case run(opens: Date, closes: Date)
  }

  public enum Status: String, Codable, Sendable {
    case listed
    case soldOut
    case cancelled
  }

  public enum Rung: String, Codable, Sendable {
    case jsonLD
    case adapter
    case model
  }

  public var id: String { stableKey }
  public var stableKey: String
  public var title: String
  public var performers: [String]
  public var room: String?
  public var time: Time
  public var eventURL: URL?
  public var ticketURL: URL?
  public var onSaleDate: Date?
  public var status: Status
  public var rung: Rung

  public init(
    stableKey: String,
    title: String,
    performers: [String] = [],
    room: String? = nil,
    time: Time,
    eventURL: URL? = nil,
    ticketURL: URL? = nil,
    onSaleDate: Date? = nil,
    status: Status = .listed,
    rung: Rung
  ) {
    self.stableKey = stableKey
    self.title = title
    self.performers = performers
    self.room = room
    self.time = time
    self.eventURL = eventURL
    self.ticketURL = ticketURL
    self.onSaleDate = onSaleDate
    self.status = status
    self.rung = rung
  }
}

public struct ExtractionResult: Sendable, Equatable {
  public var listings: [ExtractedListing]
  public var eventPages: [EventPageLink]
  public var warnings: [String]
  public var complete: Bool

  public init(listings: [ExtractedListing], eventPages: [EventPageLink] = [], warnings: [String] = [], complete: Bool = true) {
    self.listings = listings
    self.eventPages = eventPages
    self.warnings = warnings
    self.complete = complete
  }
}

public struct EventPageLink: Sendable, Equatable {
  public var url: URL
  public var day: Date
  public var title: String
  public var lastDay: Date?

  public init(url: URL, day: Date, title: String, lastDay: Date? = nil) {
    self.url = url; self.day = day; self.title = title; self.lastDay = lastDay
  }

  public func stableKey(sourceID: String) -> String {
    "\(sourceID):\(ExtractedListingFactory.canonicalIdentity(url.absoluteString, relativeTo: nil))"
  }
}

public struct SourceDescriptor: Sendable, Equatable {
  public enum Adapter: String, Sendable, Codable {
    case mercuryEast
    case aegAXS
    case caveatJSON
    case eventbriteOrganizer
    case spacecraftEvents
    case atgWhatsOn

    public var returnsEventPages: Bool { self == .spacecraftEvents || self == .atgWhatsOn }
  }

  public var id: String
  public var adapter: Adapter?
  public var registeredHosts: [String]
  public var excludedHosts: [String]
  public var adapterVenue: String?

  public init(
    id: String,
    adapter: Adapter? = nil,
    registeredHosts: [String] = [],
    excludedHosts: [String] = [],
    adapterVenue: String? = nil
  ) {
    self.id = id
    self.adapter = adapter
    self.registeredHosts = registeredHosts
    self.excludedHosts = excludedHosts
    self.adapterVenue = adapterVenue
  }
}

public enum PageDocument: Sendable, Equatable {
  case html(String)
  case json(String)

  var rawValue: String {
    switch self {
    case let .html(value), let .json(value): value
    }
  }
}

public extension ExtractedListing.Time {
  static func fromStart(_ date: Date) -> Self {
    // A real midnight performance also reads as time not stated (ADR-0004 A2).
    date == startOfNewYorkDay(date) ? .day(date) : .performance(date)
  }

  static func startOfNewYorkDay(_ date: Date) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar.startOfDay(for: date)
  }

  static func endOfNewYorkDay(_ date: Date) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))!
  }
}
