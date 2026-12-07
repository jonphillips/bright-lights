import BrightLightsExtraction
import BrightLightsSchema
import Dependencies
import Foundation
import OpeningHoursKit
import SQLiteData

public enum PlaceHoursQueue {
  // The brief's monthly revisit interval, expressed in seconds.
  private static let revisitInterval: TimeInterval = 30 * 24 * 60 * 60
  /// The M9 brief caps a night's reading batch at 25 places.
  public static let nightlyLimit = 25

  /// Places without a check come first, then places whose last check is over 30 days old.
  public static func next(places: [Place], now: Date, limit: Int = nightlyLimit) -> [Place] {
    let cutoff = now.addingTimeInterval(-revisitInterval)
    // The checker ticks hourly, so enforce the brief's 25-place ceiling across the NYC day.
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let nightStart = calendar.startOfDay(for: now)
    let alreadyCheckedTonight = places.filter { place in
      place.hoursCheckedAt.map { $0 >= nightStart && $0 <= now } ?? false
    }.count
    let remainingTonight = max(0, nightlyLimit - alreadyCheckedTonight)
    let due = places.filter { place in
      [.food, .drink, .coffee].contains(place.kind)
        && place.standing != .notForUs
        && place.websiteURL != nil
        && place.hoursSource != PlaceHoursSource.hand.rawValue
        && (place.hoursCheckedAt.map { $0 < cutoff } ?? true)
    }
    return due.sorted { lhs, rhs in
      switch (lhs.hoursCheckedAt, rhs.hoursCheckedAt) {
      case (nil, nil): return lhs.createdAt == rhs.createdAt ? lhs.id.uuidString < rhs.id.uuidString : lhs.createdAt < rhs.createdAt
      case (nil, _): return true
      case (_, nil): return false
      case let (left?, right?): return left == right ? lhs.id.uuidString < rhs.id.uuidString : left < right
      }
    }.prefix(max(0, min(limit, remainingTonight))).map { $0 }
  }
}

public enum HoursPageLink {
  private static let terms = ["hours", "visit", "location", "contact", "about"]

  /// Chooses the highest-ranked relevant link on the same host, preserving page order for ties.
  public static func best(in html: String, pageURL: URL) -> URL? {
    guard let host = pageURL.host?.lowercased(),
      let regex = try? NSRegularExpression(
        pattern: #"(?is)<a\b[^>]*href\s*=\s*([\"'])(.*?)\1[^>]*>(.*?)</a\s*>"#
      )
    else { return nil }
    let nsHTML = html as NSString
    let range = NSRange(location: 0, length: nsHTML.length)
    let matches = regex.matches(in: html, range: range)
    var best: (rank: Int, url: URL)?
    for match in matches {
      let href = nsHTML.substring(with: match.range(at: 2)).replacingOccurrences(of: "&amp;", with: "&")
      guard let url = URL(string: href, relativeTo: pageURL)?.absoluteURL,
        ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
        url.host?.lowercased() == host,
        !isSamePage(url, as: pageURL)
      else { continue }
      let text = nsHTML.substring(with: match.range(at: 3))
        .replacingOccurrences(of: #"(?is)<[^>]+>"#, with: " ", options: .regularExpression)
        .replacingOccurrences(of: "&amp;", with: "&")
        .lowercased()
      let haystack = "\(text) \(url.path.lowercased())"
      guard let rank = terms.firstIndex(where: haystack.contains) else { continue }
      if best == nil || rank < best!.rank { best = (rank, url) }
    }
    return best?.url
  }

  /// "#hours" on the home page is the page already read, not a second one.
  private static func isSamePage(_ url: URL, as pageURL: URL) -> Bool {
    func key(_ url: URL) -> String {
      var components = URLComponents(url: url, resolvingAgainstBaseURL: true)
      components?.fragment = nil
      let path = components?.path ?? ""
      components?.path = path.hasSuffix("/") ? String(path.dropLast()) : path
      return components?.string?.lowercased() ?? url.absoluteString.lowercased()
    }
    return key(url) == key(pageURL)
  }
}

public struct PlaceHoursCheckReport: Equatable, Sendable {
  public var tried: Int
  public var found: Int
  public var nothingFound: Int
  public var blockedByRobots: Int
  /// The site didn't answer (no HTTP response). Still checked, so a dead site waits 30 days like the rest.
  public var failed: Int

  public init(tried: Int, found: Int, nothingFound: Int, blockedByRobots: Int, failed: Int = 0) {
    self.tried = tried
    self.found = found
    self.nothingFound = nothingFound
    self.blockedByRobots = blockedByRobots
    self.failed = failed
  }
}

public struct CheckerPassReport: Sendable {
  public var sources: [SourceCheckReport]
  public var hours: PlaceHoursCheckReport
}

public struct PlaceHoursReader: Sendable {
  // ADR-0003's minimum interval between requests in one source-check pass.
  private static let requestInterval: TimeInterval = 1

  @Dependency(\.sourceCheckClient) private var client

  public init() {}

  func read(in database: any DatabaseWriter, now: Date, using pacer: PassPacer) async -> PlaceHoursCheckReport {
    let places = (try? await database.read { try Place.fetchAll($0) }) ?? []
    let queue = PlaceHoursQueue.next(places: places, now: now)
    var tried = 0
    var found = 0
    var blockedByRobots = 0
    var failed = 0
    for place in queue {
      guard !Task.isCancelled else { break }
      let (outcome, result) = await attempt(place, using: pacer)
      // A place turned to hand hours since the queue was read is skipped, and isn't counted.
      let didWrite = (try? await database.write { db in
        try PlaceOperations.recordWebsiteHours(
          result?.hours, sourceURL: result?.url.absoluteString, asPrinted: result?.lines.joined(separator: "\n"),
          now: now, for: place.id, in: db
        )
      }) ?? false
      guard didWrite else { continue }
      tried += 1
      switch outcome {
      case .found: found += 1
      case .blockedByRobots: blockedByRobots += 1
      case .failed: failed += 1
      case .nothingFound: break
      }
    }
    return PlaceHoursCheckReport(tried: tried, found: found,
      nothingFound: tried - found - blockedByRobots - failed, blockedByRobots: blockedByRobots, failed: failed)
  }

  private enum Outcome { case found, nothingFound, blockedByRobots, failed }

  private func attempt(_ place: Place, using pacer: PassPacer) async -> (Outcome, Result?) {
    do {
      let result = try await read(place, using: pacer)
      return (result == nil ? .nothingFound : .found, result)
    } catch HoursReadError.blockedByRobots {
      return (.blockedByRobots, nil)
    } catch {
      return (.failed, nil)
    }
  }

  private struct Result: Sendable {
    var hours: WeeklyHours
    var url: URL
    var lines: [String]
  }

  private enum HoursReadError: Error {
    case blockedByRobots
  }

  private func read(_ place: Place, using pacer: PassPacer) async throws -> Result? {
    guard let rawURL = place.websiteURL, let websiteURL = URL(string: rawURL),
      let host = websiteURL.host?.lowercased(), ["http", "https"].contains(websiteURL.scheme?.lowercased() ?? "")
    else { return nil }
    var components = URLComponents(url: websiteURL, resolvingAgainstBaseURL: false)
    components?.path = "/robots.txt"
    components?.query = nil
    guard let robotsURL = components?.url else { return nil }
    var rules = await pacer.rules(for: host)
    if rules == nil {
      let robots = try? await pacedFetch(robotsURL, using: pacer)
      if robots?.statusCode == 403 || robots?.statusCode == 429 { throw HoursReadError.blockedByRobots }
      rules = RobotsRules(text: robots?.statusCode == 200 ? robots?.document ?? "" : "")
      if let rules { await pacer.cache(rules, for: host) }
    }
    guard let rules, rules.allows(websiteURL) else { throw HoursReadError.blockedByRobots }
    // A fetch that throws (no answer at all) is a failure, not nothing found.
    let home = try await pacedFetch(websiteURL, using: pacer)
    guard Self.isReadable(home) else { return nil }
    if let result = Self.hours(in: home.document, sourceURL: home.effectiveURL) { return result }
    guard let nextURL = HoursPageLink.best(in: home.document, pageURL: home.effectiveURL),
      nextURL.host?.lowercased() == host
    else { return nil }
    guard rules.allows(nextURL) else { throw HoursReadError.blockedByRobots }
    let page = try await pacedFetch(nextURL, using: pacer)
    guard Self.isReadable(page) else { return nil }
    return Self.hours(in: page.document, sourceURL: page.effectiveURL)
  }

  /// A 2xx that isn't a challenge; a 403, 429 or challenge counts as nothing found.
  private static func isReadable(_ page: FetchedPage) -> Bool {
    (200..<300).contains(page.statusCode) && !SourceChecker.isChallengePage(page.document)
  }

  private func pacedFetch(_ url: URL, using pacer: PassPacer) async throws -> FetchedPage {
    try await pacer.wait(for: Self.requestInterval, using: client.wait)
    do {
      let page = try await client.fetch(url, false)
      await pacer.recordRequestEnd()
      return page
    } catch {
      await pacer.recordRequestEnd()
      throw error
    }
  }

  private static func hours(in document: String, sourceURL: URL) -> Result? {
    let lines = structuredLines(in: document)
    guard let hours = WeeklyHoursParser.parse(lines), !lines.isEmpty else { return nil }
    return Result(hours: hours, url: sourceURL, lines: lines)
  }

  /// The hours of the one place on the page. Two places with different hours (a group's site listing its
  /// locations) can't be told apart, so that's nothing found.
  static func structuredLines(in document: String) -> [String] {
    let roots = (try? JSONLDReader.roots(in: document)) ?? []
    var schedules: [[String]] = []
    for root in roots {
      for object in objects(in: root) where isPlace(object) {
        let lines = lines(in: object)
        if !lines.isEmpty, !schedules.contains(lines) { schedules.append(lines) }
      }
    }
    return schedules.count == 1 ? schedules[0] : []
  }

  /// `openingHoursSpecification` when present, since it's the more exact form; `openingHours` otherwise.
  private static func lines(in object: [String: Any]) -> [String] {
    var specified: [String] = []
    for specification in objects(in: object["openingHoursSpecification"] as Any) {
      // A dated specification is a holiday or a season, not the usual week.
      guard specification["validFrom"] == nil, specification["validThrough"] == nil else { continue }
      let days = strings(specification["dayOfWeek"])
        .map { $0.split(separator: "/").last.map(String.init) ?? $0 }
      guard !days.isEmpty else { continue }
      let opens = clock(specification["opens"])
      let closes = clock(specification["closes"])
      // schema.org marks a closed day with opens and closes both 00:00.
      if opens == "00:00", closes == "00:00" {
        specified.append("\(days.joined(separator: ",")) closed")
      } else if let opens, let closes {
        specified.append("\(days.joined(separator: ",")) \(opens)-\(closes)")
      }
    }
    if !specified.isEmpty { return specified }
    return strings(object["openingHours"])
  }

  /// "17:00:00" or "17:00" as "17:00", the form `WeeklyHoursParser` reads.
  private static func clock(_ value: Any?) -> String? {
    guard let text = (value as? String)?.trimmingCharacters(in: .whitespaces) else { return nil }
    let parts = text.split(separator: ":")
    guard parts.count >= 2, let hour = Int(parts[0]), parts[1].count == 2, let minute = Int(parts[1]),
      (0...24).contains(hour), (0..<60).contains(minute)
    else { return nil }
    return String(format: "%02d:%02d", hour, minute)
  }

  private static func objects(in value: Any) -> [[String: Any]] {
    if let object = value as? [String: Any] {
      var result = [object]
      if let graph = object["@graph"] { result += objects(in: graph) }
      return result
    }
    if let values = value as? [Any] { return values.flatMap(objects(in:)) }
    return []
  }

  private static func strings(_ value: Any?) -> [String] {
    if let string = value as? String { return [string] }
    return value as? [String] ?? []
  }

  /// The brief's three, and the schema.org food and drink types bars and cafés publish as.
  private static let placeTypes: Set<String> = [
    "Restaurant", "LocalBusiness", "Place", "FoodEstablishment", "BarOrPub", "Brewery", "CafeOrCoffeeShop",
    "Bakery", "Distillery", "Winery", "FastFoodRestaurant", "IceCreamShop",
  ]

  private static func isPlace(_ object: [String: Any]) -> Bool {
    let types = strings(object["@type"]).map { $0.split(separator: "/").last.map(String.init) ?? $0 }
    return types.contains { placeTypes.contains($0) }
  }
}
