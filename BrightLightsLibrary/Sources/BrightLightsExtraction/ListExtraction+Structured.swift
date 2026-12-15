import CoreFoundation
import Foundation

extension ListExtraction {
  static func metadata(in document: PageDocument) -> (title: String?, publisher: String?) {
    let roots: [Any]
    switch document {
    case .json: roots = (try? JSONLDReader.roots(in: document.rawValue, isJSON: true)) ?? []
    case .html: roots = (try? JSONLDReader.roots(in: document.rawValue)) ?? []
    }
    var fallbackTitle: String?
    var fallbackPublisher: String?
    if case .html = document {
      for tag in ["h1", "title"] where fallbackTitle == nil {
        fallbackTitle = cleanTitle(document.rawValue.range(of: "(?is)<\(tag)[^>]*>(.*?)</\(tag)>", options: .regularExpression)
          .map { String(document.rawValue[$0]).replacingOccurrences(of: "(?is)</?\(tag)[^>]*>", with: "", options: .regularExpression) })
      }
      if let meta = document.rawValue.range(of: #"(?is)<meta\b[^>]*(?:property|name)=["'](?:og:site_name|application-name)["'][^>]*>"#, options: .regularExpression) {
        let tag = String(document.rawValue[meta])
        fallbackPublisher = tag.range(of: #"(?i)content=["']([^"']+)["']"#, options: .regularExpression)
          .map { String(tag[$0]).replacingOccurrences(of: #"(?i)^content=["']|["']$"#, with: "", options: .regularExpression) }
      }
    }
    var found: (String?, String?) = (nil, nil)
    func visit(_ value: Any) {
      if let object = value as? [String: Any] {
        let types = (object["@type"] as? [String]) ?? [object["@type"] as? String ?? ""]
        if types.contains(where: { $0.hasSuffix("ItemList") }) {
          found = (string(object["name"]), string((object["publisher"] as? [String: Any])?["name"]) ?? string(object["publisher"]))
        }
        object.values.forEach(visit)
      } else if let array = value as? [Any] { array.forEach(visit) }
    }
    roots.forEach(visit)
    return (fallbackTitle ?? cleanTitle(found.0), cleanText(fallbackPublisher) ?? cleanText(found.1))
  }

  private static func cleanTitle(_ value: String?) -> String? {
    guard let value else { return nil }
    let withBreaks = value.replacingOccurrences(of: "(?i)<br\\s*/?>", with: " ", options: .regularExpression)
    return cleanText(ExtractionEngine.decodeEntities(withBreaks.replacingOccurrences(of: "(?s)<[^>]+>", with: "", options: .regularExpression)))
  }

  private static func cleanText(_ value: String?) -> String? {
    guard let value else { return nil }
    let text = ExtractionEngine.decodeEntities(value).components(separatedBy: .whitespacesAndNewlines)
      .filter { !$0.isEmpty }.joined(separator: " ")
    return text.isEmpty ? nil : text
  }

  static func itemList(in document: PageDocument) -> (
    title: String?, publisher: String?, entries: [ExtractedListEntry], droppedEntries: Int
  )? {
    guard case .html = document else { return nil }
    for json in ((try? JSONLDReader.roots(in: document.rawValue)) ?? []).reversed() {
      var result: (String?, String?, [ExtractedListEntry], Int)?
      func visit(_ value: Any) {
        if let object = value as? [String: Any] {
          let types = (object["@type"] as? [String]) ?? [object["@type"] as? String ?? ""]
          if types.contains(where: { $0.hasSuffix("ItemList") }) {
            let elements = object["itemListElement"] as? [Any] ?? []
            var droppedEntries = 0
            let entries = elements.compactMap { element -> ExtractedListEntry? in
              let row = element as? [String: Any] ?? [:]
              let item = row["item"] as? [String: Any] ?? row
              guard let name = string(item["name"]) else { droppedEntries += 1; return nil }
              let rank = (row["position"] as? Int) ?? (string(row["position"]).flatMap(Int.init))
              let geo = (item["geo"] as? [String: Any]) ?? (row["geo"] as? [String: Any]) ?? [:]
              let latitude = number(geo["latitude"])
              let longitude = number(geo["longitude"])
              let address = addressText(item["address"] ?? row["address"])
              return ExtractedListEntry(rank: rank, name: decode(name), rating: rating(in: item),
                blurb: string(item["description"]).map(decode), address: address,
                imageURL: string(item["image"]).map(decode), latitude: latitude, longitude: longitude)
            }
            result = (string(object["name"]).map(decode), string((object["publisher"] as? [String: Any])?["name"]).map(decode), entries, droppedEntries)
          }
          object.values.forEach(visit)
        } else if let array = value as? [Any] { array.forEach(visit) }
      }
      visit(json)
      if let result { return (result.0, result.1, result.2, result.3) }
    }
    return nil
  }

  private static func decode(_ value: String) -> String { ExtractionEngine.decodeEntities(value) }
  private static func number(_ value: Any?) -> Double? {
    if let number = value as? NSNumber { return number.doubleValue }
    if let string = value as? String { return Double(string.trimmingCharacters(in: .whitespacesAndNewlines)) }
    return nil
  }

  private static func addressText(_ value: Any?) -> String? {
    if let address = string(value) { return decode(address) }
    guard let parts = value as? [String: Any] else { return nil }
    if let name = string(parts["name"]) { return decode(name) }
    let street = string(parts["streetAddress"])
    let locality = string(parts["addressLocality"])
    let region = string(parts["addressRegion"])
    let postal = string(parts["postalCode"])
    let city = [locality, region].compactMap { $0 }.joined(separator: ", ")
    let cityAndPostal = [city.isEmpty ? nil : city, postal].compactMap { $0 }.joined(separator: " ")
    let partsText = [street, cityAndPostal.isEmpty ? nil : cityAndPostal].compactMap { $0 }
    return partsText.isEmpty ? nil : decode(partsText.joined(separator: ", "))
  }

  private static func rating(in item: [String: Any]) -> String? {
    let ratingObject: [String: Any]?
    if let aggregate = item["aggregateRating"] as? [String: Any] {
      ratingObject = aggregate
    } else if let review = item["review"] as? [String: Any] {
      ratingObject = review["reviewRating"] as? [String: Any]
    } else if let reviews = item["review"] as? [[String: Any]], let first = reviews.first {
      ratingObject = first["reviewRating"] as? [String: Any]
    } else {
      ratingObject = nil
    }
    guard let ratingObject, let value = ratingText(ratingObject["ratingValue"]) else { return nil }
    guard let best = ratingText(ratingObject["bestRating"]), !isDefaultBestRating(best) else { return value }
    return "\(value)/\(best)"
  }

  private static func isDefaultBestRating(_ value: String) -> Bool {
    guard let number = Double(value) else { return false }
    return number == 5 || number == 10
  }

  private static func ratingText(_ value: Any?) -> String? {
    if let text = value as? String { return string(text) }
    guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
    return number.stringValue
  }
}
