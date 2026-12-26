import BookingWindowKit
@testable import BrightLightsPlaces
@testable import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Dependencies
import DependenciesTestSupport
import EventKit
import Foundation
import SQLiteData
import Testing

struct TripTestFixture {
  @Dependency(\.defaultDatabase) var database

  let ny: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }()
  let householdID = UUID()

  func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    ny.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
  }

  func source(_ name: String) -> Source {
    Source(id: UUID(), householdID: householdID, registryID: "invented-\(name)", name: name, type: "venue",
      priority: "normal", area: "Brooklyn", mode: .automated, method: "test", listingURL: "https://example.invalid",
      registeredHosts: "[]", cadence: "weekly")
  }

  func plan(_ stay: Stay, places: [Place] = [], items: [StayPlanItem] = [], listings: [Listing] = [],
    sources: [Source] = [], reactions: [Reaction] = [], now: Date) -> StayPlanProjection {
    StayPlanProjection(stay: stay, stays: [stay], places: places, planItems: items, visits: [], listings: listings,
      sources: sources, reactions: reactions, now: now, calendar: ny)
  }

}
