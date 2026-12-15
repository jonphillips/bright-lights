import BrightLightsPlaces
import CustomDump
import Dependencies
import DependenciesTestSupport
import Foundation
import LLMClientKit
import MapPlacesKit
import Testing
@testable import BrightLightsExtraction

@Suite struct ListExtractionTests {
  @Test("ItemList keeps printed entries, ranks, publisher and image URLs")
  func itemList() async throws {
    let html = #"<html><head><meta property="og:site_name" content="Example Gazette"></head><h1><span>The </span><span>1</span><span>00</span> Best Restaurants<br>in New York City 2026</h1><script type="application/ld+json">{"@type":"ItemList","name":"Invented Places","publisher":{"@type":"Organization","name":"Example Press"},"itemListElement":[{"@type":"ListItem","position":1,"item":{"@type":"Restaurant","name":"The Sample Cafe","description":"An invented neighborhood cafe.","image":"https://example.com/cafe.jpg","aggregateRating":{"ratingValue":8.3}}},{"@type":"ListItem","position":2,"item":{"name":"Corner Noodles"}},{"@type":"ListItem","position":4,"item":{"name":"Sample Ramen"}},{"@type":"ListItem","position":4,"item":{"name":"Sample Tacos"}},{"@type":"ListItem","position":6,"item":{"name":"Sample Bakery"}},{"@type":"ListItem","position":7}]}</script></html>"#
    let result = try await Self.extractWithoutTextRead(html)
    #expect(result.rung == .itemList)
    #expect(result.title == "The 100 Best Restaurants in New York City 2026")
    #expect(result.publisher == "Example Gazette")
    expectNoDifference(result.entries.map(\.name), ["The Sample Cafe", "Corner Noodles", "Sample Ramen", "Sample Tacos", "Sample Bakery"])
    expectNoDifference(result.entries.map(\.rank), [1, 2, 4, 4, 6])
    #expect(result.entries[0].imageURL == "https://example.com/cafe.jpg")
    #expect(result.entries[0].blurb == "An invented neighborhood cafe.")
    #expect(result.droppedNamelessCount == 1)
    expectNoDifference(result.repeatedRanks, [4])
    expectNoDifference(result.skippedRanks, [3, 5])
    #expect(result.modelCalls == 1)
  }

  @Test("ItemList publisher is used when Open Graph publisher is absent")
  func itemListPublisherFallback() async throws {
    let html = #"<script type="application/ld+json">{"@type":"ItemList","publisher":{"@type":"Organization","name":"Example Press"},"itemListElement":[{"@type":"ListItem","position":1,"item":{"name":"Sample Cafe"}}]}</script>"#
    let result = try await Self.extractWithoutTextRead(html)
    #expect(result.publisher == "Example Press")
  }

  @Test("ItemList reads aggregate and review ratings as printed text")
  func itemListRatings() async throws {
    let html = #"<script type="application/ld+json">{"@type":"ItemList","itemListElement":[{"item":{"name":"Aggregate Cafe","aggregateRating":{"ratingValue":8.4,"bestRating":10}}},{"item":{"name":"Reviewed Bistro","review":[{"reviewRating":{"ratingValue":3,"bestRating":4}}]}},{"item":{"name":"Numeric Cafe","aggregateRating":{"ratingValue":4}}},{"item":{"name":"Unrated Diner"}}]}</script>"#
    let result = try await Self.extractWithoutTextRead(html)
    expectNoDifference(result.entries.map(\.rating), ["8.4", "3/4", "4", nil])
    #expect(result.modelCalls == 0)
  }

  @Test("rating names normalize entities, case, diacritics, punctuation, and whitespace")
  func ratingNameNormalization() {
    let entries = [ExtractedListEntry(name: "Fish &amp; Lobster Co."), ExtractedListEntry(name: "Café Ño")]
    let merged = ListRatingsTextExtractor.merge([
      ListTextRating(rank: nil, name: "Fish & Lobster Co", rating: "8.3"),
      ListTextRating(rank: nil, name: "Cafe No", rating: "★★")
    ], into: entries)
    expectNoDifference(merged.map(\.rating), ["8.3", "★★"])
  }

  @Test("an entry read twice in overlapping chunks keeps its rating unless the two readings differ")
  func ratingMergeOverlap() {
    let entries = [ExtractedListEntry(rank: 1, name: "Sample Cafe"), ExtractedListEntry(rank: 2, name: "Sample Bar")]
    let merged = ListRatingsTextExtractor.merge([
      ListTextRating(rank: 1, name: "Sample Cafe", rating: "8.3"),
      ListTextRating(rank: 1, name: "Sample Cafe", rating: "8.3"),
      ListTextRating(rank: 2, name: "Sample Bar", rating: "7.1"),
      ListTextRating(rank: nil, name: "Sample Bar", rating: "7.4")
    ], into: entries)
    expectNoDifference(merged.map(\.rating), ["8.3", nil])
  }

  @Test("a page that prints no ratings stays unrated without a warning")
  func itemListWithoutPrintedRatings() async throws {
    let html = #"<main><p>Sample Cafe</p></main><script type="application/ld+json">{"@type":"ItemList","itemListElement":[{"position":1,"item":{"name":"Sample Cafe"}}]}</script>"#
    let result = try await withDependencies {
      $0.modelClient = StubModelClient { _ in ModelResponse(text: #"{"entries":[]}"#) }
    } operation: {
      try await ListExtraction().extract(.html(html), pageURL: URL(string: "https://example.com/list")!)
    }
    #expect(result.modelCalls == 1)
    #expect(!result.ratingsFromText)
    #expect(result.entries.allSatisfy { $0.rating == nil })
    #expect(result.warnings.isEmpty)
  }

  @Test("ItemList decodes text and keeps addresses and valid coordinates")
  func itemListEntitiesAddressAndCoordinates() async throws {
    let html = #"<script type="application/ld+json">{"@type":"ItemList","name":"Fish &amp; Chips","publisher":{"name":"Joe&#39;s Press"},"itemListElement":[{"position":1,"item":{"name":"Fish &amp; Lobster Co.","description":"Joe&#39;s &rsquo;special&rsquo;","image":"https://example.com/fish&amp;chips.jpg","address":{"@type":"PostalAddress","streetAddress":"12 Main St","addressLocality":"Brooklyn","addressRegion":"NY","postalCode":"11211"},"geo":{"latitude":"40.71","longitude":-73.95},"aggregateRating":{"ratingValue":8.2}}},{"position":2,"item":{"name":"String Address","address":"5 Example Ave","geo":{"latitude":0,"longitude":0},"aggregateRating":{"ratingValue":4}}}]}</script>"#
    let result = try await Self.extractWithoutTextRead(html)
    #expect(result.title == "Fish & Chips")
    #expect(result.publisher == "Joe's Press")
    #expect(result.entries[0].name == "Fish & Lobster Co.")
    #expect(result.entries[0].blurb == "Joe's ’special’")
    #expect(result.entries[0].imageURL == "https://example.com/fish&chips.jpg")
    #expect(result.entries[0].address == "12 Main St, Brooklyn, NY 11211")
    #expect(result.entries[0].latitude == 40.71)
    #expect(result.entries[0].longitude == -73.95)
    #expect(result.entries[1].address == "5 Example Ave")
    #expect(result.entries[1].latitude == nil)
    #expect(result.entries[1].longitude == nil)
  }

  @Test("unrated ItemList entries receive text ratings by rank and normalized name")
  func itemListRatingsFromText() async throws {
    let html = #"<main><p>8.3 · Fish &amp; Lobster Co.</p><p>Café Ño · ★★</p><p>Unrated Diner</p></main><script type="application/ld+json">{"@type":"ItemList","itemListElement":[{"position":1,"item":{"name":"Fish &amp; Lobster Co."}},{"position":2,"item":{"name":"Café Ño"}},{"position":3,"item":{"name":"Unrated Diner"}}]}</script>"#
    let requests = ListModelCallCounter()
    let result = try await withDependencies {
      $0.modelClient = StubModelClient { request in
        _ = await requests.next()
        let rows: [[String: Any]] = [
          ["rank": 1, "name": "Fish & Lobster Co", "rating": "8.3"],
          ["rank": NSNull(), "name": "Cafe No", "rating": "★★"]
        ]
        let data = try JSONSerialization.data(withJSONObject: ["entries": rows])
        return ModelResponse(text: String(decoding: data, as: UTF8.self), usage: ModelUsage(inputTokens: 11, outputTokens: 7))
      }
    } operation: {
      try await ListExtraction().extract(.html(html), pageURL: URL(string: "https://example.com/list")!)
    }
    #expect(await requests.count == 1)
    #expect(result.modelCalls == 1)
    #expect(result.ratingsFromText)
    expectNoDifference(result.entries.map(\.rating), ["8.3", "★★", nil])
    #expect(result.inputTokens == 11)
    #expect(result.outputTokens == 7)
  }

  @Test("ambiguous and failed text ratings stay unrated with a warning")
  func ambiguousAndFailedRatings() async throws {
    let html = #"<main><p>8.3 Cafe</p></main><script type="application/ld+json">{"@type":"ItemList","itemListElement":[{"position":1,"item":{"name":"Cafe"}},{"position":1,"item":{"name":"Cafe"}}]}</script>"#
    let ambiguous = try await withDependencies {
      $0.modelClient = StubModelClient { _ in
        let rows: [[String: Any]] = [["rank": 1, "name": "Cafe", "rating": "8.3"]]
        let data = try JSONSerialization.data(withJSONObject: ["entries": rows])
        return ModelResponse(text: String(decoding: data, as: UTF8.self))
      }
    } operation: {
      try await ListExtraction().extract(.html(html), pageURL: URL(string: "https://example.com/list")!)
    }
    #expect(ambiguous.entries.allSatisfy { $0.rating == nil })
    #expect(!ambiguous.ratingsFromText)
    #expect(ambiguous.warnings.contains("Ratings couldn't be read from the page's text."))
    let failed = try await withDependencies {
      $0.modelClient = StubModelClient { _ in throw TestModelError.unavailable }
    } operation: {
      try await ListExtraction().extract(.html(html), pageURL: URL(string: "https://example.com/list")!)
    }
    #expect(failed.entries.allSatisfy { $0.rating == nil })
    #expect(!failed.ratingsFromText)
    #expect(failed.warnings.contains("Ratings couldn't be read from the page's text."))
  }

  @Test("model extraction preserves a printed rating and treats an empty rating as absent")
  func modelRatings() async throws {
    let html = "<main><p>Invented Cafe with an editorial rating.</p></main>"
    func extract(rating: String) async throws -> ListExtractionResult {
      try await withDependencies {
        $0.modelClient = StubModelClient { _ in
          let row: [String: Any] = ["rank": NSNull(), "name": "Invented Cafe", "rating": rating,
            "details": "", "blurb": "", "area": "", "address": "", "imageURL": ""]
          let data = try JSONSerialization.data(withJSONObject: ["entries": [row]])
          return ModelResponse(text: String(decoding: data, as: UTF8.self))
        }
      } operation: {
        try await ListExtraction().extract(.html(html), pageURL: URL(string: "https://example.com/list")!)
      }
    }
    let result = try await extract(rating: " 8.4 \n")
    #expect(result.rung == .model)
    #expect(result.entries.first?.rating == "8.4")
    let empty = try await extract(rating: "  ")
    #expect(empty.entries.first?.rating == nil)
  }

  @Test("model chunks keep order, merge boundary duplicates, count missing names and report ranks")
  func modelChunks() async throws {
    let html = "<main>" + (1...60).map { rank in
      "<p>\(rank) · Invented Restaurant \(rank) · Queens · $$ · A made-up detail. \(String(repeating: "x", count: 500))</p>"
    }.joined() + "</main>"
    let calls = ListModelCallCounter()
    let result = try await withDependencies {
      $0.modelClient = StubModelClient { request in
        let prompt = request.messages.first?.text ?? ""
        let index = prompt.contains("Chunk 1 of") ? 0 : prompt.contains("Chunk 2 of") ? 1 : 2
        _ = await calls.next()
        let rows: [[String: Any]]
        switch index {
        case 0: rows = (1...20).map(Self.row)
        case 1:
          rows = [Self.row(20)] + (21...40).map(Self.row) + [
            ["rank": 21, "name": "Another Invented 21", "details": "", "blurb": "", "area": "", "address": "", "imageURL": ""],
            ["rank": 22, "details": "", "blurb": "", "area": "", "address": "", "imageURL": ""]
          ]
        default: rows = (41...60).map(Self.row)
        }
        let data = try JSONSerialization.data(withJSONObject: ["entries": rows])
        return ModelResponse(text: String(decoding: data, as: UTF8.self), stopReason: index == 1 ? "max_tokens" : nil,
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
    #expect(result.droppedNamelessCount == 1)
    #expect(result.inputTokens == 30)
    #expect(result.outputTokens == 60)
    #expect(result.warnings.contains("Some ranks repeat."))
    #expect(!result.complete)
    #expect(result.warnings.contains("Chunk 2 hit the token limit; entries may be missing."))
    #expect(result.rung == .model)
  }

  @Test("parallel calls return page order and never exceed four in flight")
  func parallelChunkCalls() async throws {
    let html = "<main>" + (1...180).map { rank in
      "<p>\(rank) · Invented Restaurant \(rank) · Queens · $$ · \(String(repeating: "x", count: 850))</p>"
    }.joined() + "</main>"
    let tracker = ParallelChunkTracker()
    let result = try await withDependencies {
      $0.modelClient = StubModelClient { request in
        let prompt = request.messages.first?.text ?? ""
        let chunkLine = prompt.components(separatedBy: "\n")[1].split(separator: " ")
        let chunkNumber = Int(chunkLine[1])!
        let index = chunkNumber - 1
        await tracker.start(index)
        await tracker.finish(index)
        let rows = [["rank": chunkNumber, "name": "Chunk Entry \(chunkNumber)", "details": "",
          "blurb": "", "area": "", "address": "", "imageURL": ""]]
        let data = try JSONSerialization.data(withJSONObject: ["entries": rows])
        return ModelResponse(text: String(decoding: data, as: UTF8.self))
      }
    } operation: {
      try await ListExtraction().extract(.html(html), pageURL: URL(string: "https://example.com/list")!)
    }
    let maximum = await tracker.maximum
    let completionOrder = await tracker.completionOrder
    #expect(result.modelCalls >= 6)
    #expect(maximum <= 4)
    #expect(completionOrder.first != 0)
    expectNoDifference(result.entries.compactMap(\.rank), Array(1...result.modelCalls))
  }

  @Test("paragraphs split div entries, read all body articles, extract image attributes, and decode entities")
  func paragraphsAndImages() {
    let html = """
    <html><body>
    <article><div>Joe&#8217;s Cafe <img src="https://example.com/one.jpg" alt="Cafe"></div></article>
    <article><div>Corner Noodles <img alt='Noodles' class="photo" src='https://example.com/two.jpg'></div></article>
    <article><div>Sample Bakery <img class="photo" alt="Bread" src="https://example.com/three.jpg"></div></article>
    </body></html>
    """
    let paragraphs = ListExtraction.paragraphs(.html(html))
    expectNoDifference(paragraphs, [
      "Joe’s Cafe Image URL: https://example.com/one.jpg Alt: Cafe",
      "Corner Noodles Image URL: https://example.com/two.jpg Alt: Noodles",
      "Sample Bakery Image URL: https://example.com/three.jpg Alt: Bread"
    ])
    #expect(ExtractionEngine.decodeEntities("&rsquo;") == "’")
  }

  @Test("icon images get names and consecutive copies are counted")
  func namedIconImages() {
    let html = """
    <main>
    <p>One <img src="/lantern-star_1234-0a1b2c3d4e5f.svg" alt=""></p>
    <p>Two <img src="/lantern-star_1234-0a1b2c3d4e5f.svg"> <img src="/lantern-star_1234-0a1b2c3d4e5f.svg"></p>
    <p>Three <img src="/lantern-star_1234-0a1b2c3d4e5f.svg"><img src="/lantern-star_1234-0a1b2c3d4e5f.svg"><img src="/lantern-star_1234-0a1b2c3d4e5f.svg"></p>
    <p>Alt <img src="/photo.jpg" alt="Cafe"></p>
    <p>Separate <img src="/star.svg"> text <img src="/star.svg"></p>
    <p>Hash <img src="/0123abcd.svg"></p>
    </main>
    """
    expectNoDifference(ListExtraction.paragraphs(.html(html)), [
      "One Image URL: /lantern-star_1234-0a1b2c3d4e5f.svg Alt: Name: lantern star",
      "Two Image URL: /lantern-star_1234-0a1b2c3d4e5f.svg Alt: Name: lantern star Count: 2",
      "Three Image URL: /lantern-star_1234-0a1b2c3d4e5f.svg Alt: Name: lantern star Count: 3",
      "Alt Image URL: /photo.jpg Alt: Cafe",
      "Separate Image URL: /star.svg Alt: Name: star text Image URL: /star.svg Alt: Name: star",
      "Hash Image URL: /0123abcd.svg Alt:"
    ])
  }

  @Test("image names drop hashes, numbers, queries and fragments")
  func imageNames() {
    #expect(ListExtraction.imageName("https://example.com/Michelin-Star_8519-e01f8a46cd78113499b826a74e01e7ac.svg?v=2#top") == "michelin star")
    #expect(ListExtraction.imageName("/0123abcd.svg") == nil)
    #expect(ListExtraction.imageName("/123_456.svg") == nil)
    #expect(ListExtraction.imageName("/green_star.png") == "green star")
  }

  @Test("an unranked duplicate is merged only at a chunk boundary")
  func unrankedBoundaryDuplicate() async throws {
    let html = "<main>" + (1...60).map { "<div>Made-up item \($0) \(String(repeating: "x", count: 850))</div>" }.joined() + "</main>"
    let calls = ListModelCallCounter()
    let result = try await withDependencies {
      $0.modelClient = StubModelClient { request in
        let prompt = request.messages.first?.text ?? ""
        let index = prompt.contains("Chunk 1 of") ? 0 : prompt.contains("Chunk 2 of") ? 1 : 2
        _ = await calls.next()
        let names = switch index {
        case 0: ["Opening Cafe", "Boundary Bistro"]
        case 1: ["Boundary Bistro", "Local Duplicate", "Local Duplicate"]
        default: ["Closing Diner"]
        }
        let rows: [[String: Any]] = names.map { name in
          ["rank": NSNull(), "name": name, "rating": "", "details": "", "blurb": "", "area": "", "address": "", "imageURL": ""]
        }
        let data = try JSONSerialization.data(withJSONObject: ["entries": rows])
        return ModelResponse(text: String(decoding: data, as: UTF8.self))
      }
    } operation: {
      try await ListExtraction().extract(.html(html), pageURL: URL(string: "https://example.com/unranked")!)
    }
    expectNoDifference(result.entries.map(\.name), [
      "Opening Cafe", "Boundary Bistro", "Local Duplicate", "Local Duplicate", "Closing Diner"
    ])
  }

  @Test("an overlap entry the previous chunk missed is kept, and its repeated neighbors are not")
  func overlapAfterMissedEntry() async throws {
    let html = "<main>" + (1...60).map { "<div>Made-up item \($0) \(String(repeating: "x", count: 850))</div>" }.joined() + "</main>"
    let result = try await withDependencies {
      $0.modelClient = StubModelClient { request in
        let prompt = request.messages.first?.text ?? ""
        let ranks = prompt.contains("Chunk 1 of") ? [1, 3] : prompt.contains("Chunk 2 of") ? [1, 2, 3, 4] : [5]
        let data = try JSONSerialization.data(withJSONObject: ["entries": ranks.map(Self.row)])
        return ModelResponse(text: String(decoding: data, as: UTF8.self))
      }
    } operation: {
      try await ListExtraction().extract(.html(html), pageURL: URL(string: "https://example.com/list")!)
    }
    expectNoDifference(result.entries.compactMap(\.rank), [1, 3, 2, 4, 5])
  }

  @Test("an h1 with no text falls back to the page title")
  func emptyHeadingTitle() async throws {
    let html = #"<html><head><title>Invented &amp; Listed</title></head><h1><img src="https://example.com/logo.png"></h1><script type="application/ld+json">{"@type":"ItemList","name":"Fallback","itemListElement":[{"@type":"ListItem","position":1,"item":{"name":"Sample Cafe"}}]}</script></html>"#
    let result = try await Self.extractWithoutTextRead(html)
    #expect(result.title == "Invented & Listed")
  }

  @Test("chunking respects paragraph boundaries when a paragraph fits")
  func chunks() {
    let chunks = ListExtraction.chunks(["first paragraph", "second paragraph", "third paragraph"], limit: 25)
    #expect(chunks == ["first paragraph", "second paragraph", "third paragraph"])
    #expect(ListExtraction.chunks(["short", "still short"], limit: 20) == ["short\n\nstill short"])
    expectNoDifference(ListExtraction.overlappingChunks(["first\n\nsecond", "third"], overlapLimit: 12),
      ["first\n\nsecond", "second\n\nthird"])
  }

  private static func extractWithoutTextRead(_ html: String) async throws -> ListExtractionResult {
    try await withDependencies {
      $0.modelClient = StubModelClient { _ in ModelResponse(text: #"{"entries":[]}"#) }
    } operation: {
      try await ListExtraction().extract(.html(html), pageURL: URL(string: "https://example.com/list")!)
    }
  }

  private static func row(_ rank: Int) -> [String: Any] {
    ["rank": rank, "name": "Invented Restaurant \(rank)", "rating": "", "details": "Queens · $$",
      "blurb": "A fictional place.", "area": "Queens", "address": "", "imageURL": ""]
  }
}

private actor ParallelChunkTracker {
  private(set) var active = 0
  private(set) var maximum = 0
  private(set) var completionOrder: [Int] = []
  private var releaseFirst: CheckedContinuation<Void, Never>?

  func start(_ index: Int) async {
    active += 1
    maximum = max(maximum, active)
    // Hold chunk 0 until chunk 1 has answered. If chunk 1 already
    // answered (the task group may start it first), waiting would never end.
    if index == 0, !completionOrder.contains(1) {
      await withCheckedContinuation { releaseFirst = $0 }
    }
  }

  func finish(_ index: Int) {
    active -= 1
    completionOrder.append(index)
    if index == 1 {
      releaseFirst?.resume()
      releaseFirst = nil
    }
  }
}

private actor ListModelCallCounter {
  private(set) var count = 0
  func next() -> Int { defer { count += 1 }; return count }
}

private enum TestModelError: Error { case unavailable }
