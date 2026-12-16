import BrightLightsSchema
import Testing

@Suite struct NameOrderTests {
  @Test func stripsOnlyLeadingArticlesAndPunctuation() {
    #expect(NameOrder.sortKey("  The Four Horsemen ") == "Four Horsemen")
    #expect(NameOrder.sortKey("“The Odeon”") == "Odeon”")
    #expect(NameOrder.sortKey("an Example") == "Example")
    #expect(NameOrder.sortKey("A Place") == "Place")
    for name in ["A&W", "A.O.C.", "Theory", "Anthem", "The", "Le Bernardin", "A 4"] {
      #expect(NameOrder.sortKey(name) == name)
    }
  }

  @Test func sortsByFiledNameWithNaturalNumbersAndStableTies() {
    let names = ["Gage & Tollner", "The Four Horsemen", "Eataly"]
    #expect(names.sorted(by: NameOrder.areInIncreasingOrder) == ["Eataly", "The Four Horsemen", "Gage & Tollner"])
    #expect(NameOrder.areInIncreasingOrder("4 Charles", "21 Club"))
    #expect(NameOrder.areInIncreasingOrder("The Smile", "Smile") != NameOrder.areInIncreasingOrder("Smile", "The Smile"))
    #expect(NameOrder.compare("café", "Café") != .orderedSame)
    #expect(["The Four Horsemen", "the four horsemen", "Five"].sorted(by: NameOrder.areInIncreasingOrder).last == "Five")
  }
}
