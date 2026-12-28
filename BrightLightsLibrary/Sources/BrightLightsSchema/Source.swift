import Foundation
import BrightLightsExtraction
import SQLiteData

public enum SourceMode: String, QueryBindable, CaseIterable, Sendable {
  case automated
  case manual
}

public enum SourceCheckOutcome: String, QueryBindable, CaseIterable, Sendable {
  case never
  case succeeded
  case failed
}

@Table
public struct Source: Identifiable, Equatable, Sendable {
  public static let manualLookFailureThreshold = 3 // The M1 S3 consecutive-failure rule.
  public static let checkNoteCharacterLimit = 500 // The M1 S3 persisted note limit.
  public let id: UUID
  public var householdID: Household.ID
  public var registryID: String
  public var name: String
  public var type: String
  public var priority: String
  public var area: String
  public var mode: SourceMode
  public var method: String
  public var adapter: String?
  public var adapterVenue: String?
  public var listingURL: String
  public var startPageURL: String?
  public var feedURL: String?
  public var flaggedAt: Date?
  public var flagNote: String?
  public var registeredHosts: String
  public var excludedHosts: String
  public var cadence: String
  public var lastCheckedAt: Date?
  public var lastCheckOutcome: SourceCheckOutcome
  public var lastListingCount: Int?
  public var consecutiveFailures: Int
  public var pagination: String?
  public var retiredAt: Date?
  public var lastContentHash: String?
  public var lastCheckNote: String?
  public var capturePages: String?
  public var createdAt: Date

  public init(
    id: UUID, householdID: UUID, registryID: String, name: String, type: String,
    priority: String, area: String, mode: SourceMode, method: String, adapter: String? = nil,
    adapterVenue: String? = nil, listingURL: String, startPageURL: String? = nil,
    feedURL: String? = nil, flaggedAt: Date? = nil, flagNote: String? = nil, registeredHosts: String,
    excludedHosts: String = "[]", cadence: String, lastCheckedAt: Date? = nil,
    lastCheckOutcome: SourceCheckOutcome = .never, lastListingCount: Int? = nil,
    consecutiveFailures: Int = 0, pagination: String? = nil, retiredAt: Date? = nil,
    lastContentHash: String? = nil, lastCheckNote: String? = nil, capturePages: String? = nil,
    createdAt: Date = .now
  ) {
    self.id = id; self.householdID = householdID; self.registryID = registryID
    self.name = name; self.type = type; self.priority = priority; self.area = area
    self.mode = mode; self.method = method; self.adapter = adapter; self.adapterVenue = adapterVenue
    self.listingURL = listingURL; self.startPageURL = startPageURL; self.feedURL = feedURL
    self.flaggedAt = flaggedAt; self.flagNote = flagNote; self.registeredHosts = registeredHosts
    self.excludedHosts = excludedHosts; self.cadence = cadence
    self.lastCheckedAt = lastCheckedAt; self.lastCheckOutcome = lastCheckOutcome
    self.lastListingCount = lastListingCount; self.consecutiveFailures = consecutiveFailures
    self.pagination = pagination; self.retiredAt = retiredAt
    self.lastContentHash = lastContentHash; self.lastCheckNote = lastCheckNote
    self.capturePages = capturePages
    self.createdAt = createdAt
  }

  public var needsManualLook: Bool {
    consecutiveFailures >= Self.manualLookFailureThreshold
      || (lastCheckOutcome == .failed && lastCheckNote?.hasPrefix("returned no listings (was") == true)
  }
}

public extension Source {
  var pageURL: String { startPageURL ?? listingURL }
  var capturePageList: [CapturePage] { CapturePage.decode(capturePages) }

  var extractionDescriptor: SourceDescriptor {
    func strings(_ value: String) -> [String] {
      (try? JSONDecoder().decode([String].self, from: Data(value.utf8))) ?? []
    }
    return SourceDescriptor(
      id: registryID,
      adapter: adapter.flatMap(SourceDescriptor.Adapter.init(rawValue:)),
      registeredHosts: strings(registeredHosts),
      excludedHosts: strings(excludedHosts),
      adapterVenue: adapterVenue
    )
  }

  static var active: Where<Source> {
    Source.canonical.where { $0.retiredAt.is(nil) }
  }

  /// One stable representative per registry identity. This read-time convergence
  /// also hides duplicate seeds arriving from another device before the next launch.
  static var canonical: Where<Source> {
    Source.where { source in
      !Source.as(EarlierSource.self).where { candidate in
        candidate.registryID.eq(source.registryID)
          && (candidate.createdAt.lt(source.createdAt)
            || (candidate.createdAt.eq(source.createdAt) && candidate.id.lt(source.id)))
      }.exists()
    }
  }
}

public struct CapturePage: Codable, Equatable, Identifiable, Sendable {
  public var title: String
  public var url: String
  public var id: String { url }

  public init(title: String, url: String) { self.title = title; self.url = url }

  public static func decode(_ value: String?) -> [CapturePage] {
    guard let value else { return [] }
    return (try? JSONDecoder().decode([CapturePage].self, from: Data(value.utf8))) ?? []
  }

  public static func encode(_ pages: [CapturePage]) -> String? {
    guard !pages.isEmpty, let data = try? JSONEncoder().encode(pages) else { return nil }
    return String(data: data, encoding: .utf8)
  }

  public static func adding(_ page: CapturePage, to pages: [CapturePage]) -> [CapturePage] {
    guard let key = canonicalURL(page.url), !pages.contains(where: { canonicalURL($0.url) == key }) else { return pages }
    return pages + [page]
  }

  public static func page(fromTypedURL value: String, for source: Source) -> CapturePage? {
    let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard var components = URLComponents(string: value),
      let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
      let host = components.host?.lowercased(),
      let data = source.registeredHosts.data(using: .utf8),
      let registeredHosts = try? JSONDecoder().decode([String].self, from: data),
      registeredHosts.contains(where: { registeredHost in
        let registeredHost = registeredHost.lowercased()
        return host == registeredHost || host.hasSuffix(".\(registeredHost)")
      })
    else { return nil }
    components.scheme = scheme
    components.host = host
    components.fragment = nil
    guard let url = components.url else { return nil }
    return CapturePage(title: title(from: "", url: url), url: url.absoluteString)
  }

  public static func removing(at offsets: IndexSet, from pages: [CapturePage]) -> [CapturePage] {
    pages.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
  }

  public static func renaming(at index: Int, to title: String, in pages: [CapturePage]) -> [CapturePage] {
    guard pages.indices.contains(index) else { return pages }
    var result = pages
    result[index].title = title
    return result
  }

  public static func moving(_ pages: [CapturePage], ids: [String], before anchor: String?) -> [CapturePage] {
    let moving = ids.compactMap { id in pages.first { $0.id == id } }
    var remaining = pages.filter { !ids.contains($0.id) }
    let insertion = anchor.flatMap { id in remaining.firstIndex { $0.id == id } } ?? remaining.endIndex
    remaining.insert(contentsOf: moving, at: insertion)
    return remaining
  }

  public static func moving(_ pages: [CapturePage], from source: IndexSet, to destination: Int) -> [CapturePage] {
    var result = pages
    let moving = source.sorted().compactMap { result.indices.contains($0) ? result[$0] : nil }
    for index in source.sorted(by: >) where result.indices.contains(index) { result.remove(at: index) }
    let removedBeforeDestination = source.filter { $0 < destination }.count
    let insertion = min(max(0, destination - removedBeforeDestination), result.count)
    result.insert(contentsOf: moving, at: insertion)
    return result
  }

  public static func title(from pageTitle: String, url: URL) -> String {
    let trimmed = pageTitle.components(separatedBy: " | ").first
      .flatMap { $0.components(separatedBy: " - ").first }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !trimmed.isEmpty { return trimmed }
    return url.path.isEmpty ? url.absoluteString : url.path
  }

  private static func canonicalURL(_ value: String) -> String? {
    guard var components = URLComponents(string: value) else { return nil }
    components.fragment = nil
    return components.url?.absoluteString
  }
}

private enum EarlierSource: AliasName {}
