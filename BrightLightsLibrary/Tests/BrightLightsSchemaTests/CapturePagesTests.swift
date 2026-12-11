import BrightLightsSchema
import Testing
import Foundation

@Suite
struct CapturePagesTests {
  @Test func roundTripsAndTreatsMalformedJSONAsEmpty() {
    let pages = [CapturePage(title: "Recommended", url: "https://example.com/shows#top")]
    #expect(CapturePage.decode(CapturePage.encode(pages)) == pages)
    #expect(CapturePage.decode("not json").isEmpty)
    #expect(CapturePage.decode(nil).isEmpty)
  }

  @Test func editingOperationsPreserveOrderAndIgnoreFragmentsForDuplicates() {
    let first = CapturePage(title: "Recommended", url: "https://example.com/recommended#one")
    let second = CapturePage(title: "Popular", url: "https://example.com/popular")
    #expect(CapturePage.adding(CapturePage(title: "Duplicate", url: "https://example.com/recommended#two"), to: [first]) == [first])
    #expect(CapturePage.removing(at: IndexSet(integer: 0), from: [first, second]) == [second])
    #expect(CapturePage.renaming(at: 1, to: "New name", in: [first, second])[1].title == "New name")
    #expect(CapturePage.moving([first, second], from: IndexSet(integer: 0), to: 2) == [second, first])
  }

  @Test func trimsSiteNameAndFallsBackToURLPath() {
    let url = URL(string: "https://example.com/events/popular")!
    #expect(CapturePage.title(from: "Popular | Example", url: url) == "Popular")
    #expect(CapturePage.title(from: "Recommended - Example", url: url) == "Recommended")
    #expect(CapturePage.title(from: "  | Example", url: url) == "/events/popular")
  }

  @Test func typedURLRequiresARegisteredHostAndHTTPAndRemovesFragment() {
    let source = source("Fixture", type: "performance", household: UUID())
    var registeredSource = source
    registeredSource.registeredHosts = "[\"example.com\"]"

    #expect(CapturePage.page(fromTypedURL: "  https://example.com/shows/popular#top  ", for: registeredSource) ==
      CapturePage(title: "/shows/popular", url: "https://example.com/shows/popular"))
    #expect(CapturePage.page(fromTypedURL: "https://events.example.com/shows", for: registeredSource)?.url == "https://events.example.com/shows")
    #expect(CapturePage.page(fromTypedURL: "https://another-example.com/shows", for: registeredSource) == nil)
    #expect(CapturePage.page(fromTypedURL: "ftp://example.com/shows", for: registeredSource) == nil)
    #expect(CapturePage.page(fromTypedURL: "not a URL", for: registeredSource) == nil)
    #expect(CapturePage.page(fromTypedURL: "Https://Events.Example.com/shows", for: registeredSource)?.url == "https://events.example.com/shows")
  }

  @Test func coverageRequiresActiveAutomatedVenueInSameHousehold() {
    let household = UUID()
    let aggregator = source("OMR", type: "aggregator", household: household)
    let venue = source("Brooklyn Steel", type: "venue", household: household, mode: .automated)
    let listing = Listing(id: UUID(), sourceID: aggregator.id, stableKey: "show", title: "Show", room: "Brooklyn Steel", startsAt: .now, status: .listed, rung: .model, capturedBy: .browser)
    #expect(CoveredListing.isCovered(listing, sources: [aggregator, venue]))
    var retired = venue; retired.retiredAt = .now
    #expect(!CoveredListing.isCovered(listing, sources: [aggregator, retired]))
    var manual = venue; manual.mode = .manual
    #expect(!CoveredListing.isCovered(listing, sources: [aggregator, manual]))
    var otherHousehold = venue; otherHousehold.householdID = UUID()
    #expect(!CoveredListing.isCovered(listing, sources: [aggregator, otherHousehold]))
    var presenter = venue; presenter.type = "presenter"
    #expect(!CoveredListing.isCovered(listing, sources: [aggregator, presenter]))
    var lowercased = listing; lowercased.room = "  brooklyn steel "
    #expect(CoveredListing.isCovered(lowercased, sources: [aggregator, venue]))
    let otherVenue = source("Other Venue", type: "venue", household: household)
    var venueListing = listing; venueListing.sourceID = otherVenue.id
    #expect(!CoveredListing.isCovered(venueListing, sources: [otherVenue, venue]))
  }

  private func source(_ name: String, type: String, household: UUID, mode: SourceMode = .manual, retiredAt: Date? = nil) -> Source {
    Source(id: UUID(), householdID: household, registryID: name, name: name, type: type, priority: "core", area: "NYC", mode: mode,
      method: "manual", listingURL: "https://example.com", registeredHosts: "[]", cadence: "weekly", retiredAt: retiredAt)
  }
}
