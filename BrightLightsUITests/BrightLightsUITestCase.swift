import XCTest

@MainActor
class BrightLightsUITestCase: XCTestCase {
  let listingTitle = "Fictional Navigation Test Listing"
  let listTitle = "Fictional Navigation Test List"
  let mapPlaceTitle = "Fictional Map Test Place"
  let otherPlaceTitle = "Fictional Other Test Place"
  let secondListTitle = "Fictional Navigation Test List B"
  let secondLensTitle = "Fictional Navigation Test Lens B"
  let testListID = "00000000-0000-4000-8000-000000000096"
  let testPlaceID = "00000000-0000-4000-8000-000000000097"
  let responsivenessPlaceID = "00000000-0000-4000-8000-000000000200"

  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  override func setUp() async throws {
    try await super.setUp()
    await MainActor.run { XCUIDevice.shared.orientation = .portrait }
  }

  func markPlaceLater(in app: XCUIApplication) {
    app.buttons["Been"].tap()
    XCTAssertTrue(app.buttons["Later"].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["Later"].tap()
  }

  func openPlaceFromCard(in app: XCUIApplication) {
    assertPlaceSheetStaysOpen(mapPlaceTitle, in: app)
  }

  func openListFromPlaceDetail(in app: XCUIApplication) {
    app.swipeUp()
    app.swipeUp()
    let badge = app.buttons["place-list-badge-\(testListID)"]
    XCTAssertTrue(badge.waitForExistence(timeout: 10), app.debugDescription)
    badge.tap()
    XCTAssertTrue(app.descendants(matching: .any)["list-column-title"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(app.state, .runningForeground)
  }

  func returnToListsAndOpenSecondList(in app: XCUIApplication) {
    app.navigationBars.buttons["BackButton"].tap()
    XCTAssertTrue(app.navigationBars["Lists"].waitForExistence(timeout: 10), app.debugDescription)
    app.staticTexts[secondListTitle].tap()
    XCTAssertTrue(app.descendants(matching: .any)["list-column-title"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(app.state, .runningForeground)
  }

  func assertPlaceSheetStaysOpen(_ title: String, in app: XCUIApplication) {
    let sheet = app.descendants(matching: .any)["place-detail-sheet"]
    XCTAssertTrue(sheet.waitForExistence(timeout: 10), app.debugDescription)
    let placeTitle = sheet.staticTexts[title].firstMatch
    XCTAssertTrue(placeTitle.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(placeTitle.waitForNonExistence(timeout: 2), app.debugDescription)
  }

  func launchSeededApp(extraArguments: [String] = [], staySeedDate: Date? = nil) -> XCUIApplication {
    let app = XCUIApplication()
    if let staySeedDate { app.launchEnvironment["BRIGHT_LIGHTS_STAY_SEED_DATE"] = String(staySeedDate.timeIntervalSince1970) }
    app.launchArguments = ["-BrightLightsNavigationUITest"] + resetFilterArguments + extraArguments
    app.launch()
    return app
  }

  func launchResponsivenessApp() -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-BrightLightsResponsivenessUITest"] + resetFilterArguments
    app.launch()
    return app
  }

  func attachScreenshot(_ name: String, from app: XCUIApplication, screen: Bool = false) {
    let attachment = XCTAttachment(screenshot: screen ? XCUIScreen.main.screenshot() : app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    XCTContext.runActivity(named: name) { activity in activity.add(attachment) }
  }

  var resetFilterArguments: [String] {
    ["-brightLightsPlaceKindFilter", "all", "-brightLightsPlaceMealFilter", "any",
      "-brightLightsPlaceOpenFilter", "", "-brightLightsPlaceStandingFilter", "everything",
      "-brightLightsShowNotForUsPlaces", "NO", "-brightLightsHideOutOfSeason", "NO",
      "-brightLightsOnlyTryingForTable", "NO",
      "-brightLightsPlaceListFilter", "", "-brightLightsPlaceLabelFilter", ""]
  }

  func openResponsivenessPlace(in app: XCUIApplication) {
    let placeRow = app.buttons.matching(
      NSPredicate(format: "label BEGINSWITH %@", "Responsiveness Test Place,")
    ).firstMatch
    XCTAssertTrue(placeRow.waitForExistence(timeout: 10))
    placeRow.tap()
    let sheet = app.descendants(matching: .any)["place-detail-sheet"]
    XCTAssertTrue(sheet.waitForExistence(timeout: 10))
    XCTAssertTrue(sheet.staticTexts["Responsiveness Test Place"].waitForExistence(timeout: 10))
  }

  func showSidebarIfHidden(in app: XCUIApplication) {
    guard !app.collectionViews["Sidebar"].waitForExistence(timeout: 2) else { return }
    let toggle = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "ToggleSidebar", "Show Sidebar")).firstMatch
    XCTAssertTrue(toggle.waitForExistence(timeout: 5), app.debugDescription)
    toggle.tap()
  }

  func selectSidebar(_ title: String, in app: XCUIApplication) {
    let item = app.collectionViews["Sidebar"].cells.containing(.staticText, identifier: title).firstMatch
    if item.waitForExistence(timeout: 2) {
      item.tap()
      return
    }
    let tab = app.tabBars.buttons[title]
    if tab.exists {
      tab.tap()
      return
    }
    let more = app.tabBars.buttons["More"]
    XCTAssertTrue(more.waitForExistence(timeout: 5), "Missing sidebar or More tab for: \(title)")
    more.tap()
    let back = app.navigationBars.buttons["More"]
    if back.exists { back.tap() }
    let compactItem = app.staticTexts[title].firstMatch
    XCTAssertTrue(compactItem.waitForExistence(timeout: 5), "Missing compact tab: \(title)")
    compactItem.tap()
  }

  func revealInDetailPane(_ element: XCUIElement, in app: XCUIApplication) {
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.72))
    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.38))
    for _ in 0..<12 {
      if element.exists && element.isHittable { return }
      start.press(forDuration: 0.05, thenDragTo: end)
    }
    XCTAssertTrue(element.exists && element.isHittable, app.debugDescription)
  }

  func openSettingsPane(_ title: String, in app: XCUIApplication) {
    let row = app.descendants(matching: .any)["settings-pane-\(title)"].firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.tap()
    XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), app.debugDescription)
  }

  func openSettingsAndRelaunch(in app: XCUIApplication) {
    let settings = app.navigationBars["Settings"]
    XCTAssertTrue(settings.waitForExistence(timeout: 10), "Settings root not visible after selecting its sidebar row")
    openSettingsPane("Sources and checking", in: app)
    app.buttons["Sources"].tap()
    XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 10))
    app.terminate()
    app.launch()
    // Scene storage isn't saved when a test terminates the app, so only check that it relaunches.
    XCTAssertTrue(app.staticTexts["Events to Review"].waitForExistence(timeout: 10))
  }

  func openLabelsSettings(in app: XCUIApplication) {
    selectSidebar("Settings", in: app)
    XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), app.debugDescription)
    openSettingsPane("Taste and labels", in: app)
    let labels = app.buttons["Labels"]
    XCTAssertTrue(labels.waitForExistence(timeout: 10), app.debugDescription)
    labels.tap()
    XCTAssertTrue(app.navigationBars["Labels"].waitForExistence(timeout: 10), app.debugDescription)
  }
}
