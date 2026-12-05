import XCTest

@MainActor
final class NavigationAndReviewUITests: XCTestCase {
  private let sourceTitle = "Fictional Navigation Test Source"
  private let listingTitle = "Fictional Navigation Test Listing"
  private let listTitle = "Fictional Navigation Test List"

  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  func testLeavingNewAndListsForSettingsDoesNotCrash() {
    let app = launchSeededApp()

    for _ in 0..<10 {
      selectSidebar("New", in: app)
      let source = app.staticTexts[sourceTitle]
      XCTAssertTrue(source.waitForExistence(timeout: 10))
      source.tap()
      XCTAssertTrue(app.staticTexts[listingTitle].waitForExistence(timeout: 10))

      selectSidebar("Sources", in: app)
      openSettingsAndRelaunch(in: app)
    }

    for _ in 0..<10 {
      selectSidebar("Lists", in: app)
      let list = app.staticTexts[listTitle]
      XCTAssertTrue(list.waitForExistence(timeout: 10))
      list.tap()
      XCTAssertTrue(app.navigationBars[listTitle].waitForExistence(timeout: 10))

      selectSidebar("Sources", in: app)
      openSettingsAndRelaunch(in: app)
    }
  }

  private func launchSeededApp() -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-BrightLightsNavigationUITest"]
    app.launch()
    return app
  }

  private func selectSidebar(_ title: String, in app: XCUIApplication) {
    let item = app.staticTexts[title]
    XCTAssertTrue(item.waitForExistence(timeout: 10), "Missing sidebar item: \(title)")
    item.tap()
  }

  private func openSettingsAndRelaunch(in app: XCUIApplication) {
    let sources = app.navigationBars["Sources"]
    XCTAssertTrue(sources.waitForExistence(timeout: 10), "Sources root not visible after selecting its sidebar row")
    let settings = app.buttons["Sources.Settings"]
    XCTAssertTrue(settings.waitForExistence(timeout: 10), app.debugDescription)
    settings.tap()

    let title = app.navigationBars["Settings"]
    XCTAssertTrue(title.waitForExistence(timeout: 10))
    app.terminate()
    app.launch()
    XCTAssertTrue(app.staticTexts["New"].waitForExistence(timeout: 10))
  }
}
