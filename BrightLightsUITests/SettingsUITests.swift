import XCTest

@MainActor
final class SettingsUITests: BrightLightsUITestCase {
  func testBookingCalendarPickerListsWritableCalendars() {
    checkCalendarPicker(toggle: "Booking reminders", title: "Booking calendar", row: "booking-calendar-row", includesHolidays: false)
  }

  func testBookingRemindersUseMyNewYorkCalendarWithoutPicker() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsCalendarUITest"])
    openCalendarSettings(in: app)
    let personal = app.switches["My New York calendar"]
    XCTAssertTrue(personal.waitForExistence(timeout: 10), app.debugDescription)
    if personal.value as? String == "1" { personal.switches.firstMatch.tap() }
    personal.switches.firstMatch.tap()
    XCTAssertTrue(app.navigationBars["My New York calendar"].waitForExistence(timeout: 10))
    app.buttons["Invented Home"].tap()
    let reminders = app.switches["Booking reminders"]
    XCTAssertTrue(reminders.waitForExistence(timeout: 10), app.debugDescription)
    let control = reminders.switches.firstMatch
    if reminders.value as? String == "1" { control.tap() }
    control.tap()

    let row = app.staticTexts["booking-calendar-row"]
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(row.label.contains("Invented Home"), app.debugDescription)
    XCTAssertFalse(app.navigationBars["Booking calendar"].exists, app.debugDescription)
    XCTAssertFalse(app.buttons["booking-calendar-row"].exists, app.debugDescription)
    control.tap()
    XCTAssertTrue(row.waitForNonExistence(timeout: 10), app.debugDescription)
    personal.switches.firstMatch.tap()
    XCTAssertEqual(reminders.value as? String, "0", app.debugDescription)
    XCTAssertEqual(personal.value as? String, "0", app.debugDescription)
  }

  func testReadCalendarPickerListsCalendars() {
    checkCalendarPicker(toggle: "Read from", title: "Read from", row: "read-calendar-row", includesHolidays: true)
  }

  func testMyNewYorkCalendarIsExcludedFromSharedPicker() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsCalendarUITest"])
    openCalendarSettings(in: app)
    let personal = app.switches["My New York calendar"]
    XCTAssertTrue(personal.waitForExistence(timeout: 10), app.debugDescription)
    if personal.value as? String == "1" { personal.switches.firstMatch.tap() }
    personal.switches.firstMatch.tap()
    XCTAssertTrue(app.navigationBars["My New York calendar"].waitForExistence(timeout: 10))
    app.buttons["Invented Home"].tap()
    assertCalendarRow("my-new-york-calendar-row", names: "Invented Home", in: app)
    let shared = app.switches["Read from"]
    if shared.value as? String == "1" { shared.switches.firstMatch.tap() }
    shared.switches.firstMatch.tap()
    XCTAssertTrue(app.navigationBars["Read from"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["Invented Shared"].exists)
    XCTAssertFalse(app.buttons["Invented Home"].exists)
    app.buttons["Invented Shared"].tap()
    shared.switches.firstMatch.tap()
    personal.switches.firstMatch.tap()
  }

  private func checkCalendarPicker(toggle: String, title: String, row: String, includesHolidays: Bool) {
    let app = launchSeededApp(extraArguments: ["-BrightLightsCalendarUITest"])
    openCalendarSettings(in: app)
    let control = app.switches[toggle]
    XCTAssertTrue(control.waitForExistence(timeout: 10), app.debugDescription)
    let switchControl = control.switches.firstMatch
    if control.value as? String == "1" { switchControl.tap() }
    switchControl.tap()
    XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.buttons["Invented Home"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.buttons["Invented Shared"].exists, app.debugDescription)
    XCTAssertEqual(app.buttons["Invented Holidays"].exists, includesHolidays, app.debugDescription)
    app.buttons["Invented Shared"].tap()
    XCTAssertTrue(app.navigationBars[title].waitForNonExistence(timeout: 10), app.debugDescription)
    assertCalendarRow(row, names: "Invented Shared", in: app)
    app.terminate()
    app.launch()
    openCalendarSettings(in: app)
    assertCalendarRow(row, names: "Invented Shared", in: app)
    // Off and on again offers the choice again.
    app.switches[toggle].switches.firstMatch.tap()
    XCTAssertTrue(app.buttons[row].waitForNonExistence(timeout: 10), app.debugDescription)
    app.switches[toggle].switches.firstMatch.tap()
    XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.buttons["Invented Home"].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["Invented Shared"].tap()
    XCTAssertTrue(app.navigationBars[title].waitForNonExistence(timeout: 10), app.debugDescription)
    // The chosen calendar lives in UserDefaults, which outlives this test on its simulator clone.
    app.switches[toggle].switches.firstMatch.tap()
    XCTAssertTrue(app.buttons[row].waitForNonExistence(timeout: 10), app.debugDescription)
  }

  private func assertCalendarRow(_ identifier: String, names name: String, in app: XCUIApplication) {
    let row = app.buttons[identifier]
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    let predicate = NSPredicate(format: "label CONTAINS %@", name)
    expectation(for: predicate, evaluatedWith: row)
    waitForExpectations(timeout: 10)
  }

  private func openCalendarSettings(in app: XCUIApplication) {
    selectSidebar("Settings", in: app)
    openSettingsPane("Errands and calendar", in: app)
  }

  func testLeavingNewAndListsForSettingsDoesNotCrash() {
    let app = launchSeededApp()

    for _ in 0..<2 {
      selectSidebar("Events to Review", in: app)
      XCTAssertTrue(app.staticTexts[listingTitle].waitForExistence(timeout: 10))

      selectSidebar("Settings", in: app)
      openSettingsAndRelaunch(in: app)
    }

    for _ in 0..<2 {
      selectSidebar("Lists", in: app)
      let list = app.staticTexts[listTitle]
      XCTAssertTrue(list.waitForExistence(timeout: 10))
      list.tap()
      XCTAssertTrue(app.navigationBars[listTitle].waitForExistence(timeout: 10))

      selectSidebar("Settings", in: app)
      openSettingsAndRelaunch(in: app)
    }
  }

  func testPlaceKindRepairIsReachableFromSettings() {
    let app = launchSeededApp()
    selectSidebar("Settings", in: app)
    openSettingsPane("About and debug", in: app)
    let link = app.buttons["Places saved as Other"]
    for _ in 0..<8 where !link.isHittable { app.swipeUp() }
    XCTAssertTrue(link.waitForExistence(timeout: 10), app.debugDescription)
    link.tap()
    XCTAssertTrue(app.navigationBars["Places saved as Other"].waitForExistence(timeout: 10), app.debugDescription)
  }

  func testSettingsContainsSources() {
    let app = launchSeededApp()
    selectSidebar("Settings", in: app)
    XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), app.debugDescription)
    openSettingsPane("Sources and checking", in: app)
    app.buttons["Sources"].tap()
    XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 10), app.debugDescription)
  }

  func testSettingsPanesOpenAndModelKeyIsReachable() {
    let app = launchSeededApp()
    selectSidebar("Settings", in: app)
    XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
    let panes = ["Sources and checking", "Household", "Taste and labels", "Errands and calendar", "Model",
      "Chat access", "About and debug"]
    for pane in panes {
      let row = app.descendants(matching: .any)["settings-pane-\(pane)"].firstMatch
      for _ in panes {
        if row.isHittable { break }
        app.swipeUp()
      }
      XCTAssertTrue(row.isHittable, "Missing pane: \(pane)")
      row.tap()
      XCTAssertTrue(app.navigationBars[pane].waitForExistence(timeout: 10), app.debugDescription)
      if pane == "Model" {
        let key = app.secureTextFields["settings-model-key"]
        for _ in panes {
          if key.isHittable { break }
          app.swipeUp()
        }
        XCTAssertTrue(key.isHittable, app.debugDescription)
      }
      app.navigationBars[pane].buttons.firstMatch.tap()
      XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
    }
  }

  func testCapturePagesInSourceSettingsCanBeRenamedAndDeleted() {
    let app = launchSeededApp()
    selectSidebar("Settings", in: app)
    openSettingsPane("Sources and checking", in: app)
    app.buttons["Sources"].tap()
    XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 10), app.debugDescription)
    let source = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fictional Settings Test Source")).firstMatch
    for _ in 0..<8 where !source.exists { app.swipeUp() }
    XCTAssertTrue(source.waitForExistence(timeout: 10), app.debugDescription)
    source.tap()
    XCTAssertTrue(app.navigationBars["Fictional Settings Test Source"].waitForExistence(timeout: 10), app.debugDescription)

    let recommended = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fictional Recommended Page")).firstMatch
    let popular = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fictional Popular Page")).firstMatch
    for _ in 0..<12 where !recommended.exists { app.swipeUp() }
    XCTAssertTrue(recommended.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(popular.exists, app.debugDescription)
    XCTAssertLessThan(recommended.frame.minY, popular.frame.minY, app.debugDescription)

    recommended.tap()
    let title = app.alerts["Rename capture page"].textFields["Title"]
    XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
    title.tap()
    let currentTitle = title.value as? String ?? ""
    title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: currentTitle.count))
    title.typeText("Fictional Renamed Page")
    app.alerts.buttons["Save"].tap()
    let renamed = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fictional Renamed Page")).firstMatch
    XCTAssertTrue(renamed.waitForExistence(timeout: 10), app.debugDescription)

    popular.swipeLeft()
    let delete = app.buttons["Delete"].firstMatch
    XCTAssertTrue(delete.waitForExistence(timeout: 5), app.debugDescription)
    delete.tap()
    XCTAssertTrue(popular.waitForNonExistence(timeout: 10), app.debugDescription)
  }

  func testCapturePagesCanBeAddedFromAURLInSourceSettings() {
    let app = launchSeededApp()
    selectSidebar("Settings", in: app)
    openSettingsPane("Sources and checking", in: app)
    app.buttons["Sources"].tap()
    let source = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fictional Settings Test Source")).firstMatch
    for _ in 0..<8 where !source.exists { app.swipeUp() }
    XCTAssertTrue(source.waitForExistence(timeout: 10), app.debugDescription)
    source.tap()
    XCTAssertTrue(app.navigationBars["Fictional Settings Test Source"].waitForExistence(timeout: 10), app.debugDescription)

    let footer = app.staticTexts.matching(NSPredicate(
      format: "label == %@",
      "MultiCapture opens these pages in order, scrolls each until no more shows load, and reads them. Review then covers them all. For a list split over numbered pages, add each page."
    )).firstMatch
    for _ in 0..<12 where !footer.exists { app.swipeUp() }
    XCTAssertTrue(footer.waitForExistence(timeout: 5), app.debugDescription)

    app.buttons["Add a URL…"].tap()
    let urlField = app.alerts["Add a URL…"].textFields["URL"]
    XCTAssertTrue(urlField.waitForExistence(timeout: 5), app.debugDescription)
    urlField.tap()
    urlField.typeText("https://example.com/shows/fictional-new")
    app.alerts.buttons["Add"].tap()
    let added = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "/shows/fictional-new")).firstMatch
    XCTAssertTrue(added.waitForExistence(timeout: 10), app.debugDescription)

    app.buttons["Add a URL…"].tap()
    let secondURLField = app.alerts["Add a URL…"].textFields["URL"]
    XCTAssertTrue(secondURLField.waitForExistence(timeout: 5), app.debugDescription)
    secondURLField.tap()
    secondURLField.typeText("https://example.com/shows/fictional-later")
    app.alerts.buttons["Add"].tap()
    let later = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "/shows/fictional-later")).firstMatch
    XCTAssertTrue(later.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(added.exists, app.debugDescription)
    XCTAssertLessThan(added.frame.minY, later.frame.minY, app.debugDescription)

    app.buttons["Add a URL…"].tap()
    let invalidURLField = app.alerts["Add a URL…"].textFields["URL"]
    XCTAssertTrue(invalidURLField.waitForExistence(timeout: 5), app.debugDescription)
    invalidURLField.tap()
    invalidURLField.typeText("https://other.example/unregistered-page")
    app.alerts.buttons["Add"].tap()
    XCTAssertTrue(app.alerts["Couldn't add capture page"].waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(app.staticTexts["Use a page on example.com."].exists, app.debugDescription)
    app.alerts.buttons["OK"].tap()
    XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "/unregistered-page")).firstMatch.exists)
  }

  func testLabelsSettingsAddsLooseLabelAndOpensEditableLabelPage() {
    let app = launchResponsivenessApp()
    openLabelsSettings(in: app)
    XCTAssertTrue(app.buttons["Add facet"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.buttons["Edit"].exists, app.debugDescription)
    attachScreenshot("Labels before edits on iPhone", from: app)

    app.buttons["Add facet"].tap()
    let facetPrompt = app.alerts["New facet"]
    XCTAssertTrue(facetPrompt.waitForExistence(timeout: 10), app.debugDescription)
    facetPrompt.buttons["Cancel"].tap()
    app.buttons["Edit"].tap()
    XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["Done"].tap()

    for _ in 0..<3 { app.swipeUp() }
    let addLooseLabel = app.buttons["Add loose label"]
    XCTAssertTrue(addLooseLabel.waitForExistence(timeout: 10), app.debugDescription)
    addLooseLabel.tap()
    let loosePrompt = app.alerts["New loose label"]
    XCTAssertTrue(loosePrompt.waitForExistence(timeout: 10), app.debugDescription)
    loosePrompt.textFields.firstMatch.tap()
    loosePrompt.textFields.firstMatch.typeText("takeout")
    loosePrompt.buttons["Add"].tap()
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "takeout")).firstMatch
      .waitForExistence(timeout: 10), app.debugDescription)

    for _ in 0..<3 { app.swipeUp() }
    let labelRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sichuan")).firstMatch
    XCTAssertTrue(labelRow.waitForExistence(timeout: 10), app.debugDescription)
    let originalRowLabel = labelRow.label
    let originalCount = originalRowLabel.components(separatedBy: ",").last?.trimmingCharacters(in: .whitespaces)
    labelRow.tap()
    XCTAssertTrue(app.navigationBars["Sichuan"].waitForExistence(timeout: 10), app.debugDescription)
    attachScreenshot("Label detail before rename", from: app)

    let name = app.textFields["label-detail-name"]
    XCTAssertTrue(name.waitForExistence(timeout: 10), app.debugDescription)
    name.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
    let current = name.value as? String ?? ""
    name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
    name.typeText("Szechuan")
    name.typeText("\n")
    XCTAssertTrue(app.navigationBars["Sichuan"].waitForNonExistence(timeout: 2), app.debugDescription)
    XCTAssertTrue(app.navigationBars["Szechuan"].waitForExistence(timeout: 10), app.debugDescription)

    let facetPicker = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Facet")).firstMatch
    XCTAssertTrue(facetPicker.waitForExistence(timeout: 10), app.debugDescription)
    facetPicker.tap()
    app.buttons["Loose"].tap()
    attachScreenshot("Label detail after rename and move", from: app)
    // Settings is a sidebar root now, so the bar's first button is the sidebar toggle, not Back.
    app.navigationBars["Szechuan"].buttons["BackButton"].tap()

    for _ in 0..<3 { app.swipeUp() }
    let renamed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Szechuan")).firstMatch
    XCTAssertTrue(renamed.waitForExistence(timeout: 10), app.debugDescription)
    if let originalCount, !originalCount.isEmpty {
      XCTAssertTrue(renamed.label.contains(originalCount), "Place count changed: \(originalRowLabel) → \(renamed.label)")
    }
    attachScreenshot("Labels after edits on iPhone", from: app)
    let looseHeader = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Loose")).firstMatch
    XCTAssertTrue(looseHeader.waitForExistence(timeout: 10), app.debugDescription)
    let takeout = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "takeout")).firstMatch
    XCTAssertTrue(takeout.exists, app.debugDescription)
    XCTAssertGreaterThan(takeout.frame.minY, looseHeader.frame.minY, "takeout isn't under Loose")
    XCTAssertGreaterThan(renamed.frame.minY, looseHeader.frame.minY, "Szechuan isn't under Loose")
  }

}
