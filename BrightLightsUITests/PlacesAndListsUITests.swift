import XCTest

@MainActor
final class PlacesAndListsUITests: BrightLightsUITestCase {
  func testGalleryCardsHaveEqualHeight() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = launchSeededApp(extraArguments: ["-BrightLightsDossierUITest", "-BrightLightsGalleryUITest"])
    selectSidebar("Lists", in: app)
    let long = app.descendants(matching: .any)["list-gallery-00000000-0000-4000-8000-000000000610"].firstMatch
    let short = app.descendants(matching: .any)["list-gallery-00000000-0000-4000-8000-000000000096"].firstMatch
    XCTAssertTrue(long.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(short.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(long.frame.minY, short.frame.minY, accuracy: 1, app.debugDescription)
    XCTAssertEqual(long.frame.height, short.frame.height, accuracy: 1, app.debugDescription)
  }

  func testListShowsPlaceNameAndEditsStars() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsDossierUITest", "-BrightLightsListNamesUITest"])
    selectSidebar("Lists", in: app)
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Fictional Supper Guide")).firstMatch.tap()
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "The Fable Room")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.press(forDuration: 1)
    let edit = app.buttons["Edit Entry…"]
    XCTAssertTrue(edit.waitForExistence(timeout: 10), app.debugDescription)
    edit.tap()
    let stars = app.buttons["★★"]
    XCTAssertTrue(stars.waitForExistence(timeout: 10), app.debugDescription)
    stars.tap()
    app.buttons["Save"].tap()
    let rated = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "The Fable Room", "★★")).firstMatch
    XCTAssertTrue(rated.waitForExistence(timeout: 10), app.debugDescription)
    let title = app.staticTexts["list-column-title"]
    XCTAssertEqual(title.label, "Fictional Supper Guide")
    XCTAssertFalse(app.navigationBars.staticTexts["Fictional Supper Guide"].exists, "The column has the title, so the bar doesn't")
  }

  func testDossierEditOffersStarsByTheWholeListsRatings() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = launchSeededApp(extraArguments: ["-BrightLightsDossierUITest", "-BrightLightsListNamesUITest"])
    selectSidebar("Places", in: app)
    let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "The Fable Room")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.tap()
    // Neither guide rates this place. The Night Guide rates another one 8.4, and the Supper Guide rates none.
    for (list, offersStars) in [(611, false), (610, true)] {
      let badge = app.buttons[String(format: "place-list-badge-00000000-0000-4000-8000-%012d", list)]
      XCTAssertTrue(badge.waitForExistence(timeout: 10), app.debugDescription)
      let detail = app.descendants(matching: .any)["place-detail-sheet"].firstMatch
      for _ in 0..<4 where !badge.isHittable { detail.swipeUp() }
      badge.press(forDuration: 1)
      let edit = app.buttons["Edit Entry…"]
      XCTAssertTrue(edit.waitForExistence(timeout: 10), app.debugDescription)
      edit.tap()
      XCTAssertTrue(app.textFields["list-entry-rating"].waitForExistence(timeout: 10), app.debugDescription)
      XCTAssertEqual(app.buttons["★★"].waitForExistence(timeout: 2), offersStars, app.debugDescription)
      app.buttons["Cancel"].firstMatch.tap()
      XCTAssertTrue(app.textFields["list-entry-rating"].waitForNonExistence(timeout: 10), app.debugDescription)
    }
  }

  func testTryingForTableFromDetailAndFilter() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsDossierUITest"])
    selectSidebar("Places", in: app)
    let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "The Fable Room")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.tap()
    let detail = app.descendants(matching: .any)["place-detail-sheet"].firstMatch
    let toggle = app.switches["place-try-for-table"]
    for _ in 0..<8 where !toggle.isHittable { detail.swipeUp() }
    XCTAssertTrue(toggle.waitForExistence(timeout: 10), app.debugDescription)
    toggle.switches.firstMatch.tap()
    let switchedOn = NSPredicate(format: "value == %@", "1")
    expectation(for: switchedOn, evaluatedWith: toggle)
    waitForExpectations(timeout: 10)
    app.buttons["Close"].tap()
    app.buttons["place-filter-button"].tap()
    tapToggle("place-filter-trying-for-table", in: app)
    app.buttons["place-filter-done"].tap()
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Eagle Room")).firstMatch.exists)
  }

  func testPlaceShowsBothTravelTimesFromApartment() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsGettingHomeUITest"])
    selectSidebar("Places", in: app)
    let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", mapPlaceTitle)).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.tap()
    let sheet = app.descendants(matching: .any)["place-detail-sheet"].firstMatch
    XCTAssertTrue(sheet.waitForExistence(timeout: 10), app.debugDescription)
    let travel = app.descendants(matching: .any)["place-detail-from-apartment"].firstMatch
    for _ in 0..<8 where !travel.isHittable { sheet.swipeUp() }
    XCTAssertTrue(travel.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(travel.label.contains("From the apartment"), app.debugDescription)
    XCTAssertTrue(travel.label.contains("Walk 14 min"), app.debugDescription)
    XCTAssertTrue(travel.label.contains("Transit 22 min"), app.debugDescription)
  }

  func testDossierControlsInPortraitAndSelectionSurvivesRotation() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsDossierUITest"])
    selectSidebar("Places", in: app)
    let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "The Fable Room")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.tap()
    let sheet = app.descendants(matching: .any)["place-detail-sheet"].firstMatch
    XCTAssertTrue(sheet.staticTexts["The Fable Room"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.buttons["place-detail-edit"].isHittable, app.debugDescription)
    XCTAssertTrue(app.buttons["Close"].isHittable, app.debugDescription)
    app.buttons["Close"].tap()

    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.tap()
    XCTAssertTrue(sheet.staticTexts["The Fable Room"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertGreaterThan(app.frame.width, app.frame.height, "The dossier should be open in landscape")
    XCUIDevice.shared.orientation = .portrait
    XCTAssertTrue(sheet.staticTexts["The Fable Room"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertLessThan(app.frame.width, app.frame.height, "The dossier should still be open in portrait")
    XCTAssertTrue(app.buttons["place-detail-edit"].isHittable, app.debugDescription)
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
    let beta = app.descendants(matching: .any)["add-to-list-00000000-0000-4000-8000-000000000098"].firstMatch
    for offset in [0.05, 0.5, 0.95] {
      add.coordinate(withNormalizedOffset: CGVector(dx: offset, dy: 0.5)).tap()
      XCTAssertTrue(beta.waitForExistence(timeout: 5), app.debugDescription)
      beta.tap()
      XCTAssertTrue(app.textFields["list-entry-rating"].waitForExistence(timeout: 10), app.debugDescription)
      if offset != 0.95 {
        app.buttons["Cancel"].tap()
        XCTAssertTrue(add.waitForExistence(timeout: 10), app.debugDescription)
      }
    }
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

  func testOneGalleryTapOpensOnlyTheSelectedList() {
    let app = launchSeededApp()
    selectSidebar("Lists", in: app)

    app.staticTexts[secondListTitle].tap()
    XCTAssertTrue(app.navigationBars[secondListTitle].waitForExistence(timeout: 10), app.debugDescription)
    app.navigationBars.buttons["BackButton"].tap()
    XCTAssertTrue(app.navigationBars["Lists"].waitForExistence(timeout: 10), app.debugDescription)
  }

  func testListsScreenFilesTitlesWithoutTheArticle() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = launchSeededApp(extraArguments: ["-BrightLightsDossierUITest"])
    selectSidebar("Lists", in: app)
    let titles = ["Fictional Night Guide", "The Fictional Opera Guide", "Fictional Supper Guide"]
      .map { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", $0)).firstMatch }
    for title in titles { XCTAssertTrue(title.waitForExistence(timeout: 10), app.debugDescription) }
    // The cards are a grid, so compare in reading order: by row, then across it.
    for (first, second) in zip(titles.map(\.frame), titles.map(\.frame).dropFirst()) {
      let sameRow = abs(first.midY - second.midY) < 60
      XCTAssertTrue(sameRow ? first.minX < second.minX : first.midY < second.midY, app.debugDescription)
    }
  }

  func testSeveralListsIsFirstAndNamesEachMembership() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = launchSeededApp(extraArguments: ["-BrightLightsDossierUITest"])
    selectSidebar("Lists", in: app)
    let card = app.descendants(matching: .any)["several-lists-card"].firstMatch
    let firstList = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Fictional Night Guide")).firstMatch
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

  func testSeveralListsNotYetLeavesOnlyUntriedPlaces() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = openSeveralLists()
    let rows = ["The Fable Room", "Garnet Room", "Heron Room"].map { severalListsRow($0, in: app) }
    for row in rows { XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription) }
    app.buttons["Not yet"].tap()
    XCTAssertTrue(rows[2].waitForNonExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(rows[0].exists, app.debugDescription)
    XCTAssertTrue(rows[1].exists, app.debugDescription)
  }

  func testSeveralListsMapOpensWithItsPlacesInView() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = openSeveralLists()
    for value in [601, 602, 615] {
      let pin = app.buttons[String(format: "lists-map-pin-00000000-0000-4000-8000-%012d", value)]
      XCTAssertTrue(pin.waitForExistence(timeout: 10), app.debugDescription)
      XCTAssertTrue(pin.isHittable, app.debugDescription)
    }
  }

  func testSeveralListsMapShowsTheFilteredPlaces() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = openSeveralLists()
    let pins = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "lists-map-pin-"))
    let pin = { (value: Int) in
      app.buttons[String(format: "lists-map-pin-00000000-0000-4000-8000-%012d", value)]
    }
    func assertPins(_ values: [Int]) {
      for value in values { XCTAssertTrue(pin(value).waitForExistence(timeout: 10), app.debugDescription) }
      XCTAssertEqual(pins.count, values.count, app.debugDescription)
    }
    app.buttons["Not yet"].tap()
    assertPins([601, 602])
    app.buttons["All"].tap()
    assertPins([601, 602, 615])
    app.buttons["Not yet"].tap()
    XCTAssertTrue(pin(615).waitForNonExistence(timeout: 10), app.debugDescription)
    assertPins([601, 602])
  }

  private func openSeveralLists() -> XCUIApplication {
    let app = launchSeededApp(extraArguments: ["-BrightLightsDossierUITest", "-BrightLightsSeveralListsUITest"])
    selectSidebar("Lists", in: app)
    let card = app.descendants(matching: .any)["several-lists-card"].firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription)
    card.tap()
    XCTAssertTrue(app.navigationBars["On several lists"].waitForExistence(timeout: 10), app.debugDescription)
    return app
  }

  private func severalListsRow(_ name: String, in app: XCUIApplication) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", name, "On 2 lists:")).firstMatch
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

  private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any)[id].firstMatch
  }

  private func tapToggle(_ id: String, in app: XCUIApplication) {
    let toggle = app.switches[id]
    XCTAssertTrue(toggle.waitForExistence(timeout: 10), app.debugDescription)
    let inner = toggle.switches.firstMatch
    (inner.exists ? inner : toggle).tap()
  }

  func testPlaceFiltersClearNarrowingChoicesAndKeepKindAndStanding() {
    let app = launchSeededApp()
    selectSidebar("Places", in: app)
    attachScreenshot("Places filter chips", from: app)

    let kind = app.buttons["place-filter-kind-menu"]
    XCTAssertTrue(kind.waitForExistence(timeout: 10), app.debugDescription)
    kind.tap()
    app.buttons["place-filter-kind-food"].tap()
    app.buttons["Everything"].tap()
    app.buttons["place-filter-button"].tap()
    element("place-filter-meal-menu", in: app).tap()
    app.buttons["Lunch"].tap()
    element("place-filter-open-menu", in: app).tap()
    app.buttons["Today"].tap()
    tapToggle("place-filter-not-for-us", in: app)
    XCTAssertTrue(app.buttons["place-filter-chip-meal"].exists, app.debugDescription)
    XCTAssertTrue(app.buttons["place-filter-chip-open"].exists, app.debugDescription)
    XCTAssertTrue(app.buttons["place-filter-chip-notForUs"].exists, app.debugDescription)

    let clear = app.buttons["place-filter-clear"]
    XCTAssertTrue(clear.isEnabled, app.debugDescription)
    clear.tap()

    XCTAssertTrue(app.buttons["place-filter-chip-meal"].waitForNonExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(app.buttons["place-filter-chip-open"].exists, app.debugDescription)
    XCTAssertFalse(app.buttons["place-filter-chip-notForUs"].exists, app.debugDescription)
    XCTAssertFalse(app.buttons["place-filter-clear"].isEnabled, app.debugDescription)
    app.buttons["place-filter-done"].tap()
    XCTAssertTrue(kind.label.contains("Food"), app.debugDescription)
    XCTAssertTrue(app.buttons["Everything"].isSelected, app.debugDescription)
  }

  func testMapGoesToASavedNeighborhoodWhoseOnlyPlaceIsOffTheMap() {
    let app = XCUIApplication()
    // The saved neighborhood goes last, so it wins over the reset's empty one.
    app.launchArguments = ["-BrightLightsNavigationUITest", "-BrightLightsFarNeighborhoodUITest"] + resetFilterArguments
      + ["-brightLightsPlaceLabelFilter", "00000000-0000-4000-8000-000000000107"]
    app.launch()
    selectSidebar("Places", in: app)

    let pin = app.maps.firstMatch.otherElements.matching(
      NSPredicate(format: "identifier == 'VKPointFeature' AND label CONTAINS %@", "Fictional Far Test Place")
    ).firstMatch
    XCTAssertTrue(pin.waitForExistence(timeout: 15), app.debugDescription)
    XCTAssertTrue(pin.isHittable, app.debugDescription)
  }

  func testAChipTurnsOffOnlyItsOwnFilter() {
    let app = launchSeededApp()
    selectSidebar("Places", in: app)
    XCTAssertTrue(app.buttons["place-filter-button"].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["place-filter-button"].tap()
    tapToggle("place-filter-not-for-us", in: app)
    tapToggle("place-filter-hide-out-of-season", in: app)
    app.buttons["place-filter-done"].tap()

    let notForUs = app.buttons["place-filter-chip-notForUs"]
    let outOfSeason = app.buttons["place-filter-chip-outOfSeason"]
    XCTAssertTrue(notForUs.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(outOfSeason.exists, app.debugDescription)
    notForUs.tap()
    XCTAssertTrue(notForUs.waitForNonExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(outOfSeason.exists, app.debugDescription)
  }

  func testNeighborhoodMenuFiltersPlacesWithoutCountingAsLabels() {
    let app = launchSeededApp()
    selectSidebar("Places", in: app)

    let otherPlace = app.staticTexts[otherPlaceTitle]
    XCTAssertTrue(otherPlace.waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["place-filter-button"].tap()
    let neighborhood = element("place-filter-neighborhood-menu", in: app)
    XCTAssertTrue(neighborhood.waitForExistence(timeout: 10), app.debugDescription)
    neighborhood.tap()
    XCTAssertTrue(app.buttons["Greenpoint"].waitForExistence(timeout: 5), app.debugDescription)
    app.buttons["Greenpoint"].tap()

    XCTAssertTrue(app.staticTexts[mapPlaceTitle].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(otherPlace.waitForNonExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.buttons["place-filter-chip-neighborhood"].exists, app.debugDescription)
    XCTAssertFalse(app.buttons["place-filter-chip-labels"].exists, app.debugDescription)

    // The Labels page's Clear keeps the neighborhood choice.
    element("place-filter-labels", in: app).tap()
    XCTAssertTrue(app.navigationBars["Labels"].waitForExistence(timeout: 10), app.debugDescription)
    let pageClear = app.buttons["label-filter-clear"]
    for _ in 0..<8 where !pageClear.exists { app.swipeUp() }
    pageClear.tap()
    app.navigationBars["Labels"].buttons["Done"].tap()
    XCTAssertTrue(app.navigationBars["Labels"].waitForNonExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.buttons["place-filter-chip-neighborhood"].label.contains("Greenpoint"), app.debugDescription)
    XCTAssertFalse(otherPlace.exists, app.debugDescription)

    app.buttons["place-filter-clear"].tap()
    XCTAssertTrue(app.buttons["place-filter-chip-neighborhood"].waitForNonExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(otherPlace.waitForExistence(timeout: 10), app.debugDescription)
  }

  func testListFilterSortsAlphabetically() {
    let app = launchSeededApp()
    selectSidebar("Places", in: app)
    app.buttons["place-filter-button"].tap()
    element("place-filter-list-menu", in: app).tap()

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
    app.buttons["place-filter-button"].tap()
    let picker = element("places-near-apartment", in: app)
    XCTAssertTrue(picker.waitForExistence(timeout: 10), app.debugDescription)
    picker.tap()
    app.buttons["Within 1 mi"].tap()
    app.buttons["place-filter-done"].tap()
    let first = app.staticTexts["Imaginary Zebra"]
    let second = app.staticTexts["Imaginary Mango"]
    let third = app.staticTexts["Imaginary Apple"]
    XCTAssertTrue(first.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(second.exists, app.debugDescription)
    XCTAssertTrue(third.exists, app.debugDescription)
    XCTAssertLessThan(first.frame.minY, second.frame.minY)
    XCTAssertLessThan(second.frame.minY, third.frame.minY)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'ft' OR label CONTAINS 'mi'")).firstMatch.exists)
    XCTAssertTrue(app.buttons["Within 1 mi of the apartment, turn off"].exists, app.debugDescription)
    selectSidebar("Settings", in: app)
    openSettingsPane("Household", in: app)
    XCTAssertTrue(app.descendants(matching: .any)["settings-apartment"].exists)
    XCTAssertTrue(app.staticTexts["12 Imaginary Lane"].exists)
  }

  /// The map runs up under the toolbar on the iPad, so the button that asks for location is laid out below
  /// the search field, not behind the toolbar. Before the fix its `minY` was the map's top, above the field.
  func testShowMyLocationSitsBelowTheMapSearchField() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsLocationOfferedUITest"])
    guard app.windows.firstMatch.horizontalSizeClass == .regular else { return }
    selectSidebar("Places", in: app)
    let search = app.textFields.matching(NSPredicate(format: "placeholderValue == %@", "Search places and Maps")).firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 10), app.debugDescription)
    let locate = app.buttons["Show my location"]
    XCTAssertTrue(locate.waitForExistence(timeout: 10), app.debugDescription)
    // `isHittable` is false for every element in the map pane here (the search field too), so check the layout.
    XCTAssertTrue(locate.isEnabled, app.debugDescription)
    XCTAssertTrue(app.windows.firstMatch.frame.contains(locate.frame), app.debugDescription)
    XCTAssertGreaterThan(locate.frame.minY, search.frame.maxY, app.debugDescription)
    // The tap reaches the location client: it's asked, says yes, and the offer gives way to the map's own button.
    locate.tap()
    XCTAssertTrue(locate.waitForNonExistence(timeout: 10), app.debugDescription)
  }

  func testApartmentFilterAbsentWithoutApartment() {
    let app = launchSeededApp()
    selectSidebar("Places", in: app)
    app.buttons["place-filter-button"].tap()
    XCTAssertTrue(app.buttons["place-filter-done"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(element("places-near-apartment", in: app).exists)
  }

  func testRefreshReviewNamesThePlaceItLeavesOut() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsRefreshReviewUITest"])
    selectSidebar("Places", in: app)
    let banner = app.buttons["From Chat · Refresh · 2 places"]
    XCTAssertTrue(banner.waitForExistence(timeout: 10), app.debugDescription)
    banner.tap()
    XCTAssertTrue(app.staticTexts["Invented Vanished Room"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.staticTexts["No longer in Places"].exists, app.debugDescription)
    app.buttons["Accept 1"].tap()
    XCTAssertTrue(app.navigationBars["Review refresh"].waitForNonExistence(timeout: 10), app.debugDescription)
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

}
