import Dependencies
import DependenciesTestSupport
import Foundation
import LLMClientKit
import Testing
@testable import BrightLightsExtraction

@Suite struct ListTextAndGapsTests {
  private let url = URL(string: "https://example.com/list")!

  @Test func structuredCommentary() async throws {
    let first = "The cafe’s counter is bright."
    let second = "Order the bread — it is baked daily."
    let third = "The back room stays quiet."
    let blurb = [first, second, third].joined(separator: "\n\n")
    for description in ["", String(first.prefix(20))] {
      let html = """
        <main><h2>Sample Cafe</h2><p>\(first)</p><p>\(second)</p><p>\(third)</p></main>
        <script type="application/ld+json">{"@type":"ItemList","itemListElement":[
        {"position":1,"item":{"name":"Sample Cafe","description":"\(description)","aggregateRating":{"ratingValue":8}}}]}</script>
        """
      let data = try JSONSerialization.data(withJSONObject: ["entries": [
        ["rank": 1, "name": "Sample Cafe", "rating": "8", "blurb": blurb]
      ]])
      let response = String(decoding: data, as: UTF8.self)
      let result = try await withDependencies {
        $0.modelClient = StubModelClient { _ in ModelResponse(text: response) }
      } operation: {
        try await ListExtraction().extract(.html(html), pageURL: url)
      }
      #expect(result.entries.first?.blurb == blurb)
      #expect(result.entries.first?.rating == "8")
      #expect(result.modelCalls == 1)
      #expect(result.warnings.isEmpty)
    }
  }

  @Test func checksParagraphsAndNormalizesPunctuation() {
    let row = ListTextRating(rank: 1, name: "Cafe", rating: "", blurb:
      "The cafe's counter - bright.\n\nInvented paragraph.\n\nA   quiet room.")
    let checked = ListRatingsTextExtractor.checked([row], pageText: "The cafe’s counter — bright. A quiet room.")
    #expect(checked.total == 3)
    #expect(checked.dropped == 1)
    #expect(checked.rows.first?.blurb == "The cafe's counter - bright.\n\nA   quiet room.")
  }

  @Test func longStructuredBlurbsSkipTextRead() async throws {
    let description = String(repeating: "A published sentence. ", count: 20)
    let html = """
      <script type="application/ld+json">{"@type":"ItemList","itemListElement":[
      {"position":1,"item":{"name":"Sample Cafe","description":"\(description)","aggregateRating":{"ratingValue":8}}}]}</script>
      """
    let result = try await withDependencies {
      $0.modelClient = StubModelClient { _ in
        Issue.record("Unexpected model call")
        return ModelResponse(text: #"{"entries":[]}"#)
      }
    } operation: {
      try await ListExtraction().extract(.html(html), pageURL: url)
    }
    #expect(result.modelCalls == 0)
    #expect(result.entries.first?.blurb == description.trimmingCharacters(in: .whitespaces))
  }

  @Test func rereadsMissingRanksOnce() async throws {
    for recover in [true, false] {
      let result = try await withDependencies {
        $0.modelClient = StubModelClient { request in
          let prompt = request.messages.first?.text ?? ""
          if prompt.contains("Extract the entries ranked 3 to 4.") {
            return ModelResponse(text: recover
              ? #"{"entries":[{"rank":3,"name":"Cafe 3"},{"rank":4,"name":"Cafe 4"}]}"#
              : #"{"entries":[{"rank":3,"name":"Cafe 3"}]}"#)
          }
          return ModelResponse(text: #"{"entries":[{"rank":1,"name":"Cafe 1"},{"rank":2,"name":"Cafe 2"},{"rank":5,"name":"Cafe 5"}]}"#)
        }
      } operation: {
        try await ListExtraction().extract(.html("<main><p>1 Cafe 1</p><p>2 Cafe 2</p><p>3 Cafe 3</p><p>4 Cafe 4</p><p>5 Cafe 5</p></main>"), pageURL: url)
      }
      #expect(result.modelCalls == 2)
      #expect(result.entries.compactMap(\.rank) == (recover ? [1, 2, 3, 4, 5] : [1, 2, 3, 5]))
      #expect(result.skippedRanks == (recover ? [] : [4]))
      #expect(result.warnings.contains("Ranks 4 are missing (1 of 5).") == !recover)
    }
  }

  @Test func warnsWhenTooMuchTextIsUnmatched() async throws {
    let html = """
      <main><p>Sample Cafe</p><p>Real paragraph.</p></main>
      <script type="application/ld+json">{"@type":"ItemList","itemListElement":[{"position":1,"item":{"name":"Sample Cafe"}}]}</script>
      """
    let response = #"{"entries":[{"rank":1,"name":"Sample Cafe","rating":"","blurb":"Real paragraph.\n\nInvented paragraph."}]}"#
    let result = try await withDependencies {
      $0.modelClient = StubModelClient { _ in ModelResponse(text: response) }
    } operation: {
      try await ListExtraction().extract(.html(html), pageURL: url)
    }
    #expect(result.entries.first?.blurb == "Real paragraph.")
    #expect(result.warnings.contains("Some list text didn't match the page and was left out."))
  }
}
