import BrightLightsSchema
import Foundation
import Testing
@testable import BrightLights

@MainActor
struct AppRouterTests {
  @Test func listsFollowsPlacesInSidebarAndIsLastTab() {
    #expect(AppScreen.sidebarOrder.firstIndex(of: .lists) == AppScreen.sidebarOrder.firstIndex(of: .places)! + 1)
    #expect(AppScreen.tabOrder.last == .lists)
  }

  @Test func openingListSelectsListsAndSetsItsNavigationPath() {
    let router = AppRouter(browserModel: BrowserModel())
    let listID = UUID()

    router.openList(listID)

    #expect(router.selection == .lists)
    #expect(router.listsPath == [.list(listID)])
  }

  @Test func openingListAlreadyOnTopLeavesThePathAlone() {
    let router = AppRouter(browserModel: BrowserModel())
    let listID = UUID()
    router.listsPath = [.list(listID)]

    router.openList(listID)

    #expect(router.listsPath == [.list(listID)])
  }

  @Test func openingListAlreadyOnTopFromAnotherScreenSelectsLists() {
    let router = AppRouter(browserModel: BrowserModel())
    let listID = UUID()
    router.listsPath = [.list(listID)]
    router.selection = .places

    router.openList(listID)

    #expect(router.selection == .lists)
    #expect(router.listsPath == [.list(listID)])
  }

  @Test func openingLensAlreadyOnTopLeavesThePathAndSelectsLists() {
    let router = AppRouter(browserModel: BrowserModel())
    let lensID = UUID()
    router.listsPath = [.lens(lensID, startsInEditMode: false)]
    router.selection = .places

    router.openLens(lensID)

    #expect(router.selection == .lists)
    #expect(router.listsPath == [.lens(lensID, startsInEditMode: false)])
  }

  @Test func leavingPushedPathsClearsThemBeforeRegularWidthSelectionChanges() {
    let router = regularRouter()
    let sourceID = UUID()
    let listID = UUID()

    router.selection = .new
    router.newPath = [sourceID]
    router.selection = .settings
    #expect(router.newPath.isEmpty)

    router.selection = .lists
    router.listsPath = [.list(listID)]
    router.selection = .settings
    #expect(router.listsPath.isEmpty)
  }

  @Test func leavingPushedPathsPreservesThemOnCompactWidth() {
    let router = AppRouter(browserModel: BrowserModel())
    let sourceID = UUID()
    let listID = UUID()

    router.selection = .new
    router.newPath = [sourceID]
    router.selection = .settings
    #expect(router.newPath == [sourceID])

    router.selection = .lists
    router.listsPath = [.list(listID)]
    router.selection = .settings
    #expect(router.listsPath == [.list(listID)])
  }

  @Test func storedSourcesSelectionRestoresAsSettings() {
    #expect(AppScreen.restoring("sources") == .settings)
    #expect(AppScreen.restoring("settings") == .settings)
    #expect(AppScreen.restoring("unknown") == nil)
  }

  @Test func openingSourceCollapsesSidebarOnRegularWidth() {
    let router = regularRouter()

    router.capture(source())

    #expect(router.selection == .capture)
    #expect(router.columnVisibility == .detailOnly)
  }

  @Test func openingTicketURLCollapsesSidebarOnRegularWidth() {
    let router = regularRouter()

    router.capture(ticketURL)

    #expect(router.selection == .capture)
    #expect(router.columnVisibility == .detailOnly)
  }

  @Test func followingLinkFromEmptyPageCollapsesSidebarOnRegularWidth() {
    let router = regularRouter()

    router.pageDidNavigate(from: nil, to: pageURL)

    #expect(router.columnVisibility == .detailOnly)
  }

  @Test func followingLinkBetweenPagesLeavesSidebarChoiceAlone() {
    let router = regularRouter()
    router.columnVisibility = .all

    router.pageDidNavigate(from: pageURL, to: ticketURL)

    #expect(router.columnVisibility == .all)
  }

  @Test(arguments: CompactCapturePath.allCases)
  func capturePathsLeaveSidebarAloneOnCompactWidth(_ path: CompactCapturePath) {
    let router = AppRouter(browserModel: BrowserModel())
    router.setRegularWidth(false)

    switch path {
    case .source:
      router.capture(source())
    case .ticketURL:
      router.capture(ticketURL)
    case .emptyPageNavigation:
      router.pageDidNavigate(from: nil, to: pageURL)
    }

    #expect(router.columnVisibility == .all)
  }

  @Test func sourceSelectionHidesPanelAndScreeningShowsIt() {
    let router = regularRouter()

    router.selectSource(source())
    #expect(!router.inspectorPresented)

    router.showScreeningPanel()
    #expect(router.inspectorPresented)

    router.capture(ticketURL)
    #expect(router.inspectorPresented)
  }

  @Test func duePanelDefaultIsSetOnlyOnceOnRegularWidth() {
    let router = AppRouter(browserModel: BrowserModel())

    router.setRegularWidth(true)
    #expect(router.inspectorPresented)

    router.setRegularWidth(false)
    #expect(!router.inspectorPresented)

    router.setRegularWidth(true)
    #expect(!router.inspectorPresented)
  }

  private var pageURL: URL { URL(string: "https://example.com/next")! }
  private var ticketURL: URL { URL(string: "https://example.com/tickets")! }

  private func regularRouter() -> AppRouter {
    let router = AppRouter(browserModel: BrowserModel())
    router.setRegularWidth(true)
    return router
  }

  private func source() -> Source {
    Source(
      id: UUID(), householdID: UUID(), registryID: "test", name: "Test", type: "venue",
      priority: "core", area: "Brooklyn", mode: .manual, method: "html",
      listingURL: "https://example.com", registeredHosts: "[\"example.com\"]", cadence: "monthly"
    )
  }
}

enum CompactCapturePath: CaseIterable, Sendable {
  case source
  case ticketURL
  case emptyPageNavigation
}
