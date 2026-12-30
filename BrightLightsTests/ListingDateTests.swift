import BrightLightsSchema
import Foundation
import Testing
@testable import BrightLights

struct ListingDateTests {
  private let midnight = ISO8601DateFormatter().date(from: "2027-02-04T05:00:00Z")!

  private func listing(startsAt: Date, closesAt: Date? = nil) -> Listing {
    Listing(id: UUID(), sourceID: UUID(), stableKey: "show", title: "Invented Show", startsAt: startsAt,
      closesAt: closesAt, rung: .model, capturedBy: .mac)
  }

  @Test func dateOnlyShowSaysTimeNotStated() {
    let text = ListingDisplay.listingDate(listing(startsAt: midnight))
    #expect(text.hasSuffix(" · time not stated"))
    #expect(!text.contains("12:00"))
  }

  @Test func runPrintsItsDatesWithoutTimes() {
    let text = ListingDisplay.listingDate(listing(startsAt: midnight, closesAt: midnight.addingTimeInterval(10 * 86_400)))
    #expect(text.contains(" – "))
    #expect(!text.contains("12:00"))
  }
}
