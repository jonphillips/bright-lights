import Foundation

/// The name and address advertised by a public venue page.
public struct PlacePageDetails: Equatable, Sendable {
  public var name: String
  public var address: String?

  public init(name: String, address: String? = nil) {
    self.name = name
    self.address = address
  }

  /// Review-dependent: a share page's markup is untrusted; the sheet exposes its name and address before adding.
  /// Prefers schema.org venue data, then Open Graph metadata, then the document title.
  public static func read(from html: String) -> Self? {
    if let structured = structuredDetails(in: html) { return structured }
    let metadata = metaTags(in: html)
    if let name = metadata["og:title"].flatMap(clean) ?? metadata["og:site_name"].flatMap(clean), !name.isEmpty {
      let addressParts = ["og:street-address", "og:locality", "og:region", "og:postal-code"]
        .compactMap { metadata[$0].flatMap(clean) }
      return Self(name: name, address: addressParts.isEmpty ? nil : addressParts.joined(separator: ", "))
    }
    guard let title = firstMatch(#"(?is)<title[^>]*>(.*?)</title>"#, in: html).flatMap(clean), !title.isEmpty else {
      return nil
    }
    return Self(name: title)
  }

  private static func structuredDetails(in html: String) -> Self? {
    let scripts = matches(#"(?is)<script\b[^>]*type\s*=\s*[\"']application/ld\+json[\"'][^>]*>(.*?)</script\s*>"#, in: html)
    for script in scripts {
      guard let data = script.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) else { continue }
      for venue in venueObjects(in: object) {
        guard let name = (venue["name"] as? String).flatMap(clean), !name.isEmpty else { continue }
        return Self(name: name, address: address(in: venue["address"]))
      }
    }
    return nil
  }

  private static func venueObjects(in value: Any) -> [[String: Any]] {
    if let array = value as? [Any] { return array.flatMap(venueObjects) }
    guard let object = value as? [String: Any] else { return [] }
    var results: [[String: Any]] = []
    if let graph = object["@graph"] { results += venueObjects(in: graph) }
    if isVenue(object["@type"]) { results.append(object) }
    return results
  }

  private static func isVenue(_ type: Any?) -> Bool {
    let types = (type as? [String]) ?? (type as? String).map { [$0] } ?? []
    return types.contains { raw in
      let name = raw.split(separator: "/").last.map(String.init) ?? raw
      return ["Restaurant", "LocalBusiness", "Place"].contains(name)
    }
  }

  private static func address(in value: Any?) -> String? {
    if let string = value as? String { return clean(string) }
    guard let address = value as? [String: Any] else { return nil }
    let parts = ["streetAddress", "addressLocality", "addressRegion", "postalCode", "addressCountry"]
      .compactMap { address[$0] as? String }.compactMap(clean)
    return parts.isEmpty ? nil : parts.joined(separator: ", ")
  }

  private static func metaTags(in html: String) -> [String: String] {
    var values: [String: String] = [:]
    for tag in matches(#"(?is)(<meta\b[^>]*>)"#, in: html) {
      guard
        let key = attribute("(?:property|name)", in: tag)?.lowercased(),
        let value = attribute("content", in: tag)
      else { continue }
      values[key] = value
    }
    return values
  }

  private static func attribute(_ name: String, in tag: String) -> String? {
    firstMatch("(?is)\\b\(name)\\s*=\\s*([\\\"'])(.*?)\\1", in: tag, group: 2)
  }

  private static func matches(_ pattern: String, in value: String) -> [String] {
    let nsValue = value as NSString
    let regex = try? NSRegularExpression(pattern: pattern)
    return regex?.matches(in: value, range: NSRange(location: 0, length: nsValue.length)).compactMap { match in
      guard match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: value) else { return nil }
      return String(value[range])
    } ?? []
  }

  private static func firstMatch(_ pattern: String, in value: String, group: Int = 1) -> String? {
    let nsValue = value as NSString
    guard
      let regex = try? NSRegularExpression(pattern: pattern),
      let match = regex.firstMatch(in: value, range: NSRange(location: 0, length: nsValue.length)),
      match.numberOfRanges > group,
      let range = Range(match.range(at: group), in: value)
    else { return nil }
    return String(value[range])
  }

  private static func clean(_ value: String) -> String? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
