import Foundation
import Testing
@testable import BrightLights

struct PlaceMonthNameTests {
  @Test func monthSymbolsUseTheRequestedLocale() {
    #expect(PlaceMonthName.symbols(locale: Locale(identifier: "en_US"))[10] == "November")
  }
}
