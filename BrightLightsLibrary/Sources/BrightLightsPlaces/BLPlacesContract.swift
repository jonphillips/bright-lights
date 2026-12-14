import BrightLightsSchema
import Foundation

public struct BLPlacesContract: Decodable, Equatable, Sendable {
  public typealias CrowdCoverage = BrightLightsSchema.CrowdCoverage

  public struct Source: Decodable, Equatable, Sendable {
    public var url: String
    public var publisher: String
    public var coverage: CrowdCoverage

    private enum CodingKeys: String, CodingKey { case url, publisher, coverage }

    /// Missing or unknown fields become messages the chat can act on, not Foundation's decoding text.
    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      url = try container.decodeIfPresent(String.self, forKey: .url) ?? ""
      publisher = try container.decodeIfPresent(String.self, forKey: .publisher) ?? ""
      guard let raw = try container.decodeIfPresent(String.self, forKey: .coverage) else {
        throw ContractError(#"source needs coverage: "whole" if you read every comment, else "partial"."#)
      }
      guard let coverage = CrowdCoverage(rawValue: raw) else {
        throw ContractError(#"source coverage must be "whole" or "partial"."#)
      }
      self.coverage = coverage
    }
  }

  public struct Quote: Decodable, Equatable, Sendable {
    public var text: String
    public var url: String?
  }

  public struct Dish: Decodable, Equatable, Sendable {
    public var name: String
    public var mentions: Int?
  }

  public struct Label: Decodable, Equatable, Sendable {
    public var facet: String?
    public var label: String

    public init(facet: String? = nil, label: String) {
      self.facet = facet; self.label = label
    }

    private enum CodingKeys: String, CodingKey { case facet, label }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      facet = try container.decodeIfPresent(String.self, forKey: .facet)
      label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
    }
  }

  public struct Place: Decodable, Equatable, Sendable {
    public var name: String
    public var area: String?
    public var address: String?
    public var website: String?
    public var image_url: String?
    public var image_page: String?
    public var why: String
    public var labels: [Label] = []
    public var mentions: Int?
    public var quotes: [Quote] = []
    public var dishes: [Dish] = []

    private enum CodingKeys: String, CodingKey { case name, area, address, website, image_url, image_page, why, labels, mentions, quotes, dishes }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
      area = try container.decodeIfPresent(String.self, forKey: .area)
      address = try container.decodeIfPresent(String.self, forKey: .address)
      website = try container.decodeIfPresent(String.self, forKey: .website)
      image_url = try container.decodeIfPresent(String.self, forKey: .image_url)
      image_page = try container.decodeIfPresent(String.self, forKey: .image_page)
      why = try container.decodeIfPresent(String.self, forKey: .why) ?? ""
      labels = try container.decodeIfPresent([Label].self, forKey: .labels) ?? []
      mentions = try container.decodeIfPresent(Int.self, forKey: .mentions)
      quotes = try container.decodeIfPresent([Quote].self, forKey: .quotes) ?? []
      dishes = try container.decodeIfPresent([Dish].self, forKey: .dishes) ?? []
    }
  }

  public var title: String
  public var note: String?
  public var places: [Place]
  public var warnings: [String]
  public var source: Source?

  private enum CodingKeys: String, CodingKey { case title, note, places, source }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
    note = try container.decodeIfPresent(String.self, forKey: .note)
    places = try container.decodeIfPresent([Place].self, forKey: .places) ?? []
    source = try container.decodeIfPresent(Source.self, forKey: .source)
    warnings = []
    try validate()
  }

  private init(title: String, note: String?, places: [Place], warnings: [String], source: Source? = nil) {
    self.title = title
    self.note = note
    self.places = places
    self.warnings = warnings
    self.source = source
  }

  public static func decode(_ rawText: String) throws -> Self {
    let text = unfenced(rawText)
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    let hasMarker = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines) == "BL-PLACES v1"
    if let first = lines.first, first.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("BL-PLACES "), !hasMarker {
      throw ContractError("Unsupported BL-PLACES version. Use BL-PLACES v1.")
    }
    let jsonText = hasMarker ? lines.dropFirst().joined(separator: "\n") : text
    let decoded: Self
    do {
      decoded = try JSONDecoder().decode(Self.self, from: Data(jsonText.utf8))
    } catch let error as ContractError {
      throw error
    } catch {
      throw ContractError("Could not decode BL-PLACES JSON: \(error.localizedDescription)")
    }
    guard !hasMarker else { return decoded }
    return Self(title: decoded.title, note: decoded.note, places: decoded.places,
      warnings: ["Missing BL-PLACES v1 contract line."], source: decoded.source)
  }

  /// Paste defaults to BL-PLACES when no marker is present. A marked paste is routed by its
  /// contract line so another chat file kind can add its own decoder without guessing from JSON.
  public static func decodePaste(_ rawText: String) throws -> Self {
    let text = unfenced(rawText)
    let marker = text.split(separator: "\n", omittingEmptySubsequences: false).first?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if let marker, marker.hasPrefix("BL-"), marker != "BL-PLACES v1" {
      throw ContractError("This clipboard contains a different chat contract. Paste a BL-PLACES v1 set.")
    }
    return try decode(text)
  }

  /// Text as a chat prints it: trimmed, and out of a Markdown code fence when the whole text is one.
  public static func unfenced(_ text: String) -> String {
    var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("```"), trimmed.hasSuffix("```"), trimmed.count > 6 else { return trimmed }
    trimmed = String(trimmed.dropLast(3))
    if let firstNewline = trimmed.firstIndex(of: "\n") { trimmed = String(trimmed[trimmed.index(after: firstNewline)...]) }
    return trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private func validate() throws {
    guard (1...80).contains(title.trimmingCharacters(in: .whitespacesAndNewlines).count) else {
      throw ContractError("Title must be 1–80 characters.")
    }
    guard (1...(source == nil ? 50 : 150)).contains(places.count) else {
      throw ContractError(source == nil ? "A set must contain 1–50 places." : "A crowd list must contain 1–150 places.")
    }
    if let source {
      guard (1...40).contains(source.publisher.trimmingCharacters(in: .whitespacesAndNewlines).count) else {
        throw ContractError("Source publisher must be 1–40 characters.")
      }
      guard let url = URL(string: source.url), url.scheme?.lowercased() == "https", let host = url.host else {
        throw ContractError("Source URL must be an https URL with a host.")
      }
      if ["reddit.com", "www.reddit.com", "old.reddit.com", "new.reddit.com", "np.reddit.com"].contains(host.lowercased()), url.pathComponents.contains("s") {
        throw ContractError("Use the thread's own URL (/comments/…), not a share link.")
      }
    }
    for (index, place) in places.enumerated() {
      let number = index + 1
      guard !place.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw ContractError("Place \(number) has no name.")
      }
      guard !place.why.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw ContractError("Place \(number) has no why.")
      }
      guard place.labels.count <= 8 else { throw ContractError("Place \(number) has more than eight labels.") }
      if source == nil && (place.mentions != nil || !place.quotes.isEmpty || !place.dishes.isEmpty) {
        throw ContractError("Place \(number): mentions, quotes and dishes need a source.")
      }
      if source != nil {
        guard let mentions = place.mentions, mentions >= 1 else { throw ContractError("Place \(number) needs mentions of 1 or more.") }
        guard place.quotes.count <= 3 else { throw ContractError("Place \(number) has more than three quotes.") }
        guard place.quotes.count <= mentions else { throw ContractError("Place \(number) has more quotes than mentions.") }
        for quote in place.quotes {
          guard (1...200).contains(quote.text.trimmingCharacters(in: .whitespacesAndNewlines).count) else {
            throw ContractError("Place \(number) quote must be 1–200 characters.")
          }
          if let value = quote.url, !Self.isHTTPS(value) { throw ContractError("Place \(number) has a non-https quote URL.") }
        }
        guard place.dishes.count <= 8 else { throw ContractError("Place \(number) has more than eight dishes.") }
        for dish in place.dishes {
          guard (1...60).contains(dish.name.trimmingCharacters(in: .whitespacesAndNewlines).count) else {
            throw ContractError("Place \(number) dish name must be 1–60 characters.")
          }
          if let count = dish.mentions, count < 1 || count > mentions {
            throw ContractError("Place \(number) dish mentions must be 1 or more and no more than the place's.")
          }
        }
      }
      for label in place.labels where label.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        throw ContractError("Place \(number) has an empty label.")
      }
      if place.image_url != nil, place.image_page == nil {
        throw ContractError("Place \(number) has an image_url but no image_page.")
      }
      for (field, value) in [("image_url", place.image_url), ("image_page", place.image_page)] {
        if let value, let url = URL(string: value), url.scheme?.lowercased() == "https", url.host != nil { continue }
        if value != nil { throw ContractError("Place \(number) has an invalid \(field); use an https URL.") }
      }
    }
  }

  private static func isHTTPS(_ value: String) -> Bool {
    guard let url = URL(string: value) else { return false }
    return url.scheme?.lowercased() == "https" && url.host != nil
  }

  public enum ContractError: Error, Equatable, LocalizedError, Sendable {
    case message(String)
    public init(_ message: String) { self = .message(message) }
    public var errorDescription: String? {
      if case let .message(message) = self { return message }
      return nil
    }
  }
}
