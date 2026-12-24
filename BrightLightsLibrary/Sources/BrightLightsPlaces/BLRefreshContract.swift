import BookingWindowKit
import BrightLightsSchema
import Foundation
import OpeningHoursKit

public struct BLRefreshContract: Decodable, Equatable, Sendable {
  public struct Finding<Value: Decodable & Equatable & Sendable>: Decodable, Equatable, Sendable {
    public var value: Value
    public var source: String
    public var quote: String?
  }

  public struct Hours: Decodable, Equatable, Sendable {
    public var lines: [String]
    public var source: String
    public var quote: String
  }

  public struct KnownFor: Decodable, Equatable, Sendable {
    public var value: String
    public var dishes: [String] = []
    public var source: String
    private enum CodingKeys: String, CodingKey { case value, dishes, source }
    public init(from decoder: any Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      value = try c.decode(String.self, forKey: .value)
      dishes = try c.decodeIfPresent([String].self, forKey: .dishes) ?? []
      source = try c.decode(String.self, forKey: .source)
    }
  }

  public struct Rating: Decodable, Equatable, Sendable {
    public var site: String
    public var value: Double
    public var scale: Double
    public var count: Int
    public var url: String
  }

  public struct Menu: Decodable, Equatable, Sendable { public var url: String }

  public struct Booking: Decodable, Equatable, Sendable {
    public enum Rule: Decodable, Equatable, Sendable {
      case daysAhead(Int, LocalTime?)
      case sameDayMonthsAhead(Int, LocalTime?)
      case monthly(Int, Int, LocalTime?)
      case fixedDate(LocalDateTime)
      case anyTime
      case noReservations

      public enum Keys: String, CodingKey, CaseIterable { case kind, days, months, day_of_month, months_ahead, time, at }
      private enum Kind: String, Decodable { case days_ahead, same_day_months_ahead, monthly, fixed, any_time, no_reservations }

      public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let kind = try c.decode(Kind.self, forKey: .kind)
        func time() throws -> LocalTime? {
          guard let value = try c.decodeIfPresent(String.self, forKey: .time) else { return nil }
          guard let parsed = LocalTime(iso8601: value), parsed.iso8601 == value else {
            throw DecodingError.dataCorruptedError(forKey: .time, in: c, debugDescription: "Use HH:mm.")
          }
          return parsed
        }
        switch kind {
        case .days_ahead: self = .daysAhead(try c.decode(Int.self, forKey: .days), try time())
        case .same_day_months_ahead: self = .sameDayMonthsAhead(try c.decode(Int.self, forKey: .months), try time())
        case .monthly: self = .monthly(try c.decode(Int.self, forKey: .day_of_month), try c.decode(Int.self, forKey: .months_ahead), try time())
        case .fixed:
          let raw = try c.decode(String.self, forKey: .at)
          let parts = raw.split(separator: "T", omittingEmptySubsequences: false)
          guard parts.count == 2, let date = LocalDate(iso8601: String(parts[0])), date.iso8601 == parts[0],
            let clock = LocalTime(iso8601: String(parts[1])), clock.iso8601 == parts[1] else {
            throw DecodingError.dataCorruptedError(forKey: .at, in: c, debugDescription: "Use YYYY-MM-DDTHH:mm.")
          }
          self = .fixedDate(LocalDateTime(date: date, time: clock))
        case .any_time: self = .anyTime
        case .no_reservations: self = .noReservations
        }
      }

      public var windowRule: BookingWindowRule? {
        switch self {
        case let .daysAhead(days, time): .daysAhead(days, releaseTime: time)
        case let .sameDayMonthsAhead(months, time): .sameDayMonthsAhead(months, releaseTime: time)
        case let .monthly(day, months, time): .monthly(dayOfMonth: day, monthsAhead: months, releaseTime: time)
        case let .fixedDate(date): .fixedDate(date)
        case .anyTime: .anyTime
        case .noReservations: nil
        }
      }
    }

    public var rule: Rule
    public var url: String?
    public var source: String
    public var quote: String
  }

  public struct Place: Decodable, Equatable, Sendable {
    public var ref: String
    public var name: String
    public var status: Finding<String>?
    public var hours: Hours?
    public var website: Finding<String>?
    public var price: Finding<Int>?
    public var known_for: KnownFor?
    public var ratings: [Rating] = []
    public var menu: Menu?
    public var booking: Booking?
    public var nothing_found: Bool = false
    public var not_found: [RefreshField]?
    public var note: String?
    public var foundFields: Set<RefreshField> {
      var fields = Set<RefreshField>()
      if status != nil { fields.insert(.status) }
      if hours != nil { fields.insert(.hours) }
      if website != nil { fields.insert(.website) }
      if price != nil { fields.insert(.price) }
      if known_for != nil { fields.insert(.knownFor) }
      if !ratings.isEmpty { fields.insert(.ratings) }
      if menu != nil { fields.insert(.menu) }
      if booking != nil { fields.insert(.booking) }
      return fields
    }
    public var searchedFields: Set<RefreshField> {
      if not_found == nil && note == nil && nothing_found { return Set(RefreshField.allCases) }
      return foundFields.union(not_found ?? [])
    }
    private enum CodingKeys: String, CodingKey {
      case ref, name, status, hours, website, price, known_for, ratings, menu, booking, nothing_found, not_found, note
    }
    public init(from decoder: any Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      ref = try c.decode(String.self, forKey: .ref)
      name = try c.decode(String.self, forKey: .name)
      status = try c.decodeIfPresent(Finding<String>.self, forKey: .status)
      hours = try c.decodeIfPresent(Hours.self, forKey: .hours)
      website = try c.decodeIfPresent(Finding<String>.self, forKey: .website)
      price = try c.decodeIfPresent(Finding<Int>.self, forKey: .price)
      known_for = try c.decodeIfPresent(KnownFor.self, forKey: .known_for)
      ratings = try c.decodeIfPresent([Rating].self, forKey: .ratings) ?? []
      menu = try c.decodeIfPresent(Menu.self, forKey: .menu)
      booking = try c.decodeIfPresent(Booking.self, forKey: .booking)
      nothing_found = try c.decodeIfPresent(Bool.self, forKey: .nothing_found) ?? false
      not_found = try c.decodeIfPresent([RefreshField].self, forKey: .not_found)
      note = try c.decodeIfPresent(String.self, forKey: .note)
    }
  }

  public var places: [Place]
  public var warnings: [String] = []
  private enum CodingKeys: String, CodingKey { case places }

  init(places: [Place], warnings: [String]) { self.places = places; self.warnings = warnings }

  public static func decode(_ rawText: String) throws -> Self {
    let text = BLPlacesContract.unfenced(rawText)
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    let marker = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines)
    if let marker, marker.hasPrefix("BL-REFRESH "), marker != "BL-REFRESH v1" {
      throw ContractError("Unsupported BL-REFRESH version. Use BL-REFRESH v1.")
    }
    let hasMarker = marker == "BL-REFRESH v1"
    let json = hasMarker ? lines.dropFirst().joined(separator: "\n") : text
    let result = inspectJSON(json, hasMarker: hasMarker)
    if !result.problems.isEmpty { throw ContractError(result.problems.joined(separator: "\n")) }
    return result.contract!
  }

  /// Decode each finding separately so an invalid field does not hide other places or fields.
  public static func inspectJSON(_ json: String, hasMarker: Bool = true) -> (contract: Self?, problems: [String]) {
    let data = Data(json.utf8)
    guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      let rows = object["places"] as? [Any] else {
      do { _ = try JSONDecoder().decode(Self.self, from: data) }
      catch { return (nil, ["Could not decode BL-REFRESH JSON: \(describe(error))"]) }
      return (nil, ["Could not decode BL-REFRESH JSON."])
    }
    guard (1...25).contains(rows.count) else { return (nil, ["A refresh set must contain 1–25 places."]) }
    var places: [Place] = []
    var problems: [String] = []
    var seen = Set<String>()
    let fields = RefreshField.allCases.map(\.rawValue) + ["not_found", "note"]
    for (index, rawRow) in rows.enumerated() {
      guard let row = rawRow as? [String: Any] else {
        problems.append("Could not decode BL-REFRESH JSON: places[\(index)] must be an object.")
        continue
      }
      let ref = row["ref"] as? String ?? "", name = row["name"] as? String ?? ""
      let prefix = ref.isEmpty ? "" : "place \(ref): "
      var cleaned = row
      var removedAField = false
      for field in fields where row[field] != nil && !(row[field] is NSNull) {
        var single: [String: Any] = ["ref": ref, "name": name, field: row[field]!]
        if field == "ratings", (row[field] as? [Any])?.isEmpty == true { single["nothing_found"] = true }
        var failedDecode = false
        for _ in 0..<32 {
          do {
            let place = try decodeRow(single)
            // The whole place is checked below, so its ref and name are reported once rather than once per field.
            do { try validate(place, checkCompleteness: false) } catch {
              problems += error.localizedDescription.components(separatedBy: "\n").filter { !$0.hasSuffix(identityProblem) }
            }
            break
          } catch {
            failedDecode = true
            let message = describe(error).replacingOccurrences(of: "places[0]", with: "places[\(index)]")
            problems.append("\(prefix)Could not decode BL-REFRESH JSON: \(message)")
            guard let path = decodingPath(error), path.count >= 3,
              let repaired = repair(single, path: Array(path.dropFirst(2)), field: field) as? [String: Any] else { break }
            single = repaired
          }
        }
        if failedDecode { cleaned.removeValue(forKey: field); removedAField = true }
      }
      do {
        let place = try decodeRow(cleaned)
        // Check cross-field conflicts even when another finding failed to decode.
        do { try validate(place) } catch {
          for message in error.localizedDescription.components(separatedBy: "\n") {
            let absentAfterRepair = message.hasSuffix(completenessProblem) && removedAField
            if !absentAfterRepair && !problems.contains(message) { problems.append(message) }
          }
        }
        if !seen.insert(place.ref).inserted { problems.append("place \(place.ref): appears more than once; send one entry per place.") }
        places.append(place)
      } catch {
        problems.append("\(prefix)Could not decode BL-REFRESH JSON: \(describe(error))")
      }
    }
    return (Self(places: places, warnings: hasMarker ? [] : ["Missing BL-REFRESH v1 contract line."]), problems)
  }

  private static func decodeRow(_ row: [String: Any]) throws -> Place {
    let data = try JSONSerialization.data(withJSONObject: ["places": [row]], options: [.sortedKeys])
    return try JSONDecoder().decode(Self.self, from: data).places[0]
  }

  private static func decodingPath(_ error: any Error) -> [any CodingKey]? {
    guard let error = error as? DecodingError else { return nil }
    switch error {
    case let .keyNotFound(key, context): return context.codingPath + [key]
    case let .typeMismatch(_, context), let .valueNotFound(_, context), let .dataCorrupted(context): return context.codingPath
    @unknown default: return nil
    }
  }

  /// Substitute a valid sentinel only while checking the remaining fields; repaired data is never staged.
  private static func repair(_ value: Any, path: [any CodingKey], field: String) -> Any? {
    guard let key = path.first else { return nil }
    if var array = value as? [Any], let index = key.intValue, array.indices.contains(index) {
      if path.count > 1 {
        guard let child = repair(array[index], path: Array(path.dropFirst()), field: field) else { return nil }
        array[index] = child
        return array
      }
      switch field {
      case "hours": array[index] = "Mo closed"
      case "known_for": array[index] = "Dish"
      case "ratings": array[index] = ["site": "Example", "value": 4, "scale": 5, "count": 1, "url": "https://example.test"] as [String: Any]
      default: return nil
      }
      return array
    }
    guard var object = value as? [String: Any] else { return nil }
    if path.count > 1 {
      guard let child = object[key.stringValue], let repaired = repair(child, path: Array(path.dropFirst()), field: field) else { return nil }
      object[key.stringValue] = repaired
      return object
    }
    let replacement: Any
    switch key.stringValue {
    case "source", "url": replacement = "https://example.test"
    case "quote": replacement = "Quoted"
    case "lines": replacement = ["Mo closed"]
    case "dishes", "ratings": replacement = [String]()
    case "kind": replacement = "any_time"
    case "time": replacement = "00:00"
    case "at": replacement = "2027-01-01T00:00"
    case "days", "months_ahead": replacement = 0
    case "months", "day_of_month", "count": replacement = 1
    case "scale": replacement = 5
    case "value":
      if field == "price" { replacement = 1 }
      else if field == "ratings" { replacement = 4 }
      else if field == "status" { replacement = "open" }
      else { replacement = "https://example.test" }
    case "site": replacement = "Example"
    case "rule": replacement = ["kind": "any_time"]
    default: return nil
    }
    object[key.stringValue] = replacement
    return object
  }

  public static func validateName(_ sent: String, matches actual: String) -> Bool {
    let a = PlaceLabel.normalized(actual), b = PlaceLabel.normalized(sent)
    guard !a.isEmpty, !b.isEmpty else { return false }
    return a == b || a.contains(b) || b.contains(a)
  }

  private static let identityProblem = "ref and name are required."
  private static let completenessProblem = "include a finding, not_found, or a note."

  private static func validate(_ place: Place, checkCompleteness: Bool = true) throws {
    var problems: [String] = []
    func fail(_ message: String) -> ContractError { ContractError("place \(place.ref): \(message)") }
    func check(_ condition: Bool, _ message: String) { if !condition { problems.append(fail(message).localizedDescription) } }
    func url(_ value: String, _ field: String) {
      do { try https(value, field: field, fail: fail) } catch { problems.append(error.localizedDescription) }
    }
    func quoted(_ value: String?, _ field: String, maximum: Int = 300) {
      do { try quote(value, field: field, maximum: maximum, fail: fail) } catch { problems.append(error.localizedDescription) }
    }
    check(!place.ref.isEmpty && !place.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, identityProblem)
    let findings = !place.foundFields.isEmpty
    if place.not_found == nil && place.note == nil && (findings || place.nothing_found) {
      check(place.nothing_found != findings, "include findings or nothing_found: true, not both.")
    } else {
      check(!checkCompleteness || findings || !(place.not_found ?? []).isEmpty
        || !(place.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, completenessProblem)
      for field in RefreshField.allCases where place.foundFields.contains(field) && (place.not_found ?? []).contains(field) {
        check(false, "\(field.rawValue) cannot be both found and not_found.")
      }
      if let note = place.note { check(note.count <= 300, "note must be at most 300 characters.") }
    }
    if let status = place.status {
      check(["open", "temporarily_closed", "closed"].contains(status.value), "status must be open, temporarily_closed, or closed.")
      url(status.source, "status source"); quoted(status.quote, "status")
    }
    if let hours = place.hours {
      url(hours.source, "hours source"); quoted(hours.quote, "hours", maximum: 600)
      check(!hours.lines.isEmpty, "hours must include at least one line.")
      for (index, line) in hours.lines.enumerated() {
        check(hoursLineIsValid(line), "hours line \(index + 1), '\(line)', doesn't parse; use 'Tu-Th 17:30-22:00'.")
      }
    }
    if let website = place.website { url(website.source, "website source"); url(website.value, "website") }
    if let price = place.price {
      check((1...4).contains(price.value), "price must be 1–4.")
      url(price.source, "price source"); quoted(price.quote, "price")
    }
    if let known = place.known_for {
      check(known.value.count <= 300, "known_for must be at most 300 characters.")
      check(known.dishes.count <= 5, "known_for may include at most five dishes.")
      url(known.source, "known_for source")
    }
    check(place.ratings.count <= 6, "there may be at most six ratings.")
    for rating in place.ratings {
      check(!rating.site.isEmpty && rating.scale > 0 && rating.value >= 0 && rating.value <= rating.scale && rating.count >= 0,
        "rating values, scale, or count are out of range.")
      url(rating.url, "rating url")
    }
    if let menu = place.menu { url(menu.url, "menu url") }
    if let booking = place.booking {
      url(booking.source, "booking source"); quoted(booking.quote, "booking")
      if let bookingURL = booking.url { url(bookingURL, "booking url") }
      switch booking.rule {
      case let .daysAhead(days, _): check((0...365).contains(days), "booking days must be 0–365.")
      case let .sameDayMonthsAhead(months, _): check((1...12).contains(months), "booking months must be 1–12.")
      case let .monthly(day, months, _): check((1...31).contains(day) && (0...12).contains(months), "booking day_of_month must be 1–31 and months_ahead 0–12.")
      case .fixedDate, .anyTime, .noReservations: break
      }
    }
    if !problems.isEmpty { throw ContractError(problems.joined(separator: "\n")) }
  }

  /// A line names its days, then `closed` or 24-hour ranges: "Tu-Th 17:30-22:00", "Fr 12:00-15:00, 17:30-23:00",
  /// "Mo closed". `WeeklyHoursParser` alone reads "Tu-Th 5:30-10" as open with no times, so the shape is checked first.
  private static func hoursLineIsValid(_ line: String) -> Bool {
    let day = #"(?:mo|tu|we|th|fr|sa|su)[a-z]*"#
    let days = #"\#(day)(?:-\#(day))?(?:\s*,\s*\#(day)(?:-\#(day))?)*"#
    let clock = #"(?:[01]?\d|2\d):[0-5]\d"#
    let range = #"\#(clock)\s*[-–]\s*\#(clock)"#
    let pattern = #"^\s*\#(days)\s+(?:closed|\#(range)(?:\s*,\s*\#(range))*)\s*$"#
    guard line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil else { return false }
    return WeeklyHoursParser.parse([line]) != nil
  }

  /// A decoding failure as a path and a reason a chat can act on: "places[0].booking.rule.time: Use HH:mm."
  private static func describe(_ error: any Error) -> String {
    guard let error = error as? DecodingError else { return error.localizedDescription }
    func path(_ keys: [any CodingKey]) -> String {
      let joined = keys.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
      return joined.hasPrefix(".") ? String(joined.dropFirst()) : joined
    }
    switch error {
    case let .keyNotFound(key, context): return "\(path(context.codingPath + [key])) is required."
    case let .typeMismatch(type, context): return "\(path(context.codingPath)) must be \(type)."
    case let .valueNotFound(_, context): return "\(path(context.codingPath)) is required."
    case let .dataCorrupted(context):
      let at = path(context.codingPath)
      return at.isEmpty ? context.debugDescription : "\(at): \(context.debugDescription)"
    @unknown default: return "\(error)"
    }
  }

  private static func https(_ raw: String, field: String, fail: (String) -> ContractError) throws {
    guard let url = URL(string: raw), url.scheme?.lowercased() == "https", url.host != nil else {
      throw fail("\(field) must be an https URL.")
    }
  }
  private static func quote(_ value: String?, field: String, maximum: Int = 300, fail: (String) -> ContractError) throws {
    guard let value, !value.isEmpty, value.count <= maximum else { throw fail("\(field) quote is required and must be at most \(maximum) characters.") }
  }

  public enum ContractError: Error, Equatable, LocalizedError, Sendable {
    case message(String)
    public init(_ message: String) { self = .message(message) }
    public var errorDescription: String? { if case let .message(message) = self { message } else { nil } }
  }
}
