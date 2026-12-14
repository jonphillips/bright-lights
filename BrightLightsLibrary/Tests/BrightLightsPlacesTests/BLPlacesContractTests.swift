import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct BLPlacesContractTests {
  @Test func decodesVersionedAndHeaderlessContract() throws {
    let marked = try BLPlacesContract.decode(validText)
    #expect(marked.title == "Sichuan in Flushing")
    #expect(marked.places.first?.why == "Invented reason")
    #expect(marked.warnings.isEmpty)

    let unmarked = try BLPlacesContract.decode(String(validText.dropFirst("BL-PLACES v1\n".count)))
    #expect(unmarked.warnings == ["Missing BL-PLACES v1 contract line."])
  }

  @Test func decodesTextAsAChatPrintsIt() throws {
    let fenced = try BLPlacesContract.decode("\n  ```\n\(validText)\n```\n")
    #expect(fenced.title == "Sichuan in Flushing")
    #expect(fenced.warnings.isEmpty)
    let tagged = try BLPlacesContract.decode("```json\n\(validText)\n```")
    #expect(tagged.places.count == 1)
  }

  @Test func pasteRoutesUnmarkedJSONToPlacesAndRejectsOtherContractLines() throws {
    let unmarked = try BLPlacesContract.decodePaste(String(validText.dropFirst("BL-PLACES v1\n".count)))
    #expect(unmarked.title == "Sichuan in Flushing")
    #expect(unmarked.warnings == ["Missing BL-PLACES v1 contract line."])
    #expect(try BLPlacesContract.decodePaste(validText).places.count == 1)
    #expect(throws: BLPlacesContract.ContractError.self) {
      try BLPlacesContract.decodePaste("BL-OTHER v1\n{}")
    }
    #expect(throws: BLPlacesContract.ContractError.self) {
      try BLPlacesContract.decodePaste("not JSON")
    }
  }

  @Test func rejectsInvalidTitleWhyCountLabelsAndImageSources() throws {
    let failures: [(String, String)] = [
      ("{\"places\":[{\"name\":\"Invented Pepper Bowl\",\"why\":\"Invented reason\"}]}", "Title"),
      (try json(title: "", places: [place()]), "Title"),
      (try json(places: [place(why: "")]), "Place 1 has no why"),
      (try json(places: Array(repeating: place(), count: 51)), "1–50 places"),
      (try json(places: [place(labels: Array(repeating: ["label": "A"], count: 9))]), "Place 1 has more than eight labels"),
      (try json(places: [place(image_url: "https://example.test/picture")]), "Place 1 has an image_url but no image_page"),
      (try json(places: [place(image_url: "http://example.test/picture", image_page: "https://example.test/page")]), "Place 1 has an invalid image_url")
    ]
    for (text, message) in failures {
      do {
        _ = try BLPlacesContract.decode(text)
        Issue.record("Expected contract failure: \(message)")
      } catch {
        #expect(error.localizedDescription.contains(message))
      }
    }
  }

  @Test func crowdContractAcceptsOptionalPermalinksAndValidatesCrowdFields() throws {
    let contract = try BLPlacesContract.decode(#"""
      BL-PLACES v1
      {"title":"Invented thread","source":{"url":"https://www.reddit.com/r/FoodNYC/comments/abc123/thread","publisher":"r/FoodNYC","coverage":"partial"},"places":[{"name":"Invented Dumpling House","why":"Invented reason","mentions":6,"quotes":[{"text":"Get the dumplings"}],"dishes":[{"name":"Soup dumplings","mentions":4}]}]}
      """#)
    #expect(contract.source?.coverage == .partial)
    #expect(contract.places.first?.quotes.first?.url == nil)
    #expect(CrowdCount.text(mentions: 6, coverage: .partial) == "6+")
    #expect(CrowdDishLine.text(dishes: contract.places[0].dishes, coverage: .partial) == "Soup dumplings 4+")

    let invalid = [
      #"{"title":"Thread","source":{"url":"https://reddit.com/r/FoodNYC/s/share","publisher":"r/FoodNYC","coverage":"partial"},"places":[{"name":"Cafe","why":"Reason","mentions":1}]}"#,
      #"{"title":"Thread","source":{"url":"https://reddit.com/r/FoodNYC/comments/a/thread","publisher":"r/FoodNYC","coverage":"partial"},"places":[{"name":"Cafe","why":"Reason"}]}"#,
      #"{"title":"Thread","source":{"url":"https://reddit.com/r/FoodNYC/comments/a/thread","publisher":"r/FoodNYC","coverage":"partial"},"places":[{"name":"Cafe","why":"Reason","mentions":1,"quotes":[{"text":"A","url":"http://reddit.com/comment"}]}]}"#
    ]
    for text in invalid { #expect(throws: BLPlacesContract.ContractError.self) { try BLPlacesContract.decode(text) } }
  }

  @Test func crowdSourceCoverageErrorsAreWrittenForTheChat() {
    let missing = #"{"title":"Thread","source":{"url":"https://www.reddit.com/r/FoodNYC/comments/abc","publisher":"r/FoodNYC"},"places":[{"name":"Cafe","why":"Reason","mentions":1}]}"#
    let unknown = #"{"title":"Thread","source":{"url":"https://www.reddit.com/r/FoodNYC/comments/abc","publisher":"r/FoodNYC","coverage":"most"},"places":[{"name":"Cafe","why":"Reason","mentions":1}]}"#
    #expect(throws: BLPlacesContract.ContractError(#"source needs coverage: "whole" if you read every comment, else "partial"."#)) {
      try BLPlacesContract.decode(missing)
    }
    #expect(throws: BLPlacesContract.ContractError(#"source coverage must be "whole" or "partial"."#)) {
      try BLPlacesContract.decode(unknown)
    }
  }

  @Test func labelCheckUsesFacetsAndLooseLabelsAndSuggestsClosest() throws {
    let householdID = UUID()
    let now = Date(timeIntervalSince1970: 1)
    let cuisine = PlaceFacet(id: UUID(), householdID: householdID, name: "Cuisine", seedKey: .cuisine,
      position: 0, createdAt: now, updatedAt: now)
    let sichuan = PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Sichuan",
      createdAt: now, updatedAt: now)
    let loose = PlaceLabel(id: UUID(), householdID: householdID, name: "takeout", createdAt: now, updatedAt: now)
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [cuisine], labels: [sichuan, loose], assignments: [])
    #expect(vocabulary.facets.map(\.name) == ["Cuisine"])
    let contract = try BLPlacesContract.decode("""
      BL-PLACES v1
      {"title":"Invented places","places":[{"name":"Invented Dumpling House","why":"Invented reason","labels":[{"facet":"Cuisine","label":"Sichuán"},{"facet":"Cuisine","label":"Szechuan"},{"label":"TAKEOUT"}]}]}
      """)
    let result = try BLPlacesLabelCheck.check(contract, vocabulary: vocabulary)
    #expect(result.matched.map(\.label) == ["Sichuan", "takeout"])
    #expect(result.new.map(\.label) == ["Szechuan"])
    #expect(result.new.first?.did_you_mean == "Sichuan")
    let unknown = try BLPlacesContract.decode("""
      {"title":"Invented places","places":[{"name":"Invented Dumpling House","why":"Reason","labels":[{"facet":"Invented","label":"Food"}]}]}
      """)
    do {
      _ = try BLPlacesLabelCheck.check(unknown, vocabulary: vocabulary)
      Issue.record("Expected unknown facet failure")
    } catch let error as BLPlacesLabelCheck.CheckError {
      #expect(error == .unknownFacet(place: 1, facet: "Invented"))
    }
    let empty = try BLPlacesLabelCheck.check(contract, vocabulary: .empty)
    #expect(empty.matched.isEmpty)
    #expect(empty.new.count == 3)
  }

  private var validText: String {
    "BL-PLACES v1\n{\"title\":\"Sichuan in Flushing\",\"places\":[{\"name\":\"Invented Pepper Bowl\",\"why\":\"Invented reason\",\"labels\":[]}]}"
  }

  private func json(title: String = "Sichuan in Flushing", places: [[String: Any]]) throws -> String {
    let data = try JSONSerialization.data(withJSONObject: ["title": title, "places": places], options: [.sortedKeys])
    return String(decoding: data, as: UTF8.self)
  }

  private func place(why: String = "Invented reason", labels: [[String: String]] = [],
    image_url: String? = nil, image_page: String? = nil) -> [String: Any] {
    var value: [String: Any] = ["name": "Invented Pepper Bowl", "why": why, "labels": labels]
    if let image_url { value["image_url"] = image_url }
    if let image_page { value["image_page"] = image_page }
    return value
  }
}
