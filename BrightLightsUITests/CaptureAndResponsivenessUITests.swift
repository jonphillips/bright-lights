import XCTest

@MainActor
final class CaptureAndResponsivenessUITests: BrightLightsUITestCase {
  func testCaptureReviewAllOpensOneScreenAndDoneClearsIt() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsOneReviewUITest"])
    let reviewScreen = app.collectionViews["Sidebar"].cells.containing(.staticText, identifier: "Events to Review")
      .firstMatch
    XCTAssertTrue(reviewScreen.waitForExistence(timeout: 10), app.debugDescription)
    let badge = reviewScreen.staticTexts["2"]
    XCTAssertTrue(badge.waitForExistence(timeout: 10), app.debugDescription)
    selectSidebar("Capture", in: app)
    let review = app.buttons["capture-review-all"].firstMatch
    XCTAssertTrue(review.waitForExistence(timeout: 10), app.debugDescription)
    review.tap()
    let first = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fictional First Review Show")).firstMatch
    let second = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fictional Second Review Show")).firstMatch
    XCTAssertTrue(first.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(second.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(first.label.contains("Fictional First Review Source"))
    XCTAssertTrue(second.label.contains("Fictional Second Review Source"))
    first.tap()
    app.buttons["Keep 1 · Clear 1"].tap()
    XCTAssertTrue(app.staticTexts["Nothing new"].waitForExistence(timeout: 10), app.debugDescription)
    showSidebarIfHidden(in: app)
    XCTAssertTrue(badge.waitForNonExistence(timeout: 10), app.debugDescription)
  }

  func testCaptureNextWalksEachDueSourceOnce() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsOneReviewUITest"])
    selectSidebar("Capture", in: app)
    let start = app.buttons["capture-summary-start-round"]
    XCTAssertTrue(start.waitForExistence(timeout: 10), app.debugDescription)
    let summary = app.descendants(matching: .any)["capture-summary"].firstMatch
    XCTAssertTrue(summary.buttons["Review 2"].exists, app.debugDescription)
    start.tap()
    let next = app.buttons["capture-next"].firstMatch
    XCTAssertTrue(next.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(next.label, "Next: Fictional Second Review Source", app.debugDescription)
    next.tap()
    XCTAssertEqual(next.label, "Next: Fictional Third Review Source", app.debugDescription)
    next.tap()
    XCTAssertEqual(next.label, "Round done", app.debugDescription)
    XCTAssertTrue(next.isEnabled)
    next.tap()
    XCTAssertFalse(next.isEnabled)
    let showSources = app.buttons["Show sources due"]
    if showSources.exists { showSources.tap() }
    for index in 0..<3 {
      let row = app.buttons["capture-source-fictional-review-\(index)"].firstMatch
      revealInDetailPane(row, in: app)
      XCTAssertTrue(row.label.contains("Up to date"), app.debugDescription)
    }
  }

  func testCaptureKeepsTheSourceBarAfterLeavingAndReturning() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsOneReviewUITest"])
    selectSidebar("Capture", in: app)
    let start = app.buttons["capture-summary-start-round"]
    XCTAssertTrue(start.waitForExistence(timeout: 10), app.debugDescription)
    start.tap()
    XCTAssertTrue(app.buttons["capture-next"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    showSidebarIfHidden(in: app)
    selectSidebar("Events to Review", in: app)
    selectSidebar("Capture", in: app)
    XCTAssertTrue(app.buttons["capture-next"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(app.buttons["capture-start-round"].exists, app.debugDescription)
  }

  func testCaptureAndSettingsDescribeEverySource() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsEverySourceUITest"])
    selectSidebar("Capture", in: app)
    XCTAssertTrue(app.staticTexts["Needs you"].waitForExistence(timeout: 10))
    let manual = app.buttons["capture-source-fictional-every-source-701"].firstMatch
    revealInDetailPane(manual, in: app)
    XCTAssertTrue(manual.label.contains("Up to date"))
    XCTAssertTrue(app.staticTexts["Up to date"].exists)
    let header = app.staticTexts["capture-mini-header"].firstMatch
    revealInDetailPane(header, in: app)
    XCTAssertTrue(header.label.hasPrefix("The mini reads these ·"))
    for suffix in ["702", "703"] {
      let row = app.buttons["capture-source-fictional-every-source-\(suffix)"].firstMatch
      revealInDetailPane(row, in: app)
      XCTAssertFalse(row.label.contains("The mini reads this · nightly"))
      XCTAssertTrue(row.label.contains("1 show through"))
    }

    selectSidebar("Settings", in: app)
    openSettingsPane("Sources and checking", in: app)
    app.buttons["Sources"].tap()
    XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 10), app.debugDescription)
    revealInDetailPane(app.staticTexts["Fictional Mini Alpha"].firstMatch, in: app)
    XCTAssertTrue(app.staticTexts["✓ The mini reads this · nightly"].exists, app.debugDescription)
    revealInDetailPane(app.staticTexts["Fictional Mini Beta"].firstMatch, in: app)
    // A leading "The" doesn't file: Alto sits between Alpha and Beta, not after them.
    let filed = ["Fictional Mini Alpha", "The Fictional Mini Alto", "Fictional Mini Beta"]
      .map { app.staticTexts[$0].firstMatch }
    XCTAssertTrue(filed.allSatisfy(\.isHittable), app.debugDescription)
    XCTAssertLessThan(filed[0].frame.minY, filed[1].frame.minY, app.debugDescription)
    XCTAssertLessThan(filed[1].frame.minY, filed[2].frame.minY, app.debugDescription)
    revealInDetailPane(app.staticTexts["Fictional Current Manual"].firstMatch, in: app)
  }

  func testCaptureCurrentSourceActionsOpenSettings() {
    let app = launchSeededApp()
    selectSidebar("Capture", in: app)
    XCTAssertFalse(app.buttons["Source actions"].exists, app.debugDescription)
    // Capture's row, not Settings → Sources' row for the same source, which stays in the hierarchy.
    let source = app.buttons["capture-source-fictional-settings-ui-test"].firstMatch
    revealInDetailPane(source, in: app)
    source.tap()

    let settings = app.buttons["Fictional Settings Test Source actions"]
    XCTAssertTrue(settings.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(app.buttons["capture-page"].exists, app.debugDescription)
    XCTAssertTrue(app.buttons["capture-multi"].exists, app.debugDescription)
    settings.tap()
    app.buttons["Source settings…"].tap()
    XCTAssertTrue(app.navigationBars["Fictional Settings Test Source"].waitForExistence(timeout: 10), app.debugDescription)
    for _ in 0..<12 where !app.staticTexts["Add the page you're on"].exists { app.swipeUp() }
    XCTAssertTrue(app.staticTexts["Add the page you're on"].exists, app.debugDescription)
    XCTAssertTrue(app.buttons["Done"].exists, app.debugDescription)
  }

  func testDeletingTwoCapturePagesKeepsOnlyTheThird() {
    let app = launchSeededApp()
    selectSidebar("Capture", in: app)
    let source = app.buttons["capture-source-fictional-settings-ui-test"].firstMatch
    revealInDetailPane(source, in: app)
    source.tap()
    let actions = app.buttons["Fictional Settings Test Source actions"]
    XCTAssertTrue(actions.waitForExistence(timeout: 5))
    actions.tap()
    app.buttons["Source settings…"].tap()
    XCTAssertTrue(app.navigationBars["Fictional Settings Test Source"].waitForExistence(timeout: 10))
    func row(_ title: String) -> XCUIElement {
      app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
    }
    let first = row("Fictional Recommended Page")
    let second = row("Fictional Popular Page")
    let third = row("Fictional Upcoming Page")
    for _ in 0..<12 where !first.exists { app.swipeUp() }
    XCTAssertTrue(first.waitForExistence(timeout: 10))
    first.swipeLeft()
    app.buttons["Delete"].firstMatch.tap()
    second.swipeLeft()
    app.buttons["Delete"].firstMatch.tap()
    XCTAssertTrue(third.waitForExistence(timeout: 10))
    XCTAssertFalse(first.exists)
    XCTAssertFalse(second.exists)
    XCTAssertTrue(app.buttons["Done"].exists)
  }

  func testAddingThisPageToMultiCaptureReportsThePageCount() {
    let app = launchSeededApp()
    selectSidebar("Capture", in: app)
    let source = app.buttons["capture-source-fictional-settings-ui-test"].firstMatch
    revealInDetailPane(source, in: app)
    source.tap()
    let actions = app.buttons["Fictional Settings Test Source actions"]
    XCTAssertTrue(actions.waitForExistence(timeout: 5), app.debugDescription)
    actions.tap()
    let add = app.buttons["Add this page to MultiCapture"]
    XCTAssertTrue(add.waitForExistence(timeout: 10), app.debugDescription)
    add.tap()
    let report = app.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS %@", "Added to Fictional Settings Test Source · 4 pages"
    )).firstMatch
    XCTAssertTrue(report.waitForExistence(timeout: 10), app.debugDescription)
  }

  func testCaptureSourceWithoutPagesShowsCapture() {
    let app = launchSeededApp()
    selectSidebar("Capture", in: app)
    let start = app.buttons["capture-start-round"].firstMatch
    if !start.exists { app.buttons["Hide sources due"].tap(); app.buttons["Show sources due"].tap() }
    XCTAssertTrue(start.waitForExistence(timeout: 10), app.debugDescription)
    start.tap()
    XCTAssertTrue(app.buttons["capture-page"].waitForExistence(timeout: 10), app.debugDescription)
  }

  func testResponsivenessAssignsFiveLabelsWithMapBehindDetail() {
    let app = launchResponsivenessApp()
    selectSidebar("Places", in: app)
    openResponsivenessPlace(in: app)
    let detail = app.descendants(matching: .any)["place-detail-sheet"]
    for _ in 0..<3 { detail.swipeUp() }
    let addLabel = app.buttons["Add label"]
    XCTAssertTrue(addLabel.waitForExistence(timeout: 10))
    addLabel.tap()
    XCTAssertTrue(app.navigationBars["Labels"].waitForExistence(timeout: 10))
    attachScreenshot("Labels picker on iPad", from: app)

    let picker = app.collectionViews["label-picker"]
    for number in 2...6 {
      let label = app.buttons["Cuisine \(number)"]
      for _ in 0..<5 where !label.isHittable { picker.swipeUp() }
      XCTAssertTrue(label.waitForExistence(timeout: 10), app.debugDescription)
      label.tap()
    }
    app.navigationBars["Labels"].buttons["Done"].tap()
    XCTAssertTrue(addLabel.waitForExistence(timeout: 10))
  }

  func testResponsivenessEditsPicturesWithMapBehindDetail() {
    let app = launchResponsivenessApp()
    selectSidebar("Places", in: app)
    openResponsivenessPlace(in: app)
    let detail = app.descendants(matching: .any)["place-detail-sheet"]
    for _ in 0..<4 { detail.swipeUp() }

    let first = app.buttons["place-image-row-00000000-0000-4000-8000-000000002000"]
    let second = app.buttons["place-image-row-00000000-0000-4000-8000-000000002001"]
    let third = app.buttons["place-image-row-00000000-0000-4000-8000-000000002002"]
    XCTAssertTrue(third.waitForExistence(timeout: 10))
    second.tap()
    XCTAssertTrue(app.staticTexts["Cover"].waitForExistence(timeout: 10))

    third.press(forDuration: 1, thenDragTo: second)
    XCTAssertTrue(second.waitForExistence(timeout: 10))
    first.swipeLeft()
    let remove = app.buttons["Remove"].firstMatch
    XCTAssertTrue(remove.waitForExistence(timeout: 10))
    remove.tap()
    XCTAssertTrue(first.waitForNonExistence(timeout: 10))
  }

}
