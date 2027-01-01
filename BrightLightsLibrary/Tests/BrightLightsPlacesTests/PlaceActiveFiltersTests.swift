import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct PlaceActiveFiltersTests {
  private let neighborhood = UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!
  private let label = UUID(uuidString: "00000000-0000-4000-8000-0000000000A2")!
  private let otherLabel = UUID(uuidString: "00000000-0000-4000-8000-0000000000A3")!
  private let listID = UUID(uuidString: "00000000-0000-4000-8000-0000000000B1")!

  private var list: PlaceList {
    PlaceList(id: listID, householdID: UUID(), title: "Pretend list", shortName: "Pretend",
      pageURL: "https://example.invalid/list", importedAt: .distantPast, createdAt: .distantPast, updatedAt: .distantPast)
  }

  private var everything: PlaceFilter {
    PlaceFilter(kind: .food, meal: .dinner, includesNotForUs: true, hidesOutOfSeason: true, onlyTryingForTable: true,
      listChoice: .list(listID), lists: [list], selectedLabelIDs: [neighborhood, label, otherLabel], open: .today,
      near: PlaceNearness(latitude: 40.7, longitude: -73.9, radius: .halfMile))
  }

  private func chips(_ filter: PlaceFilter) -> [PlaceFilter.ActiveChip] {
    filter.activeFilters(neighborhoodLabelIDs: [neighborhood], neighborhoodName: "Greenpoint")
  }

  @Test func nothingOnGivesNoChips() {
    #expect(chips(PlaceFilter()).isEmpty)
    // The kind and the standing have their own controls.
    #expect(chips(PlaceFilter(kind: .drink, standing: .tried)).isEmpty)
  }

  @Test func eachFilterAloneGivesItsChip() {
    #expect(chips(PlaceFilter(open: .weekday(.monday))).map(\.title) == ["Open Monday"])
    #expect(chips(PlaceFilter(kind: .food, meal: .lunch)).map(\.title) == ["Lunch"])
    #expect(chips(PlaceFilter(meal: .lunch)).isEmpty)
    #expect(chips(PlaceFilter(listChoice: .onAnyList)).map(\.title) == ["On any list"])
    #expect(chips(PlaceFilter(selectedLabelIDs: [neighborhood])).map(\.title) == ["Greenpoint"])
    #expect(chips(PlaceFilter(selectedLabelIDs: [label, otherLabel])).map(\.title) == ["Labels 2"])
    #expect(chips(PlaceFilter(includesNotForUs: true)).map(\.filter) == [.notForUs])
    #expect(chips(PlaceFilter(hidesOutOfSeason: true)).map(\.filter) == [.outOfSeason])
    #expect(chips(PlaceFilter(onlyTryingForTable: true)).map(\.filter) == [.tryingForTable])
    #expect(PlaceFilter().activeFilters(nearRadius: .mile).map(\.title) == ["Within 1 mi"])
    #expect(PlaceFilter().activeFilters(nearRadius: .mile, nearIsApartment: true).map(\.title)
      == ["Within 1 mi of the apartment"])
  }

  @Test func allOnComeInTheFixedOrder() {
    #expect(chips(everything).map(\.filter) == PlaceFilter.ActiveFilter.allCases)
    #expect(chips(everything).map(\.title) == [
      "Within ½ mi", "Open today", "Dinner", "Pretend", "Greenpoint", "Labels 2", "Not for us", "Hide out of season",
      "Trying for a table",
    ])
  }

  @Test func turningOneOffChangesOnlyIt() {
    for filter in PlaceFilter.ActiveFilter.allCases {
      let off = everything.turningOff(filter, neighborhoodLabelIDs: [neighborhood])
      let expected = PlaceFilter.ActiveFilter.allCases.filter { $0 != filter }
      #expect(chips(off).map(\.filter) == expected)
      #expect(off.kind == .food)
      #expect(off.standing == everything.standing)
      // Every choice but the one turned off keeps its value.
      #expect(filter == .near || off.near == everything.near)
      #expect(filter == .open || off.open == everything.open)
      #expect(filter == .meal || off.meal == .dinner)
      #expect(filter == .list || off.listChoice == everything.listChoice)
      let survivors: Set<UUID> = switch filter {
      case .neighborhood: [label, otherLabel]
      case .labels: [neighborhood]
      default: [neighborhood, label, otherLabel]
      }
      #expect(off.selectedLabelIDs == survivors)
      #expect(filter == .notForUs || off.includesNotForUs)
      #expect(filter == .outOfSeason || off.hidesOutOfSeason)
      #expect(filter == .tryingForTable || off.onlyTryingForTable)
    }
  }
}
