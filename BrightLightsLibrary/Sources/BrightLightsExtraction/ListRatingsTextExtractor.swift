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
            system: "Read a published place list. Extract every entry with a printed rating from the supplied page text. Rating is the entry's own printed score or rating, exactly as printed (for example 8.4, ★★, 4.5/5), never its rank or price. A score can be printed just before or just after the name it belongs to. Entries with no printed rating are left out. Return each entry's explicit integer rank when shown, its printed name, and rating. A rating can be printed as repeated icon images, shown as an Image with a Name and a Count. When the name is a star, the rating is that many ★ characters, ★ for one image. An icon that isn't a score isn't a rating. That includes a green or sustainability star, a bookmark and a heart. Do not invent or infer ratings. Return only JSON matching the schema.",
            prompt: "Page: \(pageURL.absoluteString)\nChunk \(index + 1) of \(chunks.count):\n\(chunks[index])",
            maxTokens: Self.replyTokenLimit, responseFormat: .jsonSchema(name: "place_list_ratings", schema: schema))
          guard let response = try? await modelClient.complete(request) else { return nil }
          let rows = ListExtraction.modelRows(response.text)
          let parsed = (rows ?? []).compactMap { row -> ListTextRating? in
            guard let name = ListExtraction.string(row["name"]), let rating = ListExtraction.string(row["rating"]) else { return nil }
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
    // Overlapping chunks read an entry twice; the same rating twice isn't a conflict, two different ones are.
    var claims = Array(repeating: Set<String>(), count: entries.count)
    for rating in ratings {
      let rankMatches = rating.rank.map { rank in entries.indices.filter { entries[$0].rank == rank } } ?? []
      let candidates = rankMatches.isEmpty ? entries.indices.filter { normalized(entries[$0].name) == normalized(rating.name) } : rankMatches
      guard candidates.count == 1 else { continue }
      claims[candidates[0]].insert(rating.rating)
    }
    var result = entries
    for index in entries.indices where claims[index].count == 1 {
      result[index].rating = claims[index].first
    }
    return result
  }

  private static func normalized(_ name: String) -> String {
    let decoded = ExtractionEngine.decodeEntities(name)
      .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    return decoded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0) }
      .map(String.init).joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}
