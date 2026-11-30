import Foundation
import BrightLightsSchema
import Testing
@testable import BrightLights

@MainActor
struct AppRouterTests {
  @Test func openingSourceCollapsesSidebarOnRegularWidth() {
    let router = AppRouter(browserModel: BrowserModel())
    router.setRegularWidth(true)

    router.capture(source())

    #expect(router.selection == .capture)
    #expect(router.columnVisibility == .detailOnly)
  }

  @Test func openingTicketURLCollapsesSidebarOnRegularWidth() {
    let router = AppRouter(browserModel: BrowserModel())
    router.setRegularWidth(true)

    router.capture(URL(string: "https://example.com/tickets")!)

    #expect(router.selection == .capture)
    #expect(router.columnVisibility == .detailOnly)
  }

  @Test func followingBrowserLinkCollapsesSidebarOnRegularWidth() {
    let router = AppRouter(browserModel: BrowserModel())
    router.setRegularWidth(true)

    router.pageDidNavigate(to: URL(string: "https://example.com/next")!)

    #expect(router.columnVisibility == .detailOnly)
  }

  @Test func captureLeavesSidebarChoiceAloneOnCompactWidth() {
    let router = AppRouter(browserModel: BrowserModel())
    router.setRegularWidth(false)

    router.capture(source())

    #expect(router.selection == .capture)
    #expect(router.columnVisibility == .all)
  }

  private func source() -> Source {
    Source(
      id: UUID(), householdID: UUID(), registryID: "test", name: "Test", type: "venue",
      priority: "core", area: "Brooklyn", mode: .manual, method: "html",
      listingURL: "https://example.com", registeredHosts: "[\"example.com\"]", cadence: "monthly"
    )
  }
}
