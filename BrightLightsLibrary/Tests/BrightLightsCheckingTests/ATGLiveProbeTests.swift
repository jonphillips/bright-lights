import BrightLightsExtraction
import Foundation
import Testing

@testable import BrightLightsChecking

struct ATGLiveProbeTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["BRIGHT_LIGHTS_LIVE_ATG"] == "1"))
  func liveATG() async throws {
    let client = SourceCheckClient.live
    let robots = try await client.fetch(URL(string: "https://us.atgtickets.com/robots.txt")!, false)
    print("ATG ROBOTS status=\(robots.statusCode) body=\(robots.document.prefix(6000))")
    try #require(robots.statusCode == 200)
    let rules = RobotsRules(text: robots.document)
    let listingURL = URL(string: "https://us.atgtickets.com/venues/kings-theatre-brooklyn/whats-on/")!
    try #require(rules.allows(listingURL))
    try await client.wait(.seconds(3))
    let listing = try await client.fetch(listingURL, false)
    guard listing.statusCode == 200 else {
      print("ATG LIST status=\(listing.statusCode)")
      return
    }
    let calendar = ExtractionEngine.atgEventPages(.html(listing.document), sourceURL: listing.effectiveURL, now: .now)
    #expect(calendar.complete)
    guard let url = calendar.eventPages.first?.url else {
      Issue.record("No ATG event links")
      return
    }
    guard url.host == "us.atgtickets.com", url.path.hasPrefix("/events/") else {
      Issue.record("Unexpected event URL")
      return
    }
    try #require(rules.allows(url))
    try await client.wait(.seconds(3))
    let detail = try await client.fetch(url, false)
    print("ATG DETAIL url=\(url) status=\(detail.statusCode) final=\(detail.effectiveURL)")
    #expect(detail.statusCode == 200)
    let listings = ExtractionEngine().deterministicListings(.html(detail.document), sourceURL: detail.effectiveURL,
      source: .init(id: "kings-theatre"))
    print("ATG DETAIL listings=\(listings.count) keys=\(listings.prefix(3).map(\.stableKey)) times=\(listings.prefix(3).map(\.time))")
    #expect(listings.contains { $0.stableKey == calendar.eventPages[0].stableKey(sourceID: "kings-theatre") })

  }
}
