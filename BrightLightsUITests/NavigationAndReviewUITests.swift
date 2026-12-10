import XCTest

@MainActor
final class NavigationAndReviewUITests: XCTestCase {
  private let sourceTitle = "Fictional Navigation Test Source"
  private let listingTitle = "Fictional Navigation Test Listing"
  private let listTitle = "Fictional Navigation Test List"
  private let mapPlaceTitle = "Fictional Map Test Place"
  private let secondListTitle = "Fictional Navigation Test List B"
  private let secondLensTitle = "Fictional Navigation Test Lens B"

  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  func testLeavingNewAndListsForSettingsDoesNotCrash() {
    let app = launchSeededApp()

    for _ in 0..<10 {
      selectSidebar("Events to Review", in: app)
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

  func testOneGalleryTapOpensOnlyTheSelectedListAndLens() {
    let app = launchSeededApp()
    selectSidebar("Lists", in: app)

    app.staticTexts[secondListTitle].tap()
    XCTAssertTrue(app.navigationBars[secondListTitle].waitForExistence(timeout: 10), app.debugDescription)
    app.navigationBars.buttons["BackButton"].tap()
    XCTAssertTrue(app.navigationBars["Lists"].waitForExistence(timeout: 10), app.debugDescription)

    app.staticTexts[secondLensTitle].tap()
    XCTAssertTrue(app.navigationBars[secondLensTitle].waitForExistence(timeout: 10), app.debugDescription)
    app.navigationBars.buttons["BackButton"].tap()
    XCTAssertTrue(app.navigationBars["Lists"].waitForExistence(timeout: 10), app.debugDescription)
  }

  func testOpeningAListMembershipWaitsForPlaceDetailToDismiss() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsNavigationCrashTest"])
    selectSidebar("Lists", in: app)
    app.staticTexts[listTitle].tap()
    XCTAssertTrue(app.navigationBars[listTitle].waitForExistence(timeout: 10), app.debugDescription)

    app.buttons["Been"].tap()
    XCTAssertTrue(app.buttons["Later"].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["Later"].tap()
    app.staticTexts[mapPlaceTitle].tap()
    XCTAssertTrue(app.buttons["Open place"].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["Open place"].tap()
    XCTAssertTrue(app.staticTexts[mapPlaceTitle].waitForExistence(timeout: 10), app.debugDescription)
    app.swipeUp()
    app.swipeUp()
    // On the iPad sheet, this normalized point is the visible list-membership badge.
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).tap()
    let remainingPlaceTitles = app.staticTexts.matching(NSPredicate(format: "label == %@", mapPlaceTitle)).count
    XCTAssertEqual(remainingPlaceTitles, 1, app.debugDescription)
    XCTAssertEqual(app.state, .runningForeground)
  }

  func testListMapCardOpensPlaceAndStaysOpen() {
    let app = launchSeededApp()
    selectSidebar("Lists", in: app)
    app.staticTexts[listTitle].tap()

    let map = app.maps.firstMatch
    XCTAssertTrue(map.waitForExistence(timeout: 10), app.debugDescription)
    let pin = app.buttons["lists-map-pin-00000000-0000-4000-8000-000000000097"]
    XCTAssertTrue(pin.waitForExistence(timeout: 10), app.debugDescription)
    pin.tap()
    let openPlace = app.buttons["Open place"]
    XCTAssertTrue(openPlace.waitForExistence(timeout: 10), app.debugDescription)
    openPlace.tap()
    XCTAssertTrue(app.staticTexts[mapPlaceTitle].waitForExistence(timeout: 10), app.debugDescription)
    let placeTitleCount = app.staticTexts.matching(NSPredicate(format: "label == %@", mapPlaceTitle)).count
    XCTAssertGreaterThanOrEqual(placeTitleCount, 2, app.debugDescription)

    app.coordinate(withNormalizedOffset: CGVector(dx: 0.26, dy: 0.285)).tap()
    pin.tap()
    XCTAssertTrue(openPlace.waitForExistence(timeout: 10), app.debugDescription)
  }

  func testListRowCardOpensPlaceAndStaysOpen() {
    let app = launchSeededApp()
    selectSidebar("Lists", in: app)
    app.staticTexts[listTitle].tap()
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", mapPlaceTitle)).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.tap()
    XCTAssertTrue(app.buttons["Open place"].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["Open place"].tap()
    XCTAssertTrue(app.staticTexts[mapPlaceTitle].waitForExistence(timeout: 10), app.debugDescription)
  }

  func testPlaceMapPinOpensAndReopensItsCard() {
    let app = launchSeededApp()
    selectSidebar("Places", in: app)

    let map = app.maps.firstMatch
    XCTAssertTrue(map.waitForExistence(timeout: 10), app.debugDescription)
    let pin = map.otherElements.matching(
      NSPredicate(format: "identifier == 'VKPointFeature' AND label CONTAINS %@", mapPlaceTitle)
    ).firstMatch
    XCTAssertTrue(pin.waitForExistence(timeout: 10), app.debugDescription)
    pin.tap()

    let openPlace = app.buttons["Open place"]
    XCTAssertTrue(openPlace.waitForExistence(timeout: 10), app.debugDescription)
    openPlace.tap()
    XCTAssertTrue(app.staticTexts[mapPlaceTitle].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["Done"].tap()

    let selectedPin = app.buttons["places-map-selected-pin-00000000-0000-4000-8000-000000000097"]
    XCTAssertTrue(selectedPin.waitForExistence(timeout: 10), app.debugDescription)
    selectedPin.tap()
    XCTAssertTrue(openPlace.waitForExistence(timeout: 10), app.debugDescription)
  }

  private func launchSeededApp(extraArguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-BrightLightsNavigationUITest"] + extraArguments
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
    XCTAssertTrue(app.staticTexts["Events to Review"].waitForExistence(timeout: 10))
  }
}
