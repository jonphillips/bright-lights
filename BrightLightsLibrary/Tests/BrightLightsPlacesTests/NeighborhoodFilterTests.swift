import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct NeighborhoodFilterTests {
  private let householdID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
  private let facetID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!

  @Test func ordersLikelyNeighborhoodsAndMoreAlphabetically() {
    let labels = ["Midtown South-Flatiron-Union Square", "East Williamsburg", "SoHo-Little Italy-Hudson Square",
      "Williamsburg", "Other", "Midtown-Times Square", "Greenpoint", "East Village"]
      .enumerated().map { index, name in label(name, index: index) }

    let order = NeighborhoodFilter.order(labels)

    #expect(order.likely.map(\.name) == ["Greenpoint", "Williamsburg", "East Williamsburg", "East Village",
      "SoHo-Little Italy-Hudson Square", "Midtown South-Flatiron-Union Square", "Midtown-Times Square"])
    #expect(order.more.map(\.name) == ["Other"])
  }

  @Test func skipsMissingEntriesAndDoesNotDuplicatePrefixMatches() {
    let labels = [label("East Williamsburg", index: 0), label("Williamsburg", index: 1),
      label("Midtown West", index: 2)]

    let order = NeighborhoodFilter.order(labels)

    #expect(order.likely.map(\.name) == ["Williamsburg", "East Williamsburg", "Midtown West"])
    #expect(Set(order.likely.map(\.id)).count == labels.count)
    #expect(order.more.isEmpty)
  }

  @Test func selectionReplacesOnlyNeighborhoodIDsAndAnyRemovesThem() {
    let first = UUID(), second = UUID(), otherFacet = UUID()
    let selected: Set<UUID> = [first, otherFacet]
    let neighborhoodIDs: Set<UUID> = [first, second]

    #expect(NeighborhoodFilter.selecting(second, neighborhoodIDs: neighborhoodIDs, from: selected) == [second, otherFacet])
    #expect(NeighborhoodFilter.selecting(nil, neighborhoodIDs: neighborhoodIDs, from: selected) == [otherFacet])
  }

  @Test func selectedTitleUsesShortNameOrCount() {
    #expect(NeighborhoodFilter.selectedName([]) == nil)
    #expect(NeighborhoodFilter.selectedName([label("SoHo-Little Italy-Hudson Square", index: 0)]) == "SoHo")
    #expect(NeighborhoodFilter.selectedName([label("A", index: 0), label("B", index: 1)]) == "2 neighborhoods")
  }

  private func label(_ name: String, index: Int) -> PlaceLabel {
    PlaceLabel(id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", index + 10))!,
      householdID: householdID, facetID: facetID, name: name, createdAt: .distantPast, updatedAt: .distantPast)
  }
}
