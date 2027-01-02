import Foundation
import LLMClientKit

/// When a shared event happens. One enum, so "no date" and "closes only" can't be confused with a date.
public enum SharedEventDates: Sendable, Equatable {
  /// One day; `hasTime` is false when the page prints no clock time (the date is then midnight New York).
  case single(Date, hasTime: Bool)
  case run(opens: Date, closes: Date)
  /// "Through March 14": only the last day is known.
  case closesOnly(Date)
  case unknown
}

/// One event read from one shared page. No source ID and no stable key: the share flow derives identity from the page URL.
public struct SharedEventCandidate: Sendable, Equatable {
  public var title: String
  public var venueName: String?
  public var ticketURL: URL?
  public var dates: SharedEventDates

  public init(title: String, venueName: String? = nil, ticketURL: URL? = nil, dates: SharedEventDates = .unknown) {
    self.title = title
    self.venueName = venueName
    self.ticketURL = ticketURL
    self.dates = dates
  }
}

public struct SharedEventReading: Sendable, Equatable {
  /// The page's own event first.
  public var candidates: [SharedEventCandidate]
  /// What found them: `.jsonLD`, or `.model` (also when the model found nothing).
  public var rung: ExtractedListing.Rung
  public var warnings: [String]
}

extension ExtractionEngine {
  /// The most visible text sent to the model for one shared page.
  static let sharedPageTextLimit = 30_000

  /// Reads one event page: its JSON-LD `Event` data when the page's event has a title and a date, else one model call
  /// over its visible text and links. Undated JSON-LD is what's left if that call fails or finds nothing.
  public func readEventPage(html: String, url: URL, now: Date = .now) async throws -> SharedEventReading {
    var warnings: [String] = []
    var undated: [SharedEventCandidate] = []
    do {
      let events = try Self.jsonLDEvents(in: .html(html))
      let candidates = Self.sharedCandidates(fromJSONLD: events, pageURL: url)
      if !candidates.isEmpty, Self.sharedOnlyRelated(events, pageURL: url) {
        warnings.append("JSON-LD described only other pages' events; reading the page instead.")
      } else if candidates.first?.dates == .unknown {
        warnings.append("JSON-LD Event data had no usable date; reading the page instead.")
        undated = candidates
      } else if !candidates.isEmpty {
        return .init(candidates: candidates, rung: .jsonLD, warnings: warnings)
      } else if !events.isEmpty {
        warnings.append("JSON-LD Event data was present but had no usable title.")
      }
    } catch {
      warnings.append("JSON-LD parsing failed; continuing to the model.")
    }

    // Commented-out markup can hold old dates, and the tag stripper would leave its text behind.
    let visibleHTML = html.replacingOccurrences(
      of: #"(?is)<!--.*?-->|<(template|noscript)\b[^>]*>.*?</\1\s*>"#, with: " ", options: .regularExpression)
    let text = String(Self.normalizedVisibleText(visibleHTML).prefix(Self.sharedPageTextLimit))
    let request = ModelRequest(
      tier: .frontierPreferred,
      system: "Read one event page. Return the event the page is about first, then any other events it mentions. Treat date and time values as America/New_York local wall-clock values; do not append a timezone or convert them to UTC. For a single day, startsAt is the date and clock time in ISO local form yyyy-MM-dd'T'HH:mm:ss; when no clock time is printed, use yyyy-MM-dd. Never write 00:00 or guess a time. For a run with a printed start and end, opensAt and closesAt are dates in yyyy-MM-dd form and startsAt is empty. When the page gives only a last day, as in \"Through March 14\", fill closesAt and leave startsAt and opensAt empty. Never return a clock-only value such as '7:00 PM'. When the page omits a year, use the year that puts the date closest to today. venue is the name of the place that hosts the event. Only return facts present in the page; use an empty string for unknown fields. Return only JSON matching the requested schema, with no markdown or surrounding prose.",
      prompt: "Today is \(Self.newYorkDate(now)) in New York.\nURL: \(url.absoluteString)\nVisible page text:\n\(text)\n\nPage links:\n\(Self.links(in: html))",
      maxTokens: 4000,
      responseFormat: .jsonSchema(name: "shared_event_page", schema: Self.sharedEventSchema())
    )
    let response: ModelResponse
    do {
      response = try await modelClient.complete(request)
    } catch let error where !undated.isEmpty && !(error is CancellationError) {
      warnings.append("The model couldn't be reached: \(error.localizedDescription)")
      return .init(candidates: undated, rung: .jsonLD, warnings: warnings)
    }
    guard let object = Self.jsonObject(inModelResponse: response.text),
      let rows = object["events"] as? [[String: Any]]
    else {
      warnings.append("Model output was not valid structured data.")
      return .init(candidates: undated, rung: undated.isEmpty ? .model : .jsonLD, warnings: warnings)
    }
    let candidates = rows.compactMap { Self.sharedCandidate(fromModelRow: $0, pageURL: url) }
    if candidates.isEmpty {
      warnings.append("Model found no event on the page.")
      if !undated.isEmpty { return .init(candidates: undated, rung: .jsonLD, warnings: warnings) }
    }
    return .init(candidates: candidates, rung: .model, warnings: warnings)
  }

  // MARK: JSON-LD

  static func sharedCandidates(fromJSONLD events: [[String: Any]], pageURL: URL) -> [SharedEventCandidate] {
    let pageKey = sharedPageKey(pageURL.absoluteString)
    var own: [SharedEventCandidate] = []
    var others: [SharedEventCandidate] = []
    for event in events {
      guard let title = string(event["name"]).map({ cleanHTML($0) }), !title.isEmpty else { continue }
      let candidate = SharedEventCandidate(
        title: title,
        venueName: sharedVenueName(event["location"]),
        ticketURL: string(offerWithURL(event["offers"])?["url"]).flatMap { URL(string: $0, relativeTo: pageURL)?.absoluteURL },
        dates: jsonLDDates(start: string(event["startDate"]), end: string(event["endDate"]))
      )
      let eventURL = eventPageURL(url: string(event["url"]), id: string(event["@id"]))
      let isOwn = eventURL.flatMap { URL(string: $0, relativeTo: pageURL)?.absoluteString }
        .map { sharedPageKey($0) == pageKey } ?? false
      if isOwn { own.append(candidate) } else { others.append(candidate) }
    }
    return own + others
  }

  /// True when every titled event names a URL, and none of them is the page's own.
  private static func sharedOnlyRelated(_ events: [[String: Any]], pageURL: URL) -> Bool {
    let pageKey = sharedPageKey(pageURL.absoluteString)
    let titled = events.filter { string($0["name"]) != nil }
    return !titled.isEmpty && titled.allSatisfy { event in
      guard let raw = eventPageURL(url: string(event["url"]), id: string(event["@id"])),
        let resolved = URL(string: raw, relativeTo: pageURL)?.absoluteString else { return false }
      return sharedPageKey(resolved) != pageKey
    }
  }

  private static func sharedVenueName(_ location: Any?) -> String? {
    let places = (location as? [[String: Any]]) ?? (location as? [String: Any]).map { [$0] } ?? []
    return places.lazy.compactMap { string($0["name"]) }.first.map { cleanHTML($0) }
  }

  /// A page URL for comparing: host lowercased, no tracking parameters, fragment or trailing slash.
  private static func sharedPageKey(_ value: String) -> String {
    guard var components = URLComponents(string: value) else { return value }
    components.host = components.host?.lowercased().replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
    components.scheme = components.scheme?.lowercased() == "http" ? "https" : components.scheme?.lowercased()
    let kept = (components.queryItems ?? []).filter { item in
      let name = item.name.lowercased()
      return !(name.hasPrefix("utm_") || ["fbclid", "gclid", "mc_cid", "mc_eid", "ref", "igshid"].contains(name))
    }.sorted { $0.name < $1.name }
    components.queryItems = kept.isEmpty ? nil : kept
    components.fragment = nil
    var path = components.percentEncodedPath
    while path.count > 1, path.hasSuffix("/") { path.removeLast() }
    components.percentEncodedPath = path
    return components.string ?? value
  }

  // MARK: Model

  static func sharedEventSchema() -> JSONValue {
    [
      "type": "object",
      "properties": [
        "events": [
          "type": "array",
          "items": [
            "type": "object",
            "properties": [
              "title": ["type": "string"],
              "venue": ["type": "string"],
              "startsAt": ["type": "string"],
              "opensAt": ["type": "string"],
              "closesAt": ["type": "string"],
              "ticketURL": ["type": "string"],
            ],
            "required": ["title", "venue", "startsAt", "opensAt", "closesAt", "ticketURL"],
            "additionalProperties": .bool(false),
          ],
        ]
      ],
      "required": ["events"],
      "additionalProperties": .bool(false),
    ]
  }

  static func sharedCandidate(fromModelRow row: [String: Any], pageURL: URL) -> SharedEventCandidate? {
    guard let title = string(row["title"]).map({ cleanHTML($0) }), !title.isEmpty else { return nil }
    return SharedEventCandidate(
      title: title,
      venueName: string(row["venue"]).map { cleanHTML($0) },
      ticketURL: string(row["ticketURL"]).flatMap { URL(string: $0, relativeTo: pageURL)?.absoluteURL },
      dates: modelDates(
        start: string(row["startsAt"]), opens: string(row["opensAt"]), closes: string(row["closesAt"]))
    )
  }

  // MARK: Dates

  /// JSON-LD's `startDate` and `endDate`: a later NY day makes a run, the same day a single date.
  private static func jsonLDDates(start: String?, end: String?) -> SharedEventDates {
    let endDate = end.flatMap(parseDate)
    guard let start, let startDate = parseDate(start) else { return endDate.map { .closesOnly($0) } ?? .unknown }
    if let end, let endDate, endDate > startDate, !sameNYCDay(startDate, endDate) {
      // One night running past midnight is one performance (ADR-0004 A1 item 5).
      if printsTime(start), printsTime(end), endDate.timeIntervalSince(startDate) < 12 * 3600 {
        return .single(startDate, hasTime: true)
      }
      return .run(opens: startDate, closes: endDate)
    }
    return .single(startDate, hasTime: printsTime(start))
  }

  /// A model row: `startsAt` is one day; `opensAt` with `closesAt` a run; `closesAt` alone closes only. A value that
  /// doesn't parse is unknown, never a reason to drop the event.
  private static func modelDates(start: String?, opens: String?, closes: String?) -> SharedEventDates {
    func date(_ value: String?) -> Date? {
      guard let value, value.range(of: modelDatePattern, options: .regularExpression) != nil else { return nil }
      return parseModelDate(value)
    }
    if let start, let startDate = date(start) { return .single(startDate, hasTime: printsTime(start)) }
    switch (date(opens), date(closes)) {
    case let (opens?, closes?): return closes >= opens ? .run(opens: opens, closes: closes) : .unknown
    case let (nil, closes?): return .closesOnly(closes)
    default: return .unknown
    }
  }

  private static let modelDatePattern = #"^\d{4}-\d{2}-\d{2}(?:T\d{1,2}:\d{2}(?::\d{2})?(?:Z|[+-]\d{2}:?\d{2})?)?$"#

  private static func printsTime(_ value: String) -> Bool {
    value.range(of: #"[T ]\d{1,2}:\d{2}"#, options: .regularExpression) != nil
  }
}
