import Dependencies
import Foundation
import LLMClientKit

struct ListTextRating: Sendable {
  var rank: Int?
  var name: String
  var rating: String
}

struct ListRatingsTextResult: Sendable {
  var rows: [ListTextRating]
  var inputTokens: Int
  var outputTokens: Int
  var complete: Bool
}

/// Reads only printed ratings when structured list entries lack them.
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
            "type": "object", "properties": ["rank": ["type": ["integer", "null"]], "name": ["type": "string"], "rating": ["type": "string"]],
            "required": ["rank", "name", "rating"], "additionalProperties": .bool(false)
          ]]], "required": ["entries"], "additionalProperties": .bool(false)]
          let request = ModelRequest(tier: .frontierPreferred,
            system: "Read a published place list. Extract every entry with a printed rating from the supplied page text. Rating is the entry's own printed score or rating, exactly as printed (for example 8.4, ★★, 4.5/5), never its rank or price. A score can be printed just before or just after the name it belongs to. Entries with no printed rating are left out. Return each entry's explicit integer rank when shown, its printed name, and rating. Do not invent or infer ratings. Return only JSON matching the schema.",
            prompt: "Page: \(pageURL.absoluteString)\nChunk \(index + 1) of \(chunks.count):\n\(chunks[index])",
            maxTokens: Self.replyTokenLimit, responseFormat: .jsonSchema(name: "place_list_ratings", schema: schema))
          guard let response = try? await modelClient.complete(request) else { return nil }
          let rows = Self.modelRows(response.text)
          let parsed = (rows ?? []).compactMap { row -> ListTextRating? in
            guard let name = Self.string(row["name"]), let rating = Self.string(row["rating"]) else { return nil }
            return ListTextRating(rank: row["rank"] as? Int, name: name, rating: rating)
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

  static func merge(_ ratings: [ListTextRating], into entries: [ExtractedListEntry]) -> [ExtractedListEntry] {
    var ratingTargets = Array<Int?>(repeating: nil, count: ratings.count)
    var entryClaims = Array(repeating: 0, count: entries.count)
    for (ratingIndex, rating) in ratings.enumerated() {
      let rankMatches = rating.rank.map { rank in entries.indices.filter { entries[$0].rank == rank } } ?? []
      let candidates = rankMatches.isEmpty ? entries.indices.filter { normalized(entries[$0].name) == normalized(rating.name) } : rankMatches
      guard candidates.count == 1 else { continue }
      ratingTargets[ratingIndex] = candidates[0]
      entryClaims[candidates[0]] += 1
    }
    var result = entries
    for index in ratings.indices {
      guard let target = ratingTargets[index], entryClaims[target] == 1 else { continue }
      result[target].rating = ratings[index].rating
    }
    return result
  }

  private static func normalized(_ name: String) -> String {
    let decoded = ExtractionEngine.decodeEntities(name)
      .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    return decoded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0) }
      .map(String.init).joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  private static func modelRows(_ text: String) -> [[String: Any]]? {
    let value = text.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) }
    if let rows = (value as? [String: Any])?["entries"] as? [[String: Any]] { return rows }
    guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start <= end,
      let data = String(text[start...end]).data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    return object["entries"] as? [[String: Any]]
  }

  private static func string(_ value: Any?) -> String? {
    guard let text = value as? String else { return nil }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
