import CoreFoundation
import Dependencies
import Foundation
import LLMClientKit

/// Reads a published list. Fidelity is review-dependent: original names, details and blurbs survive
/// for the later review surface; area and image URL are extracted only to support matching/reporting.
public struct ListExtraction: Sendable {
  private struct ModelExtraction {
    var entries: [ExtractedListEntry]
    var warnings: [String]
    var inputTokens: Int
    var outputTokens: Int
    var droppedNamelessCount: Int
    var complete: Bool
  }
  private struct ChunkResult {
    var index: Int
    var entries: [ExtractedListEntry]
    var inputTokens: Int
    var outputTokens: Int
    var dropped: Int
    var complete: Bool
    var warning: String?
  }
  // M5 S2 sizes each request at about 25k characters, with the listing engine's existing 16k reply cap.
  private static let chunkCharacterLimit = 25_000
  private static let replyTokenLimit = 16_000
  @Dependency(\.modelClient) private var modelClient

  public init() {}

  public func extract(_ document: PageDocument, pageURL: URL,
    progress: (@Sendable (Int, Int) async -> Void)? = nil
  ) async throws -> ListExtractionResult {
    let metadata = Self.metadata(in: document)
    if let structured = Self.itemList(in: document), !structured.entries.isEmpty {
      var entries = structured.entries
      var warnings: [String] = []
      var modelCalls = 0
      var inputTokens = 0
      var outputTokens = 0
      var ratingsFromText = false
      if entries.allSatisfy({ $0.rating == nil }) {
        let paragraphs = Self.paragraphs(document)
        let chunks = Self.overlappingChunks(Self.chunks(paragraphs, limit: Self.chunkCharacterLimit), overlapLimit: 3_000)
        modelCalls = chunks.count
        let read = await ListRatingsTextExtractor().extract(chunks, pageURL: pageURL, progress: progress)
        inputTokens = read.inputTokens
        outputTokens = read.outputTokens
        if read.complete {
          entries = ListRatingsTextExtractor.merge(read.rows, into: entries)
          ratingsFromText = entries.contains { $0.rating != nil }
        }
        // A page that prints no ratings is not a failure; a failed read, or ratings that fit no entry, is.
        if !read.complete || (!read.rows.isEmpty && !ratingsFromText) {
          warnings.append("Ratings couldn't be read from the page's text.")
        }
      }
      return Self.result(entries: entries, title: metadata.title ?? structured.title,
        publisher: metadata.publisher ?? structured.publisher, rung: .itemList,
        warnings: warnings, modelCalls: modelCalls, inputTokens: inputTokens, outputTokens: outputTokens,
        droppedNamelessCount: structured.droppedEntries, ratingsFromText: ratingsFromText)
    }

    let paragraphs = Self.paragraphs(document)
    let chunks = Self.overlappingChunks(Self.chunks(paragraphs, limit: Self.chunkCharacterLimit), overlapLimit: 3_000)
    let extraction = try await extractChunks(chunks, pageURL: pageURL, progress: progress)
    return Self.result(entries: extraction.entries, title: metadata.title, publisher: metadata.publisher,
      rung: .model, warnings: extraction.warnings, modelCalls: chunks.count,
      inputTokens: extraction.inputTokens, outputTokens: extraction.outputTokens,
      droppedNamelessCount: extraction.droppedNamelessCount, complete: extraction.complete)
  }

  private func extractChunks(_ chunks: [String], pageURL: URL,
    progress: (@Sendable (Int, Int) async -> Void)?
  ) async throws -> ModelExtraction {
    let chunkResults = try await withThrowingTaskGroup(of: ChunkResult.self) { group in
      func add(_ index: Int, _ chunk: String) {
        group.addTask { try await extractChunk(index, chunk: chunk, count: chunks.count, pageURL: pageURL) }
      }
      var next = 0
      while next < min(4, chunks.count) { add(next, chunks[next]); next += 1 }
      var results: [ChunkResult] = []
      while let result = try await group.next() {
        results.append(result)
        await progress?(results.count, chunks.count)
        if next < chunks.count { add(next, chunks[next]); next += 1 }
      }
      return results.sorted { $0.index < $1.index }
    }
    var entries: [ExtractedListEntry] = []
    var warnings: [String] = []
    var inputTokens = 0
    var outputTokens = 0
    var droppedNamelessCount = 0
    var complete = true
    var previousChunkIdentities = Set<String>()
    for chunk in chunkResults {
      inputTokens += chunk.inputTokens
      outputTokens += chunk.outputTokens
      droppedNamelessCount += chunk.dropped
      complete = complete && chunk.complete
      if let warning = chunk.warning { warnings.append(warning) }
      entries.append(contentsOf: chunk.entries.filter { !previousChunkIdentities.contains(Self.identity(of: $0)) })
      previousChunkIdentities = Set(chunk.entries.map(Self.identity(of:)))
    }
    return ModelExtraction(entries: entries, warnings: warnings, inputTokens: inputTokens,
      outputTokens: outputTokens, droppedNamelessCount: droppedNamelessCount, complete: complete)
  }

  private func extractChunk(_ index: Int, chunk: String, count: Int, pageURL: URL) async throws -> ChunkResult {
    let request = ModelRequest(
      tier: .frontierPreferred,
      system: "Read a published ranked or unranked place list. Extract only entries explicitly present in the supplied page text. Preserve each printed name and the exact one-line details, joining printed detail cells with ' · '. Rating is the entry's own printed score or rating, exactly as printed (for example 8.4, ★★, 4.5/5), never its rank or price. Keep it out of details. Preserve every paragraph of an entry's printed commentary verbatim and in order, joining paragraphs with a blank line; do not summarize, reword, or omit any of it. Keep street address separate from website URLs and out of the blurb. Rank is an integer only when explicitly shown. Area is a neighborhood or borough stated in the details, for matching only. imageURL is the entry's image URL when present in page links; otherwise empty. Do not invent, merge, or deduplicate entries. Return only JSON matching the schema.",
      prompt: "Page: \(pageURL.absoluteString)\nChunk \(index + 1) of \(count):\n\(chunk)",
      maxTokens: Self.replyTokenLimit,
      responseFormat: .jsonSchema(name: "place_list_entries", schema: Self.modelSchema())
    )
    let response = try await modelClient.complete(request)
    let input = response.usage?.inputTokens ?? 0
    let output = response.usage?.outputTokens ?? 0
    let complete = response.stopReason != "max_tokens" && response.stopReason != "max_output_tokens"
    guard let rows = Self.modelRows(response.text) else {
      return ChunkResult(index: index, entries: [], inputTokens: input, outputTokens: output, dropped: 0,
        complete: complete, warning: "Chunk \(index + 1) returned unreadable list data.")
    }
    var entries: [ExtractedListEntry] = []
    var dropped = 0
    for row in rows {
      guard let name = Self.string(row["name"]) else { dropped += 1; continue }
      entries.append(ExtractedListEntry(rank: row["rank"] as? Int, name: name, rating: Self.string(row["rating"]),
        details: Self.string(row["details"]), blurb: Self.string(row["blurb"]),
        area: Self.string(row["area"]), address: Self.string(row["address"]), imageURL: Self.string(row["imageURL"])))
    }
    return ChunkResult(index: index, entries: entries, inputTokens: input, outputTokens: output,
      dropped: dropped, complete: complete,
      warning: complete ? nil : "Chunk \(index + 1) hit the token limit; entries may be missing.")
  }

  private static func identity(of entry: ExtractedListEntry) -> String {
    "\(entry.rank.map(String.init) ?? "nil")|\(PlaceNameNormalization.normalized(entry.name))"
  }

  static func chunks(_ paragraphs: [String], limit: Int) -> [String] {
    var result: [String] = []
    var current = ""
    for paragraph in paragraphs where !paragraph.isEmpty {
      if !current.isEmpty, current.count + paragraph.count + 2 > limit {
        result.append(current)
        current = ""
      }
      if paragraph.count > limit {
        if !current.isEmpty { result.append(current); current = "" }
        var remainder = paragraph[...]
        while remainder.count > limit {
          let cut = remainder.index(remainder.startIndex, offsetBy: limit)
          result.append(String(remainder[..<cut]))
          remainder = remainder[cut...]
        }
        current = String(remainder)
      } else {
        current += current.isEmpty ? paragraph : "\n\n" + paragraph
      }
    }
    if !current.isEmpty { result.append(current) }
    return result
  }

  static func overlappingChunks(_ chunks: [String], overlapLimit: Int) -> [String] {
    guard chunks.count > 1 else { return chunks }
    return chunks.indices.map { index in
      guard index > 0 else { return chunks[index] }
      let paragraphs = chunks[index - 1].components(separatedBy: "\n\n")
      var overlap: [String] = []
      var count = 0
      for paragraph in paragraphs.reversed() {
        guard count + paragraph.count + (overlap.isEmpty ? 0 : 2) <= overlapLimit else { break }
        overlap.insert(paragraph, at: 0)
        count += paragraph.count + (overlap.count > 1 ? 2 : 0)
      }
      return (overlap + [chunks[index]]).joined(separator: "\n\n")
    }
  }

  private static func result(entries: [ExtractedListEntry], title: String?, publisher: String?, rung: ListExtractionResult.Rung,
    warnings: [String] = [], modelCalls: Int = 0, inputTokens: Int = 0, outputTokens: Int = 0,
    droppedNamelessCount: Int = 0, complete: Bool = true, ratingsFromText: Bool = false
  ) -> ListExtractionResult {
    var warnings = warnings
    let ranks = entries.compactMap(\.rank)
    let rankCounts = Dictionary(grouping: ranks, by: { $0 })
    let repeatedRanks = rankCounts.filter { $0.value.count > 1 }.keys.sorted()
    let orderedRanks = rankCounts.keys.sorted()
    let skippedRanks = zip(orderedRanks, orderedRanks.dropFirst()).flatMap { current, next in
      current + 1 < next ? Array((current + 1)..<next) : []
    }
    if !repeatedRanks.isEmpty { warnings.append("Some ranks repeat.") }
    if !skippedRanks.isEmpty { warnings.append("Some ranks are missing.") }
    return ListExtractionResult(title: title, publisher: publisher, entries: entries, warnings: warnings,
      rung: rung, modelCalls: modelCalls, inputTokens: inputTokens, outputTokens: outputTokens,
      droppedNamelessCount: droppedNamelessCount, repeatedRanks: repeatedRanks,
      skippedRanks: skippedRanks, complete: complete, ratingsFromText: ratingsFromText)
  }

  static func paragraphs(_ document: PageDocument) -> [String] {
    let pageText = document.rawValue
    let content = ["main", "body"].lazy.compactMap { tag -> String? in
      guard let regex = try? NSRegularExpression(pattern: "(?is)<\(tag)\\b[^>]*>(.*?)</\(tag)\\s*>"),
        let match = regex.firstMatch(in: pageText, range: NSRange(pageText.startIndex..., in: pageText)),
        let range = Range(match.range(at: 1), in: pageText) else { return nil }
      return String(pageText[range])
    }.first ?? pageText
    let withImages = Self.replacingImages(in: content)
    let text = withImages
      .replacingOccurrences(of: "(?i)</(div|article|section|li|p|h[1-6]|tr)\\s*>", with: "\n", options: .regularExpression)
      .replacingOccurrences(of: "(?i)<(br|/p|/li|/h[1-6]|/tr|/section|/article)[^>]*>", with: "\n", options: .regularExpression)
      .replacingOccurrences(of: "(?is)<(script|style|noscript)\\b[^>]*>.*?</\\1\\s*>", with: " ", options: .regularExpression)
      .replacingOccurrences(of: "(?s)<[^>]+>", with: " ", options: .regularExpression)
    return text.components(separatedBy: .newlines).map {
      ExtractionEngine.decodeEntities($0)
        .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }.filter { !$0.isEmpty }
  }

  private static func replacingImages(in html: String) -> String {
    guard let regex = try? NSRegularExpression(pattern: #"(?is)<img\b[^>]*>"#) else { return html }
    var result = html
    for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)).reversed() {
      guard let range = Range(match.range, in: html) else { continue }
      let tag = String(html[range])
      let source = attribute("src", in: tag).map(ExtractionEngine.decodeEntities) ?? ""
      let alt = attribute("alt", in: tag).map(ExtractionEngine.decodeEntities) ?? ""
      result.replaceSubrange(range, with: " Image URL: \(source) Alt: \(alt) ")
    }
    return result
  }

  private static func attribute(_ name: String, in tag: String) -> String? {
    let pattern = #"(?i)\b\#(name)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
      let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)) else { return nil }
    for index in 1...3 {
      if let range = Range(match.range(at: index), in: tag) { return String(tag[range]) }
    }
    return nil
  }

  private static func metadata(in document: PageDocument) -> (title: String?, publisher: String?) {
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

  private static func itemList(in document: PageDocument) -> (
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

  private static func modelSchema() -> JSONValue {
    ["type": "object", "properties": ["entries": ["type": "array", "items": [
      "type": "object", "properties": [
        "rank": ["type": ["integer", "null"]], "name": ["type": "string"],
        "rating": ["type": "string"], "details": ["type": "string"], "blurb": ["type": "string"],
        "area": ["type": "string"], "address": ["type": "string"], "imageURL": ["type": "string"]
      ], "required": ["rank", "name", "rating", "details", "blurb", "area", "address", "imageURL"], "additionalProperties": .bool(false)
    ]]], "required": ["entries"], "additionalProperties": .bool(false)]
  }

  static func modelRows(_ text: String) -> [[String: Any]]? {
    let value = text.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) }
    if let rows = (value as? [String: Any])?["entries"] as? [[String: Any]] { return rows }
    guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start <= end,
      let data = String(text[start...end]).data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    return object["entries"] as? [[String: Any]]
  }

  static func string(_ value: Any?) -> String? {
    guard let text = value as? String else { return nil }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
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
