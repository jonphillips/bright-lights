import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct PlaceFilterChipTitleTests {
  @Test func mealAndOpenTitlesShowTheirCurrentValues() {
    #expect(PlaceFilter.ChipTitle.meal(.any) == "Meal")
    for meal in PlaceFilter.MealChoice.allCases where meal != .any {
      #expect(PlaceFilter.ChipTitle.meal(meal) == meal.title)
    }
    #expect(PlaceFilter.ChipTitle.open(nil) == "Open")
    #expect(PlaceFilter.ChipTitle.open(.today) == "Open today")
    #expect(PlaceFilter.ChipTitle.open(.weekday(.monday)) == "Open Monday")
  }

  @Test func listLabelsAndFiltersTitlesShowTheirCurrentValues() {
    let listID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    let list = PlaceList(id: listID, householdID: UUID(), title: "A long list title", shortName: "Short",
      pageURL: "https://example.invalid/list", importedAt: .distantPast, createdAt: .distantPast, updatedAt: .distantPast)
    #expect(PlaceFilter.ChipTitle.list(.anyPlace, lists: [list]) == "List")
    #expect(PlaceFilter.ChipTitle.list(.onAnyList, lists: [list]) == "On any list")
    #expect(PlaceFilter.ChipTitle.list(.list(listID), lists: [list]) == "Short")
    #expect(PlaceFilter.ChipTitle.labels(count: 0) == "Labels")
    #expect(PlaceFilter.ChipTitle.labels(count: 2) == "Labels 2")
    #expect(PlaceFilter.ChipTitle.filters(includesNotForUs: false, hidesOutOfSeason: false) == "Filters")
    #expect(PlaceFilter.ChipTitle.filters(includesNotForUs: true, hidesOutOfSeason: false) == "Filters 1")
    #expect(PlaceFilter.ChipTitle.filters(includesNotForUs: true, hidesOutOfSeason: true) == "Filters 2")
  }
}
