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

      private enum Keys: String, CodingKey { case kind, days, months, day_of_month, months_ahead, time, at }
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
    private enum CodingKeys: String, CodingKey { case ref, name, status, hours, website, price, known_for, ratings, menu, booking, nothing_found }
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
    }
  }

  public var places: [Place]
  public var warnings: [String] = []
  private enum CodingKeys: String, CodingKey { case places }

  private init(places: [Place], warnings: [String]) { self.places = places; self.warnings = warnings }

  public static func decode(_ rawText: String) throws -> Self {
    let text = BLPlacesContract.unfenced(rawText)
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    let marker = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines)
    if let marker, marker.hasPrefix("BL-REFRESH "), marker != "BL-REFRESH v1" {
      throw ContractError("Unsupported BL-REFRESH version. Use BL-REFRESH v1.")
    }
    let hasMarker = marker == "BL-REFRESH v1"
    let json = hasMarker ? lines.dropFirst().joined(separator: "\n") : text
    let decoded: Self
    do { decoded = try JSONDecoder().decode(Self.self, from: Data(json.utf8)) }
    catch {
      let placeIndex: Int? = {
        guard let decodingError = error as? DecodingError else { return nil }
        let path: [any CodingKey]
        switch decodingError {
        case let .typeMismatch(_, context), let .valueNotFound(_, context), let .keyNotFound(_, context),
          let .dataCorrupted(context): path = context.codingPath
        @unknown default: return nil
        }
        return path.first(where: { $0.intValue != nil })?.intValue
      }()
      let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
      let rows = object?["places"] as? [[String: Any]] ?? []
      let location = placeIndex.flatMap { rows.indices.contains($0) ? rows[$0]["ref"] as? String : nil }
      let prefix = location.map { "place \($0): " } ?? ""
      throw ContractError("\(prefix)Could not decode BL-REFRESH JSON: \(describe(error))")
    }
    guard (1...25).contains(decoded.places.count) else { throw ContractError("A refresh set must contain 1–25 places.") }
    for place in decoded.places { try validate(place) }
    var seen = Set<String>()
    for place in decoded.places where !seen.insert(place.ref).inserted {
      throw ContractError("place \(place.ref): appears more than once; send one entry per place.")
    }
    return Self(places: decoded.places, warnings: hasMarker ? [] : ["Missing BL-REFRESH v1 contract line."])
  }

  public static func validateName(_ sent: String, matches actual: String) -> Bool {
    let a = PlaceLabel.normalized(actual), b = PlaceLabel.normalized(sent)
    guard !a.isEmpty, !b.isEmpty else { return false }
    return a == b || a.contains(b) || b.contains(a)
  }

  private static func validate(_ place: Place) throws {
    func fail(_ message: String) -> ContractError { ContractError("place \(place.ref): \(message)") }
    guard !place.ref.isEmpty, !place.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw fail("ref and name are required.")
    }
    let findings = [place.status != nil, place.hours != nil, place.website != nil, place.price != nil,
      place.known_for != nil, !place.ratings.isEmpty, place.menu != nil, place.booking != nil].contains(true)
    guard place.nothing_found != findings else { throw fail("include findings or nothing_found: true, not both.") }
    if let status = place.status {
      guard ["open", "temporarily_closed", "closed"].contains(status.value) else { throw fail("status must be open, temporarily_closed, or closed.") }
      try https(status.source, field: "status source", fail: fail)
      try quote(status.quote, field: "status", fail: fail)
    }
    if let hours = place.hours {
      try https(hours.source, field: "hours source", fail: fail); try quote(hours.quote, field: "hours", fail: fail)
      guard !hours.lines.isEmpty else { throw fail("hours must include at least one line.") }
      for (index, line) in hours.lines.enumerated() where !hoursLineIsValid(line) {
        throw fail("hours line \(index + 1), '\(line)', doesn't parse; use 'Tu-Th 17:30-22:00'.")
      }
    }
    if let website = place.website { try https(website.source, field: "website source", fail: fail); try https(website.value, field: "website", fail: fail) }
    if let price = place.price {
      guard (1...4).contains(price.value) else { throw fail("price must be 1–4.") }
      try https(price.source, field: "price source", fail: fail); try quote(price.quote, field: "price", fail: fail)
    }
    if let known = place.known_for {
      guard known.value.count <= 300 else { throw fail("known_for must be at most 300 characters.") }
      guard known.dishes.count <= 5 else { throw fail("known_for may include at most five dishes.") }
      try https(known.source, field: "known_for source", fail: fail)
    }
    guard place.ratings.count <= 6 else { throw fail("there may be at most six ratings.") }
    for rating in place.ratings {
      guard !rating.site.isEmpty, rating.scale > 0, rating.value >= 0, rating.value <= rating.scale, rating.count >= 0 else {
        throw fail("rating values, scale, or count are out of range.")
      }
      try https(rating.url, field: "rating url", fail: fail)
    }
    if let menu = place.menu { try https(menu.url, field: "menu url", fail: fail) }
    if let booking = place.booking {
      try https(booking.source, field: "booking source", fail: fail); try quote(booking.quote, field: "booking", fail: fail)
      if let url = booking.url { try https(url, field: "booking url", fail: fail) }
      switch booking.rule {
      case let .daysAhead(days, _): guard (0...365).contains(days) else { throw fail("booking days must be 0–365.") }
      case let .sameDayMonthsAhead(months, _): guard (1...12).contains(months) else { throw fail("booking months must be 1–12.") }
      case let .monthly(day, months, _): guard (1...31).contains(day), (0...12).contains(months) else { throw fail("booking day_of_month must be 1–31 and months_ahead 0–12.") }
      case .fixedDate, .anyTime, .noReservations: break
      }
    }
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
  private static func quote(_ value: String?, field: String, fail: (String) -> ContractError) throws {
    guard let value, !value.isEmpty, value.count <= 300 else { throw fail("\(field) quote is required and must be at most 300 characters.") }
  }

  public enum ContractError: Error, Equatable, LocalizedError, Sendable {
    case message(String)
    public init(_ message: String) { self = .message(message) }
    public var errorDescription: String? { if case let .message(message) = self { message } else { nil } }
  }
}
