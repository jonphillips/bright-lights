import CryptoKit
import Dependencies
import Foundation
import LLMClientKit

private enum ModelRowDropReason {
  case missingTitle
  case closed
  case invalidDate
}

private enum ModelListingResult {
  case listing(ExtractedListing)
  case dropped(ModelRowDropReason)
}

enum ExtractedListingFactory {
  static func make(
    source: SourceDescriptor, sourceURL: URL?, identity: String?, eventURL: String? = nil,
    title: String, performers: [String], room: String?, time: ExtractedListing.Time,
    ticketURL: String?, onSaleDate: Date?, status: ExtractedListing.Status,
    rung: ExtractedListing.Rung
  ) -> ExtractedListing {
    let key: String
    if let identity, !identity.isEmpty {
      key = "\(source.id):\(canonicalIdentity(identity, relativeTo: sourceURL))"
    } else {
      let timeKey: String
      switch time {
      case let .day(date), let .performance(date): timeKey = date.ISO8601Format()
      case let .run(opens, closes): timeKey = "\(opens.ISO8601Format())/\(closes.ISO8601Format())"
      }
      key = "\(source.id):" + SHA256.hash(data: Data("\(normalize(title))|\(normalize(room ?? ""))|\(timeKey)".utf8))
        .map { String(format: "%02x", $0) }.joined()
    }
    let resolvedEventURL = eventURL.flatMap { value in
      guard let sourceURL else { return URL(string: value) }
      return URL(string: value, relativeTo: sourceURL)?.absoluteURL
    }
    let normalizedTime: ExtractedListing.Time
    if case let .performance(date) = time { normalizedTime = .fromStart(date) }
    else { normalizedTime = time }
    return ExtractedListing(stableKey: key, title: normalize(title), performers: performers,
      room: room, time: normalizedTime, eventURL: resolvedEventURL,
      ticketURL: ticketURL.flatMap { URL(string: $0, relativeTo: sourceURL)?.absoluteURL },
      onSaleDate: onSaleDate, status: status, rung: rung)
  }

  static func canonicalIdentity(_ value: String, relativeTo sourceURL: URL?) -> String {
    let components = URLComponents(string: value)
    let isRelativePath = components?.scheme == nil && components?.host == nil
      && (value.hasPrefix("/") || value.contains("/"))
    let resolved = isRelativePath
      ? URL(string: value, relativeTo: sourceURL)?.absoluteURL.absoluteString ?? value
      : value
    guard var components = URLComponents(string: resolved), let host = components.host else { return resolved }
    components.host = host.lowercased()
    if host.lowercased() == "us.atgtickets.com", components.path.hasPrefix("/events/") {
      components.query = nil
    }
    if (host.lowercased() == "eventbrite.com" || host.lowercased().hasSuffix(".eventbrite.com")),
      components.path.hasPrefix("/e/") {
      components.query = nil
    }
    components.percentEncodedPath = components.percentEncodedPath
      .replacingOccurrences(of: #"/{2,}"#, with: "/", options: .regularExpression)
    if components.percentEncodedPath.count > 1, components.percentEncodedPath.hasSuffix("/") {
      components.percentEncodedPath.removeLast()
    }
    components.fragment = nil
    return components.string ?? resolved
  }

  private static func normalize(_ value: String) -> String {
    value.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
  }
}

public struct ExtractionEngine: Sendable {
  // Bump when the prompt, output schema, or model-row parsing changes.
  public static let modelExtractionVersion = "4"
  @Dependency(\.modelClient) private var modelClient

  public init() {}

  public static func canonicalIdentity(_ value: String) -> String {
    ExtractedListingFactory.canonicalIdentity(value, relativeTo: nil)
  }

  /// A generated identity is exactly a source prefix followed by a SHA-256 hex digest.
  public static func isHashKey(_ key: String, sourceID: String) -> Bool {
    let prefix = "\(sourceID):"
    guard key.hasPrefix(prefix) else { return false }
    let digest = key.dropFirst(prefix.count)
    return digest.count == 64 && digest.allSatisfy { $0.isHexDigit }
  }

  public static func pageHash(for document: PageDocument) -> String {
    let visible = normalizedVisibleText(document.rawValue)
    return SHA256.hash(data: Data(visible.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  func extractWithModel(
    _ document: PageDocument,
    sourceURL: URL,
    source: SourceDescriptor,
    now: Date
  ) async throws -> (
    listings: [ExtractedListing], droppedExcludedHosts: Int, droppedMissingTitles: Int,
    droppedClosed: Int, droppedInvalidDates: Int, invalidResponseParts: Int,
    truncatedParts: Int, complete: Bool
  ) {
    let schema = Self.modelSchema()
    let today = Self.newYorkDate(now)
    var droppedExcludedHosts = 0
    var droppedMissingTitles = 0
    var droppedClosed = 0
    var droppedInvalidDates = 0
    var invalidResponseParts = 0
    var truncatedParts = 0
    var listings: [ExtractedListing] = []
    var complete = true
    let chunks = Self.modelChunks(in: document.rawValue)
    for (index, chunk) in chunks.enumerated() {
      let request = ModelRequest(
        tier: .frontierPreferred,
        system: "Extract public event listings from the supplied source page. Treat date and time values as America/New_York local wall-clock values; do not append a timezone or convert them to UTC. For each single performance, startsAt must include that event's date and clock time in ISO local form yyyy-MM-dd'T'HH:mm:ss; when no clock time is printed, use yyyy-MM-dd in startsAt. Never write 00:00 or guess a time. For a multi-day run, opensAt and closesAt are dates in yyyy-MM-dd form. Never return a clock-only value such as '7:00 PM'. When the page omits a year, use the year that puts the date closest to today. Only return facts present in the page; use an empty string for unknown optional fields. When a listing names only its artists, as a music calendar's rows do, put them in performers in the page's order and use them, joined with ', ', as the title. Put the exact canonical event page URL in eventURL and the purchase link in ticketURL; never reuse one event's URL for another. onSaleDate means an explicitly stated ticket on-sale date, not the event date. A dated single event uses startsAt and leaves opensAt/closesAt empty; a multi-day run uses opensAt/closesAt and leaves startsAt empty. Return only JSON matching the requested schema, with no markdown or surrounding prose.",
        prompt: "Today is \(today) in New York.\nSource: \(source.id)\nURL: \(sourceURL.absoluteString)\nPart \(index + 1) of \(chunks.count); extract only listings in this part.\nVisible page text:\n\(chunk.text)\n\nPage links:\n\(chunk.links)",
        maxTokens: 16000,
        responseFormat: .jsonSchema(name: "event_listings", schema: schema)
      )
      let response = try await modelClient.complete(request)
      if response.stopReason == "max_tokens" || response.stopReason == "max_output_tokens" {
        complete = false
        truncatedParts += 1
      }
      guard let rows = Self.modelRows(from: response.text) else {
        complete = false
        invalidResponseParts += 1
        continue
      }
      for row in rows {
        if Self.hasExcludedHost(Self.string(row["eventURL"]), in: source.excludedHosts) {
          droppedExcludedHosts += 1
          continue
        }
        switch Self.modelListing(from: row, sourceURL: sourceURL, source: source) {
        case let .listing(listing): listings.append(listing)
        case let .dropped(reason):
          switch reason {
          case .missingTitle: droppedMissingTitles += 1
          case .closed: droppedClosed += 1
          case .invalidDate: droppedInvalidDates += 1
          }
        }
      }
    }
    return (listings, droppedExcludedHosts, droppedMissingTitles, droppedClosed, droppedInvalidDates,
      invalidResponseParts, truncatedParts, complete)
  }

  static func jsonLDEvents(in document: PageDocument) throws -> [[String: Any]] {
    let roots: [Any]
    switch document {
    case .json: roots = try JSONLDReader.roots(in: document.rawValue, isJSON: true)
    case .html: roots = try JSONLDReader.roots(in: document.rawValue)
    }

    var events: [[String: Any]] = []
    func visit(_ value: Any) {
      if let object = value as? [String: Any] {
        let typeNames = (object["@type"] as? [String]) ?? [object["@type"] as? String ?? ""]
        if typeNames.contains(where: { $0.hasSuffix("Event") }) { events.append(object) }
        for child in object.values { visit(child) }
      } else if let array = value as? [Any] {
        array.forEach(visit)
      }
    }
    roots.forEach(visit)
    return events
  }

  static func listing(
    from object: [String: Any],
    sourceURL: URL? = nil,
    source: SourceDescriptor,
    rung: ExtractedListing.Rung
  ) -> ExtractedListing? {
    guard let title = string(object["name"]), let start = string(object["startDate"]),
      let startDate = parseDate(start)
    else { return nil }
    let room = string((object["location"] as? [String: Any])?["name"])
    let endDate = string(object["endDate"]).flatMap(parseDate)
    let legacyTime: ExtractedListing.Time
    if let endDate, !sameNYCDay(startDate, endDate) {
      legacyTime = .run(opens: startDate, closes: endDate)
    } else {
      legacyTime = .performance(startDate)
    }
    func printsTime(_ value: String) -> Bool {
      value.range(of: #"[T ]\d{1,2}:\d{2}"#, options: .regularExpression) != nil
    }
    // One night running past midnight is a performance. A date-only end on a later day stays a run (ADR-0004 A1 item 5).
    let eventTime: ExtractedListing.Time
    if case .run = legacyTime, let endDate, let end = string(object["endDate"]), printsTime(start), printsTime(end),
      endDate > startDate, endDate.timeIntervalSince(startDate) < 12 * 3600 {
      eventTime = .performance(startDate)
    } else {
      if case .performance = legacyTime { eventTime = .fromStart(startDate) }
      else { eventTime = legacyTime }
    }
    let performers = names(object["performer"])
    let offer = offerWithURL(object["offers"])
    let statusText = string(object["eventStatus"])
    let status: ExtractedListing.Status = statusText?.localizedCaseInsensitiveContains("cancel") == true ? .cancelled :
      (string(offer?["availability"])?.localizedCaseInsensitiveContains("soldout") == true ? .soldOut : .listed)
    let url = string(object["url"])
    let id = string(object["@id"])
    let identity = url ?? id
    let pageURL = eventPageURL(url: url, id: id)
    // Lossless identity projection: preserve the original text and time used by existing keys.
    var listing = ExtractedListingFactory.make(
      source: source, sourceURL: sourceURL, identity: identity, eventURL: pageURL,
      title: title, performers: performers, room: room,
      time: legacyTime, ticketURL: string(offer?["url"]) ?? identity,
      onSaleDate: string(offer?["validFrom"]).flatMap(parseDate), status: status, rung: rung
    )
    listing.title = decodeEntities(listing.title)
    listing.performers = performers.map(decodeEntities)
    listing.room = room.map(decodeEntities)
    listing.time = eventTime
    return listing
  }

  static func adapterListings(
    _ adapter: SourceDescriptor.Adapter,
    document: PageDocument,
    sourceURL: URL,
    source: SourceDescriptor
  ) -> [ExtractedListing] {
    switch adapter {
    case .mercuryEast:
      guard case let .html(html) = document else { return [] }
      return mercuryListings(html, sourceURL: sourceURL, source: source)
    case .aegAXS:
      guard let adapterVenue = source.adapterVenue,
        let root = try? jsonObject(document.rawValue), let events = root["events"] as? [[String: Any]] else { return [] }
      return events.compactMap { event in
        guard let venue = event["venue"] as? [String: Any],
          string(venue["title"])?.localizedCaseInsensitiveCompare(adapterVenue) == .orderedSame,
          let titleObject = event["title"] as? [String: Any],
          let title = string(titleObject["headlinersText"]),
          let start = string(event["eventDateTimeISO"] ?? event["eventDateTime"]).flatMap(parseDate)
        else { return nil }
        let ticketing = event["ticketing"] as? [String: Any]
        let eventPageURL = string(ticketing?["eventUrl"]) ?? string(ticketing?["url"])
        let identity = string(event["eventId"])
        let performers = [string(titleObject["headlinersText"]), string(titleObject["supportingText"])].compactMap { $0 }
        return ExtractedListingFactory.make(source: source, sourceURL: sourceURL,
          identity: identity, eventURL: eventPageURL, title: title, performers: performers, room: string(venue["title"]),
          time: .performance(start), ticketURL: string(ticketing?["eventUrl"]) ?? string(ticketing?["url"]),
          onSaleDate: string(event["onsaleDateTime"]).flatMap(parseDate), status: .listed, rung: .adapter)
      }
    case .caveatJSON:
      guard let root = try? jsonObject(document.rawValue), let rows = root["records"] as? [[String: Any]] else { return [] }
      return rows.compactMap { row in
        guard let fields = row["fields"] as? [String: Any],
          let title = string(fields["Event"]),
          let start = string(fields["google_start_time"] ?? fields["Event start date and time"]).flatMap(parseDate)
        else { return nil }
        let identity = string(fields["MainRecordID"] ?? fields["record ID"])
        let eventPageURL = string(fields["Stellar URL"])
        return ExtractedListingFactory.make(source: source, sourceURL: sourceURL,
          identity: identity, eventURL: eventPageURL, title: title, performers: [],
          room: "Caveat", time: .performance(start), ticketURL: string(fields["Ticket URL"]) ?? string(fields["Stellar URL"]),
          onSaleDate: nil, status: .listed, rung: .adapter)
      }
    case .eventbriteOrganizer:
      return eventbriteOrganizerListings(document, sourceURL: sourceURL, source: source)
    case .spacecraftEvents, .atgWhatsOn:
      return []
    }
  }

  private static func mercuryListings(_ html: String, sourceURL: URL, source: SourceDescriptor) -> [ExtractedListing] {
    let sections = html.components(separatedBy: #"<div class="tw-img-container">"#).dropFirst()
    return sections.compactMap { section in
      guard let titleMatch = firstMatch(#"(?is)<div class="tw-name">.*?<a[^>]*>(.*?)</a>"#, in: section),
        let hrefMatch = firstMatch(#"(?is)<div class="tw-name">.*?<a[^>]*href="([^"]+)""#, in: section),
        let dateMatch = firstMatch(#"(?is)class="tw-event-date">([^<]+)"#, in: section),
        let timeMatch = firstMatch(#"(?is)class="tw-event-time">([^<]+)"#, in: section)
      else { return nil }
      let title = cleanHTML(titleMatch)
      let dateText = cleanHTML(dateMatch)
      let timeText = cleanHTML(timeMatch).replacingOccurrences(of: "Doors:", with: "", options: .caseInsensitive).trimmingCharacters(in: .whitespaces)
      guard let date = parseMercuryDate(dateText, time: timeText) else { return nil }
      let identity = hrefMatch
      let performerLine = firstMatch(#"(?is)<div class="tw-attractions">(.*?)</div>"#, in: section).map(cleanHTML) ?? ""
      let status: ExtractedListing.Status = title.localizedCaseInsensitiveContains("sold out") ? .soldOut : .listed
      let normalizedTitle = title.replacingOccurrences(of: #"(?i)^\*?\s*sold out\s*\*?\s*"#, with: "", options: .regularExpression)
      return ExtractedListingFactory.make(source: source, sourceURL: sourceURL,
        identity: identity, eventURL: identity, title: normalizedTitle,
        performers: performerNames(in: performerLine), room: nil, time: .performance(date),
        ticketURL: identity, onSaleDate: nil, status: status, rung: .adapter)
    }
  }

  private static func modelListing(from row: [String: Any], sourceURL: URL, source: SourceDescriptor) -> ModelListingResult {
    let performers = row["performers"] as? [String] ?? []
    let titleArtists = performers.compactMap { string($0) }
    guard let title = string(row["title"]) ?? (titleArtists.isEmpty ? nil : titleArtists.joined(separator: ", ")) else {
      return .dropped(.missingTitle)
    }
    let normalizedTitle = title.lowercased()
    if normalizedTitle == "closed" || normalizedTitle.hasPrefix("closed for ") { return .dropped(.closed) }
    let time: ExtractedListing.Time
    if let startsAt = string(row["startsAt"]) {
      guard startsAt.range(of: #"^\d{4}-\d{2}-\d{2}(?:T\d{2}:\d{2}(?::\d{2})?(?:Z|[+-]\d{2}:?\d{2})?)?$"#, options: .regularExpression) != nil,
        let start = parseModelDate(startsAt) else { return .dropped(.invalidDate) }
      time = .fromStart(start)
    } else if let opens = string(row["opensAt"]).flatMap(parseModelDate),
      let closes = string(row["closesAt"]).flatMap(parseModelDate) {
      time = .run(opens: opens, closes: closes)
    } else { return .dropped(.invalidDate) }
    let status = ExtractedListing.Status(rawValue: string(row["status"]) ?? "listed") ?? .listed
    let eventURL = string(row["eventURL"])
    return .listing(ExtractedListingFactory.make(source: source, sourceURL: sourceURL,
      identity: eventURL ?? string(row["ticketURL"]), eventURL: eventURL, title: title,
      performers: performers, room: string(row["room"]), time: time,
      ticketURL: string(row["ticketURL"]), onSaleDate: string(row["onSaleDate"]).flatMap(parseModelDate),
      status: status, rung: .model))
  }

  static func normalizedVisibleText(_ text: String) -> String {
    let withoutHidden = text.replacingOccurrences(of: #"(?is)<(script|style|noscript)\b[^>]*>.*?</\1\s*>"#, with: " ", options: .regularExpression)
    let stripped = withoutHidden.replacingOccurrences(of: #"(?s)<[^>]+>"#, with: " ", options: .regularExpression)
    return normalize(decodeEntities(stripped))
  }

  static func links(in text: String) -> String {
    guard let regex = try? NSRegularExpression(pattern: #"(?is)<a\b[^>]*href=["']([^"']+)["'][^>]*>(.*?)</a\s*>"#) else { return "" }
    return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
      guard let hrefRange = Range(match.range(at: 1), in: text), let labelRange = Range(match.range(at: 2), in: text) else { return nil }
      return "\(cleanHTML(String(text[labelRange]))) — \(String(text[hrefRange]))"
    }.joined(separator: "\n")
  }

  private static func parseMercuryDate(_ date: String, time: String) -> Date? {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "America/New_York")
    formatter.dateFormat = "EEE MMM d, yyyy h:mm a"
    return formatter.date(from: "\(date) \(time)")
  }

  private static func parseDate(_ value: String) -> Date? {
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = iso.date(from: value) { return date }
    iso.formatOptions = [.withInternetDateTime]
    if let date = iso.date(from: value) { return date }
    let local = DateFormatter()
    local.locale = Locale(identifier: "en_US_POSIX")
    local.timeZone = TimeZone(identifier: "America/New_York")
    for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"] {
      local.dateFormat = format
      if let date = local.date(from: value) { return date }
    }
    return nil
  }

  private static func parseModelDate(_ value: String) -> Date? {
    let localValue = value.replacingOccurrences(
      of: #"(?:Z|[+-]\d{2}:?\d{2})$"#, with: "", options: .regularExpression
    )
    return parseDate(localValue)
  }

  private static func parseModelStart(_ value: String) -> Date? {
    guard value.contains("T") else { return nil }
    return parseModelDate(value)
  }

  private static func performerNames(in text: String) -> [String] {
    let separated = text.replacingOccurrences(
      of: #"(?i)\s+(?:with|w/|featuring|feat\.?|and)\s+"#,
      with: ",", options: .regularExpression
    )
    return separated.components(separatedBy: ",")
      .flatMap { $0.components(separatedBy: ",") }
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  private static func names(_ value: Any?) -> [String] {
    if let name = string(value) { return [name] }
    if let object = value as? [String: Any], let name = string(object["name"]) { return [name] }
    return (value as? [[String: Any]] ?? []).compactMap { string($0["name"]) }
  }

  private static func string(_ value: Any?) -> String? {
    guard let value = value as? String else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  private static func jsonObject(_ value: String) throws -> [String: Any] {
    guard let data = value.data(using: .utf8), let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw CocoaError(.fileReadCorruptFile)
    }
    return object
  }

  private static func jsonObject(inModelResponse text: String) -> [String: Any]? {
    if let data = text.data(using: .utf8), let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
      return value
    }
    guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start <= end else { return nil }
    let fragment = String(text[start...end])
    guard let data = fragment.data(using: .utf8) else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
  }

  private static func modelRows(from text: String) -> [[String: Any]]? {
    guard let object = jsonObject(inModelResponse: text) else { return nil }
    return object["listings"] as? [[String: Any]]
  }

  static func cleanHTML(_ value: String) -> String {
    let stripped = value.replacingOccurrences(of: #"(?s)<[^>]+>"#, with: " ", options: .regularExpression)
    return normalize(decodeEntities(stripped))
  }

  public static func decodeEntities(_ value: String) -> String {
    let named = value.replacingOccurrences(of: "&amp;", with: "&")
      .replacingOccurrences(of: "&rsquo;", with: "’").replacingOccurrences(of: "&lsquo;", with: "‘")
      .replacingOccurrences(of: "&ldquo;", with: "“").replacingOccurrences(of: "&rdquo;", with: "”")
      .replacingOccurrences(of: "&mdash;", with: "—").replacingOccurrences(of: "&ndash;", with: "–")
      .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&quot;", with: "\"")
      .replacingOccurrences(of: "&apos;", with: "'").replacingOccurrences(of: "&#39;", with: "'")
    guard let regex = try? NSRegularExpression(pattern: #"&#(?:([0-9]+)|[xX]([0-9a-fA-F]+));"#) else { return named }
    var decoded = named
    for match in regex.matches(in: named, range: NSRange(named.startIndex..., in: named)).reversed() {
      let decimalRange = Range(match.range(at: 1), in: named)
      let hexRange = Range(match.range(at: 2), in: named)
      let digits = decimalRange.map { String(named[$0]) } ?? hexRange.map { String(named[$0]) }
      let radix = decimalRange == nil ? 16 : 10
      guard let digits, let value = UInt32(digits, radix: radix), let scalar = UnicodeScalar(value),
        let range = Range(match.range, in: decoded) else { continue }
      decoded.replaceSubrange(range, with: String(scalar))
    }
    return decoded
  }

  private static func normalize(_ value: String) -> String {
    value.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
  }

  static func warnings(for result: (
    listings: [ExtractedListing], droppedExcludedHosts: Int, droppedMissingTitles: Int,
    droppedClosed: Int, droppedInvalidDates: Int, invalidResponseParts: Int, truncatedParts: Int,
    complete: Bool
  )) -> [String] {
    var warnings: [String] = []
    if result.droppedExcludedHosts > 0 { warnings.append("Dropped \(result.droppedExcludedHosts) listings on excluded hosts") }
    if result.droppedMissingTitles > 0 { warnings.append("Dropped \(result.droppedMissingTitles) model listings with no title") }
    if result.droppedClosed > 0 { warnings.append("Dropped \(result.droppedClosed) closed nights") }
    if result.droppedInvalidDates > 0 { warnings.append("Dropped \(result.droppedInvalidDates) model listings with invalid dates or times") }
    if result.invalidResponseParts > 0 {
      warnings.append("Model output for a page part was not valid structured data; extraction may be incomplete.")
    }
    return warnings
  }

  private static func matches(_ pattern: String, in value: String) -> [String] {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    let range = NSRange(value.startIndex..., in: value)
    return regex.matches(in: value, range: range).compactMap { match in
      guard match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: value) else { return nil }
      return String(value[range])
    }
  }

  private static func firstMatch(_ pattern: String, in value: String) -> String? {
    matches(pattern, in: value).first
  }
}
