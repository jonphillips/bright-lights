import BrightLightsPlaces
import Dependencies
import Foundation
import LLMClientKit
import MapPlacesKit
import Testing
@testable import BrightLightsExtraction

@Suite struct ListExtractionTests {
  @Test("ItemList keeps printed entries, ranks, publisher and image URLs")
  func itemList() async throws {
    let html = #"<html><script type="application/ld+json">{"@type":"ItemList","name":"Invented Places","publisher":{"@type":"Organization","name":"Example Press"},"itemListElement":[{"@type":"ListItem","position":1,"item":{"@type":"Restaurant","name":"The Sample Cafe","description":"An invented neighborhood cafe.","image":"https://example.com/cafe.jpg"}},{"@type":"ListItem","item":{"name":"Corner Noodles"}},{"@type":"ListItem","position":3}]}</script></html>"#
    let result = try await ListExtraction().extract(.html(html), pageURL: URL(string: "https://example.com/list")!)
    #expect(result.rung == .itemList)
    #expect(result.title == "Invented Places")
    #expect(result.publisher == "Example Press")
    #expect(result.entries.map(\.name) == ["The Sample Cafe", "Corner Noodles"])
    #expect(result.entries.map(\.rank) == [1, nil])
    #expect(result.entries[0].imageURL == "https://example.com/cafe.jpg")
    #expect(result.entries[0].blurb == "An invented neighborhood cafe.")
    #expect(result.warnings.contains("Dropped 1 ItemList entries with no name."))
    #expect(result.modelCalls == 0)
  }

  @Test("model chunks keep order, merge boundary duplicates, count missing names and report ranks")
  func modelChunks() async throws {
    let html = "<main>" + (1...60).map { rank in
      "<p>\(rank) · Invented Restaurant \(rank) · Queens · $$ · A made-up detail. \(String(repeating: "x", count: 850))</p>"
    }.joined() + "</main>"
    let calls = ListModelCallCounter()
    let result = try await withDependencies {
      $0.modelClient = StubModelClient { _ in
        let index = await calls.next()
        let rows: [[String: Any]]
        switch index {
        case 0: rows = (1...20).map(Self.row)
        case 1:
          rows = [Self.row(20)] + (21...40).map(Self.row) + [
            ["rank": 21, "name": "Another Invented 21", "details": "", "blurb": "", "area": "", "imageURL": ""],
            ["rank": 22, "details": "", "blurb": "", "area": "", "imageURL": ""]
          ]
        default: rows = (41...60).map(Self.row)
        }
        let data = try JSONSerialization.data(withJSONObject: ["entries": rows])
        return ModelResponse(text: String(decoding: data, as: UTF8.self),
          usage: ModelUsage(inputTokens: 10, outputTokens: 20))
      }
    } operation: {
      try await ListExtraction().extract(.html(html), pageURL: URL(string: "https://example.com/list")!)
    }
    #expect(await calls.count == 3)
    #expect(result.modelCalls == 3)
    #expect(result.entries.count == 61)
    #expect(result.entries.first?.rank == 1)
    #expect(result.entries.last?.rank == 60)
    #expect(result.entries.contains { $0.name == "Another Invented 21" })
    #expect(result.inputTokens == 30)
    #expect(result.outputTokens == 60)
    #expect(result.warnings.contains { $0.contains("no name") })
    #expect(result.warnings.contains("Some ranks repeat."))
    #expect(result.rung == .model)
  }

  @Test("chunking respects paragraph boundaries when a paragraph fits")
  func chunks() {
    let chunks = ListExtraction.chunks(["first paragraph", "second paragraph", "third paragraph"], limit: 25)
    #expect(chunks == ["first paragraph", "second paragraph", "third paragraph"])
    #expect(ListExtraction.chunks(["short", "still short"], limit: 20) == ["short\n\nstill short"])
  }

  private static func row(_ rank: Int) -> [String: Any] {
    ["rank": rank, "name": "Invented Restaurant \(rank)", "details": "Queens · $$",
      "blurb": "A fictional place.", "area": "Queens", "imageURL": ""]
  }
}

private actor ListModelCallCounter {
  private(set) var count = 0
  func next() -> Int { defer { count += 1 }; return count }
}
