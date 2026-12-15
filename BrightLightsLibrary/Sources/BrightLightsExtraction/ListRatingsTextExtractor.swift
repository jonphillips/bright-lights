import Dependencies
import Foundation
import LLMClientKit

struct ListTextRating: Sendable {
  var rank: Int?
  var name: String
  var rating: String
  var blurb: String? = nil
}

struct ListRatingsTextResult: Sendable {
  var rows: [ListTextRating]
  var inputTokens: Int
  var outputTokens: Int
  var complete: Bool
}

/// Reads printed ratings and commentary alongside structured list entries.
struct ListRatingsTextExtractor: Sendable {
  private struct ChunkResult: Sendable {
    var index: Int
    var rows: [ListTextRating]
    var inputTokens: Int
    var outputTokens: Int
    var complete: Bool
  }

  private static let replyTokenLimit = 16_000
  @Dependency(\.modelClient) private var modelClient

  func extract(_ chunks: [String], pageURL: URL,
    progress: (@Sendable (Int, Int) async -> Void)?
  ) async -> ListRatingsTextResult {
    let results = await withTaskGroup(of: ChunkResult?.self) { group in
      func add(_ index: Int) {
        group.addTask {
          let schema: JSONValue = ["type": "object", "properties": ["entries": ["type": "array", "items": [
            "type": "object", "properties": ["rank": ["type": ["integer", "null"]], "name": ["type": "string"], "rating": ["type": "string"], "blurb": ["type": "string"]],
            "required": ["rank", "name", "rating", "blurb"], "additionalProperties": .bool(false)
          ]]], "required": ["entries"], "additionalProperties": .bool(false)]
          let request = ModelRequest(tier: .frontierPreferred,
            system: "Read a published place list. Return each entry's printed name and explicit integer rank when shown. Rating is the entry's own printed score exactly as printed, never rank or price. A score can appear before or after the name. Repeated star images are ratings, one ★ per star. Green or sustainability stars, bookmarks and hearts are not ratings. Leave rating empty when absent. Preserve every paragraph of the entry's own printed commentary verbatim and in order, joining paragraphs with a blank line. Do not summarize, reword or omit any of it. Keep addresses and other details out of the commentary. Leave blurb empty when absent. Return only JSON matching the schema.",
            prompt: "Page: \(pageURL.absoluteString)\nChunk \(index + 1) of \(chunks.count):\n\(chunks[index])",
            maxTokens: Self.replyTokenLimit, responseFormat: .jsonSchema(name: "place_list_ratings", schema: schema))
          guard let response = try? await modelClient.complete(request) else { return nil }
          let rows = ListExtraction.modelRows(response.text)
          let parsed = (rows ?? []).compactMap { row -> ListTextRating? in
            guard let name = ListExtraction.string(row["name"]) else { return nil }
            return ListTextRating(rank: row["rank"] as? Int, name: name, rating: ListExtraction.string(row["rating"]) ?? "",
              blurb: ListExtraction.string(row["blurb"]))
          }
          return ChunkResult(index: index, rows: parsed,
            inputTokens: response.usage?.inputTokens ?? 0, outputTokens: response.usage?.outputTokens ?? 0,
            complete: rows != nil && response.stopReason != "max_tokens" && response.stopReason != "max_output_tokens")
        }
      }
      var next = 0
      var completed = 0
      while next < min(4, chunks.count) { add(next); next += 1 }
      var values: [ChunkResult] = []
      while let value = await group.next() {
        completed += 1
        if let value { values.append(value) }
        await progress?(completed, chunks.count)
        if next < chunks.count { add(next); next += 1 }
      }
      return values.sorted { $0.index < $1.index }
    }
    return ListRatingsTextResult(rows: results.flatMap(\.rows),
      inputTokens: results.reduce(0) { $0 + $1.inputTokens }, outputTokens: results.reduce(0) { $0 + $1.outputTokens },
      complete: results.count == chunks.count && results.allSatisfy(\.complete))
  }

  static func checked(_ rows: [ListTextRating], pageText: String) -> (rows: [ListTextRating], dropped: Int, total: Int) {
    let page = normalizedText(pageText)
    var dropped = 0
    var total = 0
    let checked = rows.map { row in
      var row = row
      let paragraphs = (row.blurb ?? "").components(separatedBy: "\n\n")
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
      let kept = paragraphs.filter { paragraph in
        let text = normalizedText(paragraph)
        return !text.isEmpty && page.contains(text)
      }
      total += paragraphs.count
      dropped += paragraphs.count - kept.count
      row.blurb = kept.isEmpty ? nil : kept.joined(separator: "\n\n")
      return row
    }
    return (checked, dropped, total)
  }

  private static func normalizedText(_ text: String) -> String {
    let replacements = ["‘": "'", "’": "'", "“": "\"", "”": "\"", "–": "-", "—": "-", "−": "-"]
    return replacements.reduce(text) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  static func merge(_ ratings: [ListTextRating], into entries: [ExtractedListEntry]) -> [ExtractedListEntry] {
    // Overlapping chunks read an entry twice; the same rating twice isn't a conflict, two different ones are.
    var claims = Array(repeating: Set<String>(), count: entries.count)
    var blurbs = Array(repeating: [String](), count: entries.count)
    for rating in ratings {
      let name = PlaceNameNormalization.normalized(ExtractionEngine.decodeEntities(rating.name))
      let nameMatches = entries.indices.filter {
        PlaceNameNormalization.normalized(ExtractionEngine.decodeEntities(entries[$0].name)) == name
      }
      let rankMatches = rating.rank.map { rank in nameMatches.filter { entries[$0].rank == rank } } ?? []
      let candidates = rankMatches.isEmpty ? nameMatches : rankMatches
      guard candidates.count == 1 else { continue }
      let index = candidates[0]
      if !rating.rating.isEmpty { claims[index].insert(rating.rating) }
      if let blurb = rating.blurb, !blurbs[index].contains(blurb) { blurbs[index].append(blurb) }
    }
    var result = entries
    for index in entries.indices {
      if claims[index].count == 1, result[index].rating == nil { result[index].rating = claims[index].first }
      if let blurb = blurbs[index].max(by: { $0.count < $1.count }) { result[index].blurb = blurb }
    }
    return result
  }

}
