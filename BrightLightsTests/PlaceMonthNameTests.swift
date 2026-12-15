import Foundation
import Testing
@testable import BrightLights

struct PlaceMonthNameTests {
  @Test func monthSymbolsUseTheRequestedLocale() {
    #expect(PlaceMonthName.symbols(locale: Locale(identifier: "en_US"))[10] == "November")
  }
}

struct PlaceMapFilterKeyTests {
  @Test func neighborhoodsChangeFramingButPlaceEditsDoNot() {
    let greenpoint = "00000000-0000-4000-8000-000000000001"
    let williamsburg = "00000000-0000-4000-8000-000000000002"
    let key = PlaceMapFilterKey(kind: "all", meal: "any", standing: "everything", open: "",
      list: "", labels: greenpoint, includesNotForUs: false, hidesOutOfSeason: false)
    var changed = key
    changed.labels = [greenpoint, williamsburg].joined(separator: ",")
    #expect(changed != key)
    changed.labels = greenpoint
    #expect(changed == key)
  }
}
