import Dependencies
import Foundation
import LLMClientKit
import os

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
    var modelCalls: Int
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
  private static let chunkCharacterLimit = 12_000
  private static let structuredChunkLimit = 25_000
  private static let logger = Logger(subsystem: "com.jonphillips.BrightLights", category: "ListExtraction")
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
      if entries.allSatisfy({ $0.rating == nil }) || entries.contains(where: { ($0.blurb?.count ?? 0) < 300 }) {
        let paragraphs = Self.paragraphs(document)
        let chunks = Self.overlappingChunks(Self.chunks(paragraphs, limit: Self.structuredChunkLimit), overlapLimit: 3_000)
        modelCalls = chunks.count
        let read = await ListRatingsTextExtractor().extract(chunks, pageURL: pageURL, progress: progress)
        inputTokens = read.inputTokens
        outputTokens = read.outputTokens
        let checked = ListRatingsTextExtractor.checked(read.rows, pageText: paragraphs.joined(separator: " "))
        let hadRatings = entries.contains { $0.rating != nil }
        entries = ListRatingsTextExtractor.merge(checked.rows, into: entries)
        ratingsFromText = entries.contains { $0.rating != nil } && !hadRatings
        if checked.total > 0 && checked.dropped * 10 > checked.total {
          warnings.append("Some list text didn't match the page and was left out.")
        }
        // A page that prints no ratings is not a failure; a failed read, or ratings that fit no entry, is.
        // When the page's data already rated every entry, a failed read only cost commentary.
        if !read.complete && hadRatings {
          warnings.append("Some list text couldn't be read from the page.")
        } else if !read.complete || (read.rows.contains(where: { !$0.rating.isEmpty }) && !entries.contains(where: { $0.rating != nil })) {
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
    var extraction = try await extractChunks(chunks, pageURL: pageURL, progress: progress)
    let checked = ListRatingsTextExtractor.checked(extraction.entries.map {
      ListTextRating(rank: $0.rank, name: $0.name, rating: $0.rating ?? "", blurb: $0.blurb)
    }, pageText: paragraphs.joined(separator: " "))
    for index in extraction.entries.indices { extraction.entries[index].blurb = checked.rows[index].blurb }
    if checked.total > 0 && checked.dropped * 10 > checked.total {
      extraction.warnings.append("Some list text didn't match the page and was left out.")
    }
    return Self.result(entries: extraction.entries, title: metadata.title, publisher: metadata.publisher,
      rung: .model, warnings: extraction.warnings, modelCalls: extraction.modelCalls,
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
    // Each chunk bordering a gap is re-read once, naming every gap it borders (28 to 73, not one call per hole).
    let gaps = Self.rankGaps(entries)
    var spans: [Int: ClosedRange<Int>] = [:]
    for gap in gaps {
      let before = chunkResults.last(where: { $0.entries.contains { $0.rank == gap.lowerBound - 1 } })?.index ?? 0
      let after = chunkResults.first(where: { $0.entries.contains { $0.rank == gap.upperBound + 1 } })?.index ?? (chunks.count - 1)
      for index in min(before, after)...max(before, after) {
        spans[index] = spans[index].map { min($0.lowerBound, gap.lowerBound)...max($0.upperBound, gap.upperBound) } ?? gap
      }
    }
    let missing = Set(gaps.flatMap { Array($0) })
    var known = Set(entries.compactMap(\.rank))
    for (offset, (index, span)) in spans.sorted(by: { $0.key < $1.key }).enumerated() {
      let reread = try? await extractChunk(index, chunk: chunks[index], count: chunks.count, pageURL: pageURL, gap: span)
      await progress?(chunks.count + offset + 1, chunks.count + spans.count)
      guard let reread else { complete = false; continue }
      inputTokens += reread.inputTokens
      outputTokens += reread.outputTokens
      complete = complete && reread.complete
      droppedNamelessCount += reread.dropped
      if let warning = reread.warning { warnings.append(warning) }
      for entry in reread.entries {
        if let rank = entry.rank, missing.contains(rank), known.insert(rank).inserted { entries.append(entry) }
      }
    }
    if !gaps.isEmpty { entries.sort { ($0.rank ?? Int.max) < ($1.rank ?? Int.max) } }
    return ModelExtraction(entries: entries, warnings: warnings, inputTokens: inputTokens,
      outputTokens: outputTokens, droppedNamelessCount: droppedNamelessCount, complete: complete, modelCalls: chunks.count + spans.count)
  }

  private func extractChunk(_ index: Int, chunk: String, count: Int, pageURL: URL, gap: ClosedRange<Int>? = nil) async throws -> ChunkResult {
    let request = ModelRequest(
      tier: .frontierPreferred,
      system: "Read a published ranked or unranked place list. Extract only entries explicitly present in the supplied page text. Preserve each printed name and the exact one-line details, joining printed detail cells with ' · '. Rating is the entry's own printed score or rating, exactly as printed (for example 8.4, ★★, 4.5/5), never its rank or price. Keep it out of details. A rating can be printed as repeated icon images, shown as an Image with a Name and a Count. When the name is a star, the rating is that many ★ characters, ★ for one image. An icon that isn't a score isn't a rating. That includes a green or sustainability star, a bookmark and a heart. Preserve every paragraph of an entry's printed commentary verbatim and in order, joining paragraphs with a blank line; do not summarize, reword, or omit any of it. Keep street address separate from website URLs and out of the blurb. Rank is an integer only when explicitly shown. Area is a neighborhood or borough stated in the details, for matching only. imageURL is the entry's image URL when present in page links; otherwise empty. Do not invent, merge, or deduplicate entries. Return only JSON matching the schema.",
      prompt: "Page: \(pageURL.absoluteString)\nChunk \(index + 1) of \(count):\n\(gap.map { "Extract the entries ranked \($0.lowerBound) to \($0.upperBound).\n" } ?? "")\(chunk)",
      maxTokens: Self.replyTokenLimit,
      responseFormat: .jsonSchema(name: "place_list_entries", schema: Self.modelSchema())
    )
    let response = try await modelClient.complete(request)
    let input = response.usage?.inputTokens ?? 0
    let output = response.usage?.outputTokens ?? 0
    let complete = response.stopReason != "max_tokens" && response.stopReason != "max_output_tokens"
    let returnedRows = Self.modelRows(response.text)
    let ranks = (returnedRows ?? []).compactMap { $0["rank"] as? Int }
    let rankText = ListExtractionResult.rankDescription(ranks)
    Self.logger.info("chunk=\(index + 1) reread=\(gap != nil) characters=\(chunk.count) entries=\(returnedRows?.count ?? 0) ranks=\(rankText, privacy: .public) stop=\(response.stopReason ?? "none", privacy: .public) input=\(input) output=\(output)")
    guard let rows = returnedRows else {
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

  private static func rankGaps(_ entries: [ExtractedListEntry]) -> [ClosedRange<Int>] {
    let ranks = Set(entries.compactMap(\.rank)).filter { $0 > 0 }.sorted()
    return zip(ranks, ranks.dropFirst()).compactMap { current, next in
      current + 1 < next ? (current + 1)...(next - 1) : nil
    }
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
    let skippedRanks = rankGaps(entries).flatMap { Array($0) }
    if !repeatedRanks.isEmpty { warnings.append("Some ranks repeat.") }
    var result = ListExtractionResult(title: title, publisher: publisher, entries: entries, warnings: warnings,
      rung: rung, modelCalls: modelCalls, inputTokens: inputTokens, outputTokens: outputTokens,
      droppedNamelessCount: droppedNamelessCount, repeatedRanks: repeatedRanks,
      skippedRanks: skippedRanks, complete: complete, ratingsFromText: ratingsFromText)
    if let missing = result.missingRanksWarning { result.warnings.append(missing) }
    return result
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

}
