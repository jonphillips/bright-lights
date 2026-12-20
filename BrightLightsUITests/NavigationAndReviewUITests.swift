import XCTest

@MainActor
final class NavigationAndReviewUITests: XCTestCase {
  private let listingTitle = "Fictional Navigation Test Listing"
  private let listTitle = "Fictional Navigation Test List"
  private let mapPlaceTitle = "Fictional Map Test Place"
  private let otherPlaceTitle = "Fictional Other Test Place"
  private let secondListTitle = "Fictional Navigation Test List B"
  private let secondLensTitle = "Fictional Navigation Test Lens B"
  private let testListID = "00000000-0000-4000-8000-000000000096"
  private let testPlaceID = "00000000-0000-4000-8000-000000000097"
  private let responsivenessPlaceID = "00000000-0000-4000-8000-000000000200"

  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  override func setUp() async throws {
    try await super.setUp()
    await MainActor.run { XCUIDevice.shared.orientation = .portrait }
  }

  func testWhileHereShowsAndOpensNextStay() {
    let seedDate = Date()
    let app = launchSeededApp(extraArguments: ["-BrightLightsNextStayUITest"], staySeedDate: seedDate)
    selectSidebar("While we're here", in: app)
    let nextStay = app.descendants(matching: .any)["while-here-next-stay"].firstMatch
    XCTAssertTrue(nextStay.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(nextStay.label.contains("Starts in 10 days"), app.debugDescription)
    let calendar = Calendar(identifier: .gregorian)
    var ny = calendar
    ny.timeZone = TimeZone(identifier: "America/New_York")!
    let arrival = ny.date(byAdding: .day, value: 10, to: ny.startOfDay(for: seedDate))!
    let departure = ny.date(byAdding: .day, value: 5, to: arrival)!
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = ny
    formatter.timeZone = ny.timeZone
    formatter.dateFormat = "MMM d"
    let end = ny.isDate(arrival, equalTo: departure, toGranularity: .month)
      ? String(ny.component(.day, from: departure)) : formatter.string(from: departure)
    let title = "\(formatter.string(from: arrival))–\(end)"
    let day = app.descendants(matching: .any)["stay-plan-day-\(Int(arrival.timeIntervalSince1970))"].firstMatch
    XCTAssertTrue(day.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(app.buttons["Plan"].exists, app.debugDescription)
    selectSidebar("Stays", in: app)
    let card = app.descendants(matching: .any)["stay-card-00000000-0000-4000-8000-000000000701"].firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription)
    card.tap()
    XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), app.debugDescription)
  }

  func testStaysShowsSummaryAndDayOptions() {
    let seedDate = Date()
    let app = launchSeededApp(extraArguments: ["-BrightLightsNextStayUITest"], staySeedDate: seedDate)
    selectSidebar("Stays", in: app)
    let card = app.descendants(matching: .any)["stay-card-00000000-0000-4000-8000-000000000701"].firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(card.label.contains("1 option · 1 place"), app.debugDescription)
    var ny = Calendar(identifier: .gregorian)
    ny.timeZone = TimeZone(identifier: "America/New_York")!
    let arrival = ny.date(byAdding: .day, value: 10, to: ny.startOfDay(for: seedDate))!
    let day = app.descendants(matching: .any)["stay-glance-day-\(Int(arrival.timeIntervalSince1970))"].firstMatch
    XCTAssertTrue(day.exists, app.debugDescription)
    XCTAssertTrue(day.label.hasSuffix("; 1 option"), app.debugDescription)
  }

  func testComingUpOpensNextTrip() {
    let seedDate = Date()
    let app = launchSeededApp(extraArguments: ["-BrightLightsNextStayUITest"], staySeedDate: seedDate)
    selectSidebar("Coming up", in: app)
    let row = app.descendants(matching: .any)["coming-up-stay-00000000-0000-4000-8000-000000000701"].firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    var ny = Calendar(identifier: .gregorian)
    ny.timeZone = TimeZone(identifier: "America/New_York")!
    let arrival = ny.date(byAdding: .day, value: 10, to: ny.startOfDay(for: seedDate))!
    let departure = ny.date(byAdding: .day, value: 5, to: arrival)!
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = ny
    formatter.timeZone = ny.timeZone
    formatter.dateFormat = "MMM d"
    let end = ny.isDate(arrival, equalTo: departure, toGranularity: .month)
      ? String(ny.component(.day, from: departure)) : formatter.string(from: departure)
    let title = "\(formatter.string(from: arrival))–\(end)"
    XCTAssertTrue(row.label.contains(title), app.debugDescription)
    row.tap()
    XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), app.debugDescription)
  }

  func testTripMapDayChipScrollsTheList() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let seedDate = Date()
    let app = launchSeededApp(extraArguments: ["-BrightLightsNextStayUITest"], staySeedDate: seedDate)
    selectSidebar("While we're here", in: app)
    XCTAssertTrue(app.descendants(matching: .any)["stay-trip-map"].firstMatch.waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["All"].exists)
    var ny = Calendar(identifier: .gregorian)
    ny.timeZone = TimeZone(identifier: "America/New_York")!
    let secondDay = ny.date(byAdding: .day, value: 11, to: ny.startOfDay(for: seedDate))!
    let label = secondDay.formatted(Date.FormatStyle(timeZone: ny.timeZone).weekday(.abbreviated).day())
    let chip = app.buttons[label]
    XCTAssertTrue(chip.waitForExistence(timeout: 10), app.debugDescription)
    chip.tap()
    let section = app.descendants(matching: .any)["stay-plan-day-\(Int(secondDay.timeIntervalSince1970))"].firstMatch
    XCTAssertTrue(section.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(section.isHittable, app.debugDescription)
  }

  func testFiledPlaceNamesAndDossierOrder() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = launchSeededApp(extraArguments: ["-BrightLightsDossierUITest"])
    selectSidebar("Places", in: app)
    func row(_ name: String) -> XCUIElement {
      app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }
    let eagle = row("Eagle Room")
    let fable = row("The Fable Room")
    let garnet = row("Garnet Room")
    XCTAssertTrue(fable.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(eagle.exists && garnet.exists, app.debugDescription)
    XCTAssertLessThan(eagle.frame.minY, fable.frame.minY)
    XCTAssertLessThan(fable.frame.minY, garnet.frame.minY)
    attachScreenshot("Places filed by name", from: app, screen: true)
    let metadata = app.staticTexts["place-detail-metadata"]
    let labels = app.staticTexts["place-detail-labels"]
    eagle.tap()
    XCTAssertTrue(metadata.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(labels.exists, "A place with no labels has no labels line")
    fable.tap()
    let known = app.staticTexts["Known for: A fictional supper club."]
    let badge = app.buttons["place-list-badge-00000000-0000-4000-8000-000000000610"]
    let note = app.descendants(matching: .any)["place-note-field"].firstMatch
    XCTAssertTrue(labels.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(labels.label, "Fable cuisine · Cozy · Late night")
    XCTAssertTrue(metadata.exists && known.exists && badge.exists, app.debugDescription)
    XCTAssertLessThan(metadata.frame.minY, labels.frame.minY)
    XCTAssertLessThan(labels.frame.minY, known.frame.minY)
    XCTAssertLessThan(known.frame.minY, badge.frame.minY)
    attachScreenshot("Dossier labels and lists", from: app, screen: true)
    let detail = app.descendants(matching: .any)["place-detail-sheet"].firstMatch
    for _ in 0..<4 where !note.isHittable { detail.swipeUp() }
    XCTAssertTrue(note.waitForExistence(timeout: 5), app.debugDescription)
  }

  func testMergePlacesAndAddToList() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsListCleanupUITest"])
    selectSidebar("Places", in: app)
    let copy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", mapPlaceTitle)).firstMatch
    XCTAssertTrue(copy.waitForExistence(timeout: 10), app.debugDescription)
    copy.tap()
    let edit = app.buttons["place-detail-edit"].firstMatch
    XCTAssertTrue(edit.waitForExistence(timeout: 10), app.debugDescription)
    edit.tap()
    let merge = app.buttons["Same place as…"]
    if !merge.isHittable { app.swipeUp() }
    XCTAssertTrue(merge.waitForExistence(timeout: 10), app.debugDescription)
    merge.tap()
    let search = app.searchFields.firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 10), app.debugDescription)
    search.tap()
    search.typeText(otherPlaceTitle)
    let candidate = app.buttons["merge-candidate-00000000-0000-4000-8000-000000000105"]
    XCTAssertTrue(candidate.waitForExistence(timeout: 10), app.debugDescription)
    candidate.tap()
    let keep = app.buttons["Keep \(otherPlaceTitle)"]
    XCTAssertTrue(keep.waitForExistence(timeout: 10), app.debugDescription)
    keep.tap()
    let badge = app.buttons["place-list-badge-00000000-0000-4000-8000-000000000096"]
    let detail = app.descendants(matching: .any)["place-detail-sheet"].firstMatch
    XCTAssertTrue(detail.waitForExistence(timeout: 10), app.debugDescription)
    let scroll = detail.collectionViews.firstMatch
    for _ in 0..<8 where !badge.isHittable { scroll.swipeUp() }
    XCTAssertTrue(badge.exists, app.debugDescription)
    XCTAssertFalse(copy.exists, app.debugDescription)
    let add = app.buttons["Add to list…"]
    for _ in 0..<5 where !add.isHittable { scroll.swipeUp() }
    XCTAssertTrue(add.waitForExistence(timeout: 10), app.debugDescription)
    add.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
    let beta = app.descendants(matching: .any)["add-to-list-00000000-0000-4000-8000-000000000098"].firstMatch
    XCTAssertTrue(beta.waitForExistence(timeout: 5), app.debugDescription)
    beta.tap()
    let rating = app.textFields["list-entry-rating"]
    XCTAssertTrue(rating.waitForExistence(timeout: 10), app.debugDescription)
    rating.tap()
    rating.typeText("5/5")
    app.buttons["Save"].tap()
    let betaBadge = app.buttons["place-list-badge-00000000-0000-4000-8000-000000000098"]
    for _ in 0..<5 where !betaBadge.isHittable { scroll.swipeUp() }
    XCTAssertTrue(betaBadge.waitForExistence(timeout: 10), app.debugDescription)
    betaBadge.tap()
    let ratedRow = app.buttons.matching(
      NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", otherPlaceTitle, "5/5")
    ).firstMatch
    XCTAssertTrue(ratedRow.waitForExistence(timeout: 10), app.debugDescription)
  }

  func testLeavingNewAndListsForSettingsDoesNotCrash() {
    let app = launchSeededApp()

    for _ in 0..<10 {
      selectSidebar("Events to Review", in: app)
      XCTAssertTrue(app.staticTexts[listingTitle].waitForExistence(timeout: 10))

      selectSidebar("Settings", in: app)
      openSettingsAndRelaunch(in: app)
    }

    for _ in 0..<10 {
      selectSidebar("Lists", in: app)
      let list = app.staticTexts[listTitle]
      XCTAssertTrue(list.waitForExistence(timeout: 10))
      list.tap()
      XCTAssertTrue(app.navigationBars[listTitle].waitForExistence(timeout: 10))

      selectSidebar("Settings", in: app)
      openSettingsAndRelaunch(in: app)
    }
  }

  func testOneGalleryTapOpensOnlyTheSelectedList() {
    let app = launchSeededApp()
    selectSidebar("Lists", in: app)

    app.staticTexts[secondListTitle].tap()
    XCTAssertTrue(app.navigationBars[secondListTitle].waitForExistence(timeout: 10), app.debugDescription)
    app.navigationBars.buttons["BackButton"].tap()
    XCTAssertTrue(app.navigationBars["Lists"].waitForExistence(timeout: 10), app.debugDescription)
  }

  func testSeveralListsIsFirstAndNamesEachMembership() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = launchSeededApp(extraArguments: ["-BrightLightsDossierUITest"])
    selectSidebar("Lists", in: app)
    let card = app.descendants(matching: .any)["several-lists-card"].firstMatch
    let firstList = app.staticTexts["Fictional Night Guide"].firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(firstList.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(card.frame.minY < firstList.frame.minY ||
      (abs(card.frame.minY - firstList.frame.minY) < card.frame.height && card.frame.minX < firstList.frame.minX),
      app.debugDescription)
    card.tap()
    XCTAssertTrue(app.navigationBars["On several lists"].waitForExistence(timeout: 10), app.debugDescription)
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
      "The Fable Room", "On 2 lists:")).firstMatch
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.76))
    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.34))
    for _ in 0..<12 {
      if row.exists && row.isHittable { break }
      start.press(forDuration: 0.05, thenDragTo: end)
    }
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
  }

  func testOneGalleryTapOpensOnlyTheSelectedLens() {
    let app = launchSeededApp()
    selectSidebar("Lists", in: app)
    app.swipeUp()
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
    markPlaceLater(in: app)
    app.staticTexts[mapPlaceTitle].tap()
    openPlaceFromCard(in: app)
    openListFromPlaceDetail(in: app)
    returnToListsAndOpenSecondList(in: app)
  }

  func testOpeningAListMembershipFromMapCardWaitsForPlaceDetailToDismiss() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsNavigationCrashTest"])
    selectSidebar("Lists", in: app)
    app.staticTexts[listTitle].tap()
    XCTAssertTrue(app.navigationBars[listTitle].waitForExistence(timeout: 10), app.debugDescription)
    markPlaceLater(in: app)

    let pin = app.buttons["lists-map-pin-\(testPlaceID)"]
    XCTAssertTrue(pin.waitForExistence(timeout: 10), app.debugDescription)
    pin.tap()
    openPlaceFromCard(in: app)
    openListFromPlaceDetail(in: app)
    returnToListsAndOpenSecondList(in: app)
  }

  func testListMapCardOpensPlaceAndStaysOpen() {
    let app = launchSeededApp()
    selectSidebar("Lists", in: app)
    app.staticTexts[listTitle].tap()

    let map = app.maps.firstMatch
    XCTAssertTrue(map.waitForExistence(timeout: 10), app.debugDescription)
    let pin = app.buttons["lists-map-pin-\(testPlaceID)"]
    let marker = map.otherElements.matching(
      NSPredicate(format: "identifier == 'VKPointFeature' AND label CONTAINS %@", mapPlaceTitle)
    ).firstMatch
    if pin.waitForExistence(timeout: 3) { pin.tap() }
    else {
      XCTAssertTrue(marker.waitForExistence(timeout: 10), app.debugDescription)
      marker.tap()
    }
    assertPlaceSheetStaysOpen(mapPlaceTitle, in: app)
    XCTAssertTrue(app.buttons["place-standing-menu"].exists, app.debugDescription)
    XCTAssertTrue(app.buttons["Log visit"].exists, app.debugDescription)
    XCTAssertTrue(app.buttons["Add to stay"].exists, app.debugDescription)
    attachScreenshot("Place dossier with long list blurb", from: app)

    app.buttons["place-standing-menu"].tap()
    XCTAssertTrue(app.buttons["Someday"].waitForExistence(timeout: 5), app.debugDescription)
    app.buttons["Someday"].tap()
    app.buttons["Log visit"].tap()
    XCTAssertTrue(app.navigationBars["Log visit"].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["Cancel"].tap()
    app.buttons["Add to stay"].tap()
    XCTAssertTrue(app.navigationBars["Add to stay"].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["Cancel"].tap()
    app.buttons["Close"].tap()
    if pin.exists { pin.tap() } else { marker.tap() }
    assertPlaceSheetStaysOpen(mapPlaceTitle, in: app)
  }

  func testListRowCardOpensPlaceAndStaysOpen() {
    let app = launchSeededApp()
    selectSidebar("Lists", in: app)
    app.staticTexts[listTitle].tap()
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", mapPlaceTitle)).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.tap()
    XCTAssertTrue(app.buttons["place-standing-menu"].exists, app.debugDescription)
    XCTAssertTrue(app.buttons["Log visit"].exists, app.debugDescription)
    XCTAssertTrue(app.buttons["Add to stay"].exists, app.debugDescription)
    attachScreenshot("Place card on list row", from: app)
    assertPlaceSheetStaysOpen(mapPlaceTitle, in: app)
  }

  func testPlaceFiltersClearNarrowingChoicesAndKeepKindAndStanding() {
    let app = launchSeededApp()
    selectSidebar("Places", in: app)
    attachScreenshot("Places filter bar", from: app)

    let food = app.buttons["place-filter-kind-food"]
    XCTAssertTrue(food.waitForExistence(timeout: 10), app.debugDescription)
    food.tap()
    app.buttons["Everything"].tap()
    app.buttons["place-filter-meal-menu"].tap()
    app.buttons["place-filter-meal-choice-lunch"].tap()
    app.buttons["place-filter-open-menu"].tap()
    app.buttons["Today"].tap()
    app.buttons["place-filter-toggles-menu"].tap()
    app.descendants(matching: .any)["place-filter-not-for-us"].tap()

    let clear = app.buttons["place-filter-clear"]
    XCTAssertTrue(clear.waitForExistence(timeout: 5), app.debugDescription)
    clear.tap()

    XCTAssertFalse(app.buttons["place-filter-clear"].exists, app.debugDescription)
    XCTAssertTrue(app.buttons["place-filter-meal-menu"].label.contains("Meal"), app.debugDescription)
    XCTAssertTrue(app.buttons["place-filter-open-menu"].label == "Open", app.debugDescription)
    XCTAssertTrue(app.buttons["place-filter-toggles-menu"].label.contains("Filters"), app.debugDescription)
    XCTAssertEqual(food.value as? String, "Selected", app.debugDescription)
    XCTAssertTrue(app.buttons["Everything"].isSelected, app.debugDescription)
  }

  func testNeighborhoodMenuFiltersPlacesWithoutCountingAsLabels() {
    let app = launchSeededApp()
    selectSidebar("Places", in: app)

    let otherPlace = app.staticTexts[otherPlaceTitle]
    XCTAssertTrue(otherPlace.waitForExistence(timeout: 10), app.debugDescription)
    let neighborhood = app.buttons["place-filter-neighborhood-menu"]
    XCTAssertTrue(neighborhood.waitForExistence(timeout: 10), app.debugDescription)
    neighborhood.tap()
    XCTAssertTrue(app.buttons["Greenpoint"].waitForExistence(timeout: 5), app.debugDescription)
    app.buttons["Greenpoint"].tap()

    XCTAssertTrue(app.staticTexts[mapPlaceTitle].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(otherPlace.waitForNonExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(app.buttons["place-filter-labels"].label, "Labels", app.debugDescription)
    XCTAssertTrue(app.buttons["place-filter-clear"].exists, app.debugDescription)

    // The Labels sheet's Clear keeps the neighborhood choice.
    app.buttons["place-filter-labels"].tap()
    XCTAssertTrue(app.navigationBars["Labels"].waitForExistence(timeout: 10), app.debugDescription)
    let sheetClear = app.buttons["label-filter-clear"]
    for _ in 0..<8 where !sheetClear.exists { app.swipeUp() }
    sheetClear.tap()
    app.navigationBars["Labels"].buttons["Done"].tap()
    XCTAssertTrue(app.navigationBars["Labels"].waitForNonExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(neighborhood.label.contains("Greenpoint"), app.debugDescription)
    XCTAssertFalse(otherPlace.exists, app.debugDescription)

    app.buttons["place-filter-clear"].tap()
    XCTAssertFalse(app.buttons["place-filter-clear"].exists, app.debugDescription)
    XCTAssertTrue(otherPlace.waitForExistence(timeout: 10), app.debugDescription)
  }

  func testListFilterSortsAlphabetically() {
    let app = launchSeededApp()
    selectSidebar("Places", in: app)
    app.buttons["place-filter-list-menu"].tap()

    let alpha = app.buttons["Alpha"]
    let beta = app.buttons["Beta"]
    let gamma = app.buttons["Gamma"]
    XCTAssertTrue(alpha.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(beta.exists, app.debugDescription)
    XCTAssertTrue(gamma.exists, app.debugDescription)
    XCTAssertLessThan(alpha.frame.minY, beta.frame.minY, app.debugDescription)
    XCTAssertLessThan(beta.frame.minY, gamma.frame.minY, app.debugDescription)
  }

  func testApartmentFilterAndSettings() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsApartmentUITest"])
    selectSidebar("Places", in: app)
    let chip = app.buttons["places-near-apartment"]
    XCTAssertTrue(chip.waitForExistence(timeout: 10), app.debugDescription)
    chip.tap()
    app.buttons["Within 1 mi"].tap()
    let first = app.staticTexts["Imaginary Zebra"]
    let second = app.staticTexts["Imaginary Mango"]
    let third = app.staticTexts["Imaginary Apple"]
    XCTAssertTrue(first.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(second.exists, app.debugDescription)
    XCTAssertTrue(third.exists, app.debugDescription)
    XCTAssertLessThan(first.frame.minY, second.frame.minY)
    XCTAssertLessThan(second.frame.minY, third.frame.minY)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'ft' OR label CONTAINS 'mi'")).firstMatch.exists)
    selectSidebar("Settings", in: app)
    openSettingsPane("Household", in: app)
    XCTAssertTrue(app.descendants(matching: .any)["settings-apartment"].exists)
    XCTAssertTrue(app.staticTexts["12 Imaginary Lane"].exists)
  }

  func testApartmentFilterAbsentWithoutApartment() {
    let app = launchSeededApp()
    selectSidebar("Places", in: app)
    XCTAssertFalse(app.buttons["places-near-apartment"].exists)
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

  func testCaptureReviewAllOpensOneScreenAndDoneClearsIt() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsOneReviewUITest"])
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
  }

  func testCaptureNextWalksEachDueSourceOnce() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsOneReviewUITest"])
    selectSidebar("Capture", in: app)
    let start = app.buttons["capture-summary-start-round"]
    XCTAssertTrue(start.waitForExistence(timeout: 10), app.debugDescription)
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

  func testCaptureSourceWithoutPagesShowsCapture() {
    let app = launchSeededApp()
    selectSidebar("Capture", in: app)
    let start = app.buttons["capture-start-round"].firstMatch
    if !start.exists { app.buttons["Hide sources due"].tap(); app.buttons["Show sources due"].tap() }
    XCTAssertTrue(start.waitForExistence(timeout: 10), app.debugDescription)
    start.tap()
    XCTAssertTrue(app.buttons["capture-page"].waitForExistence(timeout: 10), app.debugDescription)
  }

  func testDetailNoteSavesAndAppearsOnTheListCard() {
    let app = launchResponsivenessApp()
    selectSidebar("Places", in: app)
    openResponsivenessPlace(in: app)

    let noteText = "A fictional note from the UI test"
    let note = app.descendants(matching: .any)["place-note-field"]
    XCTAssertTrue(note.waitForExistence(timeout: 10), app.debugDescription)
    note.tap()
    note.typeText(noteText)
    // The places-dossier brief replaced the card with a dossier using panel chrome.
    app.buttons["Close"].tap()

    selectSidebar("Lists", in: app)
    app.staticTexts["Responsiveness Test List 1"].tap()
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Responsiveness Test Place")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.tap()
    let reopenedNote = app.descendants(matching: .any)["place-note-field"].firstMatch
    XCTAssertTrue(reopenedNote.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(reopenedNote.value as? String, noteText, app.debugDescription)
  }

  func testPictureHeaderDoesNotChangeTheNoteRowWidth() {
    let app = launchResponsivenessApp()
    selectSidebar("Places", in: app)
    let places = [
      ("Header Portrait Test Place", true),
      ("Header Wide Test Place", true),
      ("Header No Picture Test Place", false),
    ]
    var noteWidths: [CGFloat] = []

    for (index, place) in places.enumerated() {
      let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", place.0)).firstMatch
      XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
      row.tap()
      let note = app.descendants(matching: .any)["place-note-field"]
      XCTAssertTrue(note.waitForExistence(timeout: 10), app.debugDescription)
      noteWidths.append(note.frame.width)
      XCTAssertEqual(app.descendants(matching: .any)["place-pictures-header"].exists, place.1,
        "Unexpected picture header for \(place.0): \(app.debugDescription)")
      if index == 0 { attachScreenshot("Place detail portrait header and note", from: app) }
      app.buttons["Close"].tap()
    }

    XCTAssertEqual(noteWidths.count, 3)
    XCTAssertEqual(noteWidths[0], noteWidths[1], accuracy: 1)
    XCTAssertEqual(noteWidths[1], noteWidths[2], accuracy: 1)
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

    assertPlaceSheetStaysOpen(mapPlaceTitle, in: app)
    app.buttons["Close"].tap()
    XCTAssertTrue(pin.waitForExistence(timeout: 10), app.debugDescription)
    pin.tap()
    assertPlaceSheetStaysOpen(mapPlaceTitle, in: app)
  }

  func testDeletingLensReturnsToListsAfterConfirmationDismisses() {
    let app = launchSeededApp()
    selectSidebar("Lists", in: app)
    app.swipeUp()
    app.staticTexts[secondLensTitle].tap()
    XCTAssertTrue(app.navigationBars[secondLensTitle].waitForExistence(timeout: 10), app.debugDescription)

    app.buttons["lens-actions"].tap()
    app.buttons["Delete lens"].tap()
    app.buttons["Delete lens"].tap()

    XCTAssertTrue(app.navigationBars["Lists"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.staticTexts[secondLensTitle].waitForNonExistence(timeout: 10), app.debugDescription)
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

  private func markPlaceLater(in app: XCUIApplication) {
    app.buttons["Been"].tap()
    XCTAssertTrue(app.buttons["Later"].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["Later"].tap()
  }

  private func openPlaceFromCard(in app: XCUIApplication) {
    assertPlaceSheetStaysOpen(mapPlaceTitle, in: app)
  }

  private func openListFromPlaceDetail(in app: XCUIApplication) {
    app.swipeUp()
    app.swipeUp()
    let badge = app.buttons["place-list-badge-\(testListID)"]
    XCTAssertTrue(badge.waitForExistence(timeout: 10), app.debugDescription)
    badge.tap()
    XCTAssertTrue(app.navigationBars[listTitle].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(app.state, .runningForeground)
  }

  private func returnToListsAndOpenSecondList(in app: XCUIApplication) {
    app.navigationBars.buttons["BackButton"].tap()
    XCTAssertTrue(app.navigationBars["Lists"].waitForExistence(timeout: 10), app.debugDescription)
    app.staticTexts[secondListTitle].tap()
    XCTAssertTrue(app.navigationBars[secondListTitle].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(app.state, .runningForeground)
  }

  private func assertPlaceSheetStaysOpen(_ title: String, in app: XCUIApplication) {
    let sheet = app.descendants(matching: .any)["place-detail-sheet"]
    XCTAssertTrue(sheet.waitForExistence(timeout: 10), app.debugDescription)
    let placeTitle = sheet.staticTexts[title].firstMatch
    XCTAssertTrue(placeTitle.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(placeTitle.waitForNonExistence(timeout: 2), app.debugDescription)
  }

  private func launchSeededApp(extraArguments: [String] = [], staySeedDate: Date? = nil) -> XCUIApplication {
    let app = XCUIApplication()
    if let staySeedDate { app.launchEnvironment["BRIGHT_LIGHTS_STAY_SEED_DATE"] = String(staySeedDate.timeIntervalSince1970) }
    app.launchArguments = ["-BrightLightsNavigationUITest"] + resetFilterArguments + extraArguments
    app.launch()
    return app
  }

  private func launchResponsivenessApp() -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-BrightLightsResponsivenessUITest"] + resetFilterArguments
    app.launch()
    return app
  }

  private func attachScreenshot(_ name: String, from app: XCUIApplication, screen: Bool = false) {
    let attachment = XCTAttachment(screenshot: screen ? XCUIScreen.main.screenshot() : app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    XCTContext.runActivity(named: name) { activity in activity.add(attachment) }
  }

  private var resetFilterArguments: [String] {
    ["-brightLightsPlaceKindFilter", "all", "-brightLightsPlaceMealFilter", "any",
      "-brightLightsPlaceOpenFilter", "", "-brightLightsPlaceStandingFilter", "everything",
      "-brightLightsShowNotForUsPlaces", "NO", "-brightLightsHideOutOfSeason", "NO",
      "-brightLightsPlaceListFilter", "", "-brightLightsPlaceLabelFilter", ""]
  }

  private func openResponsivenessPlace(in app: XCUIApplication) {
    let placeRow = app.buttons.matching(
      NSPredicate(format: "label BEGINSWITH %@", "Responsiveness Test Place,")
    ).firstMatch
    XCTAssertTrue(placeRow.waitForExistence(timeout: 10))
    placeRow.tap()
    let sheet = app.descendants(matching: .any)["place-detail-sheet"]
    XCTAssertTrue(sheet.waitForExistence(timeout: 10))
    XCTAssertTrue(sheet.staticTexts["Responsiveness Test Place"].waitForExistence(timeout: 10))
  }

  private func showSidebarIfHidden(in app: XCUIApplication) {
    guard !app.collectionViews["Sidebar"].waitForExistence(timeout: 2) else { return }
    let toggle = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "ToggleSidebar", "Show Sidebar")).firstMatch
    XCTAssertTrue(toggle.waitForExistence(timeout: 5), app.debugDescription)
    toggle.tap()
  }

  private func selectSidebar(_ title: String, in app: XCUIApplication) {
    let item = app.collectionViews["Sidebar"].cells.containing(.staticText, identifier: title).firstMatch
    if item.waitForExistence(timeout: 2) {
      item.tap()
      return
    }
    let more = app.buttons["More"]
    XCTAssertTrue(more.waitForExistence(timeout: 5), "Missing sidebar or More tab for: \(title)")
    more.tap()
    let compactItem = app.tables.cells.containing(.staticText, identifier: title).firstMatch
    XCTAssertTrue(compactItem.waitForExistence(timeout: 5), "Missing compact tab: \(title)")
    compactItem.tap()
  }

  private func revealInDetailPane(_ element: XCUIElement, in app: XCUIApplication) {
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.72))
    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.38))
    for _ in 0..<12 {
      if element.exists && element.isHittable { return }
      start.press(forDuration: 0.05, thenDragTo: end)
    }
    XCTAssertTrue(element.exists && element.isHittable, app.debugDescription)
  }

  private func openSettingsPane(_ title: String, in app: XCUIApplication) {
    let row = app.descendants(matching: .any)["settings-pane-\(title)"].firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.tap()
    XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), app.debugDescription)
  }

  private func openSettingsAndRelaunch(in app: XCUIApplication) {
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

  private func openLabelsSettings(in app: XCUIApplication) {
    selectSidebar("Settings", in: app)
    XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), app.debugDescription)
    openSettingsPane("Taste and labels", in: app)
    let labels = app.buttons["Labels"]
    XCTAssertTrue(labels.waitForExistence(timeout: 10), app.debugDescription)
    labels.tap()
    XCTAssertTrue(app.navigationBars["Labels"].waitForExistence(timeout: 10), app.debugDescription)
  }
}
