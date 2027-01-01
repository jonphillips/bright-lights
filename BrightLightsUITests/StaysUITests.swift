import XCTest

@MainActor
final class StaysUITests: BrightLightsUITestCase {
  func testVisitPlaceRowHasSeparateDetailsAndPinTargets() {
    checkVisitRowTargets(name: "Invented West Cafe")
  }

  func testVisitReservationRowHasSeparateDetailsAndPinTargets() {
    checkVisitRowTargets(name: "Invented Saved Table")
  }

  /// Before each tap, East Cafe is selected: that clears this row's selection, and centers a row that
  /// sits between West Cafe and Saved Table, so both stay on screen.
  private func checkVisitRowTargets(name: String) {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = launchCalendarApp(["-BrightLightsTripMapFrameUITest", "-BrightLightsReservationUITest"])
    selectSidebar("Next Visit", in: app)
    let details = app.buttons["Details for \(name)"]
    XCTAssertTrue(details.waitForExistence(timeout: 10), app.debugDescription)
    details.tap()
    let title = app.staticTexts["place-detail-metadata"]
    XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
    app.navigationBars.buttons["BackButton"].tap()
    func row(_ name: String) -> XCUIElement {
      app.cells.buttons.matching(NSPredicate(
        format: "label CONTAINS %@ AND NOT label BEGINSWITH %@ AND NOT label BEGINSWITH %@",
        name, "Details for", "Log visit"
      )).firstMatch
    }
    let target = row(name)
    let other = row("Invented East Cafe")
    XCTAssertTrue(target.waitForExistence(timeout: 10), app.debugDescription)
    let cell = app.cells.containing(.button, identifier: "Details for \(name)").firstMatch
    // Read as each tap is made: selecting a row scrolls the list.
    let taps: KeyValuePairs<String, () -> CGPoint> = [
      "middle": { CGPoint(x: target.frame.midX, y: target.frame.midY) },
      "trailing edge": { CGPoint(x: cell.frame.maxX - 6, y: cell.frame.midY) },
      "above the info button": { CGPoint(x: details.frame.midX, y: cell.frame.minY + 2) },
      "below the info button": { CGPoint(x: details.frame.midX, y: cell.frame.maxY - 2) }
    ]
    for (place, location) in taps {
      other.tap()
      XCTAssertTrue(other.isSelected, "\(place): \(app.debugDescription)")
      XCTAssertFalse(target.isSelected, "\(place): \(app.debugDescription)")
      let point = location()
      app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
      XCTAssertTrue(target.isSelected, "\(place) at \(point), row \(cell.frame), info \(details.frame)")
      XCTAssertFalse(title.exists, "\(place) opened the place")
    }
  }

  func testGettingHomeWithAndWithoutApartment() {
    for hasApartment in [true, false] {
      let arguments = ["-BrightLightsNextStayUITest", "-BrightLightsGettingHomeUITest"]
        + (hasApartment ? [] : ["-BrightLightsNoApartmentUITest"])
      let app = launchSeededApp(extraArguments: arguments, staySeedDate: Date())
      selectSidebar("Next Visit", in: app)
      let show = app.staticTexts["Imaginary Evening Show"].firstMatch
      XCTAssertTrue(show.waitForExistence(timeout: 10), app.debugDescription)
      let row = app.descendants(matching: .any)["listing-getting-home"].firstMatch
      if hasApartment {
        XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(row.label.contains("14 min walk home"), app.debugDescription)
      } else {
        XCTAssertFalse(row.exists, app.debugDescription)
      }
      show.tap()
      XCTAssertTrue(app.staticTexts["Performers"].waitForExistence(timeout: 10), app.debugDescription)
      let detail = app.descendants(matching: .any)["listing-detail-getting-home"].firstMatch
      if hasApartment {
        XCTAssertTrue(detail.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(detail.label.contains("Walk 14 min · Transit 22 min"), app.debugDescription)
        XCTAssertTrue(detail.label.contains("leaving about"), app.debugDescription)
      } else {
        XCTAssertFalse(detail.waitForExistence(timeout: 2), app.debugDescription)
      }
      app.terminate()
    }
  }

  func testWhileHereShowsAndOpensNextStay() {
    let seedDate = Date()
    let app = launchSeededApp(extraArguments: ["-BrightLightsNextStayUITest"], staySeedDate: seedDate)
    selectSidebar("Next Visit", in: app)
    let nextStay = app.descendants(matching: .any)["while-here-next-stay"].firstMatch
    XCTAssertTrue(nextStay.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(nextStay.label.contains("In 10 days"), app.debugDescription)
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
    selectSidebar("All Visits", in: app)
    let card = app.descendants(matching: .any)["stay-card-00000000-0000-4000-8000-000000000701"].firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription)
    card.tap()
    XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), app.debugDescription)
  }

  func testCancelledBookingIsNamedOnTheTripAndTheStayCard() {
    let seedDate = Date()
    let app = launchSeededApp(
      extraArguments: ["-BrightLightsNextStayUITest", "-BrightLightsCancelledBookingUITest"], staySeedDate: seedDate
    )
    selectSidebar("Next Visit", in: app)
    XCTAssertTrue(app.staticTexts["Invented Cancelled Show"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.staticTexts["Cancelled"].exists, app.debugDescription)
    let tile = app.buttons[dayTileID(1, after: seedDate)]
    XCTAssertTrue(tile.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(tile.label.contains("booked"), tile.label)
    selectSidebar("All Visits", in: app)
    var ny = Calendar(identifier: .gregorian)
    ny.timeZone = TimeZone(identifier: "America/New_York")!
    let day = ny.date(byAdding: .day, value: 11, to: ny.startOfDay(for: seedDate))!
    let box = app.descendants(matching: .any)["stay-glance-day-\(Int(day.timeIntervalSince1970))"].firstMatch
    XCTAssertTrue(box.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(box.label.contains("Cancelled · Invented Cancelled Show"), app.debugDescription)
  }

  func testStaysShowsSummaryAndDayOptions() {
    let seedDate = Date()
    let app = launchSeededApp(extraArguments: ["-BrightLightsNextStayUITest"], staySeedDate: seedDate)
    selectSidebar("All Visits", in: app)
    let card = app.descendants(matching: .any)["stay-card-00000000-0000-4000-8000-000000000701"].firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(card.label.contains("In 10 days · 1 option · 1 place"), app.debugDescription)
    var ny = Calendar(identifier: .gregorian)
    ny.timeZone = TimeZone(identifier: "America/New_York")!
    let arrival = ny.date(byAdding: .day, value: 10, to: ny.startOfDay(for: seedDate))!
    let day = app.descendants(matching: .any)["stay-glance-day-\(Int(arrival.timeIntervalSince1970))"].firstMatch
    XCTAssertTrue(day.exists, app.debugDescription)
    XCTAssertTrue(day.label.hasSuffix("; 1 option: 7 PM Fictional Stay Option"), app.debugDescription)
  }

  func testAllVisitsShowsHomeWeeksAndAnInventedTripBetweenVisits() {
    let app = launchCalendarApp(["-BrightLightsWeeksBetweenUITest"], seedDate: Date())
    selectSidebar("All Visits", in: app)
    let weekRows = app.descendants(matching: .any).matching(NSPredicate(
      format: "identifier BEGINSWITH %@", "weeks-between-week-"
    ))
    XCTAssertTrue(weekRows.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(weekRows.matching(NSPredicate(format: "label ENDSWITH %@", ", home")).firstMatch.exists, app.debugDescription)
    let trip = weekRows.matching(NSPredicate(format: "label CONTAINS %@", "Invented Away Trip")).firstMatch
    XCTAssertTrue(trip.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(trip.label.hasSuffix(", home"), app.debugDescription)
    let stay = app.descendants(matching: .any)["stay-card-00000000-0000-4000-8000-000000000701"].firstMatch
    XCTAssertTrue(stay.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertLessThan(trip.frame.minY, stay.frame.minY, app.debugDescription)
  }

  func testPassingAnOutsideVisitShowRemovesItFromPossibleBookings() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsNextStayUITest", "-BrightLightsOutsideVisitUITest"], staySeedDate: Date())
    selectSidebar("Possible Bookings", in: app)
    let row = app.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS %@", "Invented Outside Visit Show"
    )).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.press(forDuration: 1)
    let pass = app.buttons["Pass"]
    XCTAssertTrue(pass.waitForExistence(timeout: 5), app.debugDescription)
    pass.tap()
    XCTAssertTrue(row.waitForNonExistence(timeout: 10), app.debugDescription)
  }

  func testCalendarEventCountsAsBookedWithoutAReaction() {
    let seedDate = Date()
    let app = launchCalendarApp(["-BrightLightsCalendarBookingUITest"], seedDate: seedDate)
    selectSidebar("All Visits", in: app)
    let summary = app.descendants(matching: .any)["stay-summary-00000000-0000-4000-8000-000000000701"].firstMatch
    XCTAssertTrue(summary.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(summary.label.contains("1 of 5 nights booked"), app.debugDescription)
    let evening = app.descendants(matching: .any)[glanceDayID(0, after: seedDate)].firstMatch
    XCTAssertTrue(evening.label.contains(", booked"), evening.label)
    // The daytime event shows on its day and doesn't count.
    let daytime = app.descendants(matching: .any)[glanceDayID(2, after: seedDate)].firstMatch
    XCTAssertTrue(daytime.label.contains("Invented Calendar Errand"), daytime.label)
    XCTAssertFalse(daytime.label.contains(", booked"), daytime.label)
  }

  func testADayWithFourThingsNamesThemAllAndIsAsTallAsAnEmptyOne() {
    let seedDate = Date()
    let app = launchCalendarApp(["-BrightLightsTripPlanUITest", "-BrightLightsBusyDayUITest"], seedDate: seedDate)
    selectSidebar("All Visits", in: app)
    let busy = app.descendants(matching: .any)[glanceDayID(1, after: seedDate)].firstMatch
    XCTAssertTrue(busy.waitForExistence(timeout: 10), app.debugDescription)
    for name in ["Invented Dentist", "Invented Lunch Counter", "Invented Booked Show", "Fictional Trip Cafe"] {
      XCTAssertTrue(busy.label.contains(name), busy.label)
    }
    let empty = app.descendants(matching: .any)[glanceDayID(2, after: seedDate)].firstMatch
    XCTAssertTrue(empty.label.contains("nothing planned"), empty.label)
    XCTAssertEqual(busy.frame.minY, empty.frame.minY, accuracy: 1, app.debugDescription)
    XCTAssertEqual(busy.frame.height, empty.frame.height, accuracy: 1, app.debugDescription)
    // The label would name a thing the cell doesn't draw. Drawn, four things make a cell of about 280 points,
    // and two of them one under 180.
    XCTAssertGreaterThan(busy.frame.height, 220, app.debugDescription)
  }

  func testAllVisitsOpensNextTrip() {
    let seedDate = Date()
    let app = launchSeededApp(extraArguments: ["-BrightLightsNextStayUITest"], staySeedDate: seedDate)
    selectSidebar("All Visits", in: app)
    let row = app.descendants(matching: .any)["stay-card-00000000-0000-4000-8000-000000000701"].firstMatch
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

  func testTripMapOpensWithItsPlacesInView() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = launchSeededApp(extraArguments: ["-BrightLightsNextStayUITest", "-BrightLightsTripMapFrameUITest"],
      staySeedDate: Date())
    selectSidebar("All Visits", in: app)
    let row = app.descendants(matching: .any)["stay-card-00000000-0000-4000-8000-000000000701"].firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.tap()
    let map = app.descendants(matching: .any)["stay-trip-map"].firstMatch
    XCTAssertTrue(map.waitForExistence(timeout: 10), app.debugDescription)
    for name in ["Invented West Cafe", "Invented East Cafe"] {
      let pin = map.buttons[name]
      XCTAssertTrue(pin.waitForExistence(timeout: 10), app.debugDescription)
      XCTAssertTrue(pin.isHittable, app.debugDescription)
    }
  }

  func testTripMapDayChipScrollsTheList() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let seedDate = Date()
    let app = launchSeededApp(extraArguments: ["-BrightLightsNextStayUITest"], staySeedDate: seedDate)
    selectSidebar("Next Visit", in: app)
    XCTAssertTrue(app.descendants(matching: .any)["stay-trip-map"].firstMatch.waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["All days"].exists, app.debugDescription)
    var ny = Calendar(identifier: .gregorian)
    ny.timeZone = TimeZone(identifier: "America/New_York")!
    let secondDay = ny.date(byAdding: .day, value: 11, to: ny.startOfDay(for: seedDate))!
    let pin = app.descendants(matching: .any)["stay-trip-map"].buttons["Fictional Trip Cafe"]
    XCTAssertTrue(pin.waitForExistence(timeout: 10), app.debugDescription)
    let weekday = secondDay.formatted(Date.FormatStyle(timeZone: ny.timeZone).weekday(.wide))
    XCTAssertEqual(pin.value as? String, weekday, app.debugDescription)
    let tile = app.buttons[dayTileID(1, after: seedDate)]
    XCTAssertTrue(tile.waitForExistence(timeout: 10), app.debugDescription)
    tile.tap()
    XCTAssertTrue(tile.isSelected, app.debugDescription)
    let section = app.descendants(matching: .any)["stay-plan-day-\(Int(secondDay.timeIntervalSince1970))"].firstMatch
    XCTAssertTrue(section.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(section.isHittable, app.debugDescription)
    let allDays = app.buttons["All days"]
    XCTAssertTrue(allDays.waitForExistence(timeout: 5), app.debugDescription)
    allDays.tap()
    XCTAssertTrue(allDays.waitForNonExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(tile.isSelected, app.debugDescription)
  }

  func testTripMapDayChipScrollsToADayBelowTheFold() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let seedDate = Date()
    // Ten options on the second day push the last day below the fold. The last day holds one
    // place, too little to reach the top unless the list makes room below it.
    let app = launchCalendarApp(["-BrightLightsTripPlanUITest", "-BrightLightsTripPaddingUITest"], seedDate: seedDate)
    selectSidebar("Next Visit", in: app)
    let map = app.descendants(matching: .any)["stay-trip-map"].firstMatch
    XCTAssertTrue(map.waitForExistence(timeout: 10), app.debugDescription)
    let header = dayHeader(5, after: seedDate, in: app)
    XCTAssertFalse(header.exists && header.isHittable, app.debugDescription)
    let tile = app.buttons[dayTileID(5, after: seedDate)]
    XCTAssertTrue(tile.waitForExistence(timeout: 10), app.debugDescription)
    tile.tap()
    XCTAssertTrue(header.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(header.isHittable, app.debugDescription)
    // The list sits under the card, and the chosen day is at its top.
    XCTAssertGreaterThan(header.frame.minY, tile.frame.maxY, app.debugDescription)
    XCTAssertLessThan(header.frame.minY, tile.frame.maxY + 120, app.debugDescription)
  }

  func testADayTileStillPicksADayAfterTheListHasScrolled() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let seedDate = Date()
    let app = launchCalendarApp(["-BrightLightsTripPlanUITest", "-BrightLightsTripPaddingUITest"], seedDate: seedDate)
    selectSidebar("Next Visit", in: app)
    let tile = app.buttons[dayTileID(0, after: seedDate)]
    XCTAssertTrue(tile.waitForExistence(timeout: 10), app.debugDescription)
    let header = dayHeader(0, isFirst: true, after: seedDate, in: app)
    XCTAssertTrue(header.waitForExistence(timeout: 10), app.debugDescription)
    for _ in 0..<3 { scrollTripList(in: app) }
    XCTAssertFalse(header.exists && header.isHittable, app.debugDescription)
    XCTAssertTrue(tile.isHittable, "The card stays put: \(app.debugDescription)")
    tile.tap()
    XCTAssertTrue(header.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(header.isHittable, app.debugDescription)
  }

  func testComingBackFromADetailKeepsTheScrolledPlaceAfterADayChip() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let seedDate = Date()
    let app = launchCalendarApp(["-BrightLightsTripPlanUITest", "-BrightLightsTripPaddingUITest"], seedDate: seedDate)
    selectSidebar("Next Visit", in: app)
    let tile = app.buttons[dayTileID(1, after: seedDate)]
    XCTAssertTrue(tile.waitForExistence(timeout: 10), app.debugDescription)
    tile.tap()
    let shows = (750..<760).map { app.staticTexts["Invented Filler Show \($0)"].firstMatch }
    XCTAssertTrue(shows[0].waitForExistence(timeout: 10), app.debugDescription)
    scrollTripList(in: app)
    // The list starts under the card: take a row that's well inside it.
    let listTop = tile.frame.maxY + 64
    guard let show = shows.first(where: {
      $0.exists && $0.isHittable && $0.frame.minY > listTop && $0.frame.maxY < app.frame.maxY - 20
    }) else {
      return XCTFail("No filler show is on screen: \(app.debugDescription)")
    }
    let scrolledTo = show.frame.minY
    show.tap()
    XCTAssertTrue(app.staticTexts["Performers"].waitForExistence(timeout: 10), app.debugDescription)
    app.navigationBars.buttons["BackButton"].tap()
    XCTAssertTrue(app.staticTexts["Performers"].waitForNonExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(show.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(show.frame.minY, scrolledTo, accuracy: 40, app.debugDescription)
  }

  func testBookingARunPlacesItOnTheSelectedDay() {
    let seedDate = Date()
    let app = launchSeededApp(extraArguments: ["-BrightLightsNextStayUITest", "-BrightLightsRunNightUITest"], staySeedDate: seedDate)
    selectSidebar("Next Visit", in: app)
    let run = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fictional Run")).firstMatch
    XCTAssertTrue(run.waitForExistence(timeout: 10), app.debugDescription)
    run.tap()
    let booked = app.buttons["Booked"]
    XCTAssertTrue(booked.waitForExistence(timeout: 10), app.debugDescription)
    booked.tap()
    let day = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Day,")).firstMatch
    XCTAssertTrue(day.waitForExistence(timeout: 10), app.debugDescription)
    day.tap()
    var ny = Calendar(identifier: .gregorian)
    ny.timeZone = TimeZone(identifier: "America/New_York")!
    let second = ny.date(byAdding: .day, value: 11, to: ny.startOfDay(for: seedDate))!
    let label = second.formatted(Date.FormatStyle(timeZone: ny.timeZone).weekday(.wide).month().day())
    let choice = app.buttons[label]
    XCTAssertTrue(choice.waitForExistence(timeout: 10), app.debugDescription)
    choice.tap()
    app.buttons["Save"].tap()
    selectSidebar("All Visits", in: app)
    let card = app.descendants(matching: .any)["stay-card-00000000-0000-4000-8000-000000000701"].firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription)
    card.tap()
    let section = app.descendants(matching: .any)["stay-plan-day-\(Int(second.timeIntervalSince1970))"].firstMatch
    XCTAssertTrue(section.waitForExistence(timeout: 10), app.debugDescription)
    let booking = app.buttons.matching(NSPredicate(
      format: "identifier == %@ AND label CONTAINS %@ AND label CONTAINS[c] %@",
      "stay-plan-day-\(Int(second.timeIntervalSince1970))", "Fictional Run", "time not stated")).firstMatch
    XCTAssertTrue(booking.waitForExistence(timeout: 10), app.debugDescription)
  }

  func testMarkBookedBooksTheMatchedListing() {
    let app = launchCalendarApp(["-BrightLightsMarkBookedUITest"])
    selectSidebar("Next Visit", in: app)
    let offer = app.buttons["Link to Fictional Stay Option"]
    XCTAssertTrue(offer.waitForExistence(timeout: 10), app.debugDescription)
    let booked = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Fictional Stay Option", "Booked")
    XCTAssertFalse(app.buttons.matching(booked).firstMatch.exists, app.debugDescription)
    offer.tap()
    XCTAssertTrue(offer.waitForNonExistence(timeout: 10), app.debugDescription)
    let listing = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fictional Stay Option")).firstMatch
    XCTAssertTrue(listing.waitForExistence(timeout: 10), app.debugDescription)
    listing.tap()
    let reaction = app.buttons["Booked"]
    XCTAssertTrue(reaction.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(reaction.isSelected, app.debugDescription)
    selectSidebar("All Visits", in: app)
    let card = app.descendants(matching: .any)["stay-card-00000000-0000-4000-8000-000000000701"].firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(card.label.contains("1 of 5 nights booked"), app.debugDescription)
  }

  func testReservationFoldsIntoThePinnedRowAndNotThisSplitsIt() {
    let app = launchCalendarApp(["-BrightLightsReservationUITest"])
    selectSidebar("Next Visit", in: app)
    let folded = app.buttons.matching(NSPredicate(
      format: "label BEGINSWITH %@ AND label CONTAINS %@", "7 PM, Invented Reservation Room", "Dinner"
    ))
    XCTAssertTrue(folded.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(folded.count, 1, app.debugDescription)
    XCTAssertFalse(app.buttons["Log visit to Invented Reservation Room"].exists, app.debugDescription)
    let eventTitle = app.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS %@", "Dinner at Invented Reservation Room"
    )).firstMatch
    XCTAssertFalse(eventTitle.exists, app.debugDescription)

    folded.firstMatch.press(forDuration: 1.2)
    XCTAssertTrue(app.buttons["Log visit"].waitForExistence(timeout: 5), app.debugDescription)
    let notThis = app.buttons["Not this"]
    XCTAssertTrue(notThis.waitForExistence(timeout: 5), app.debugDescription)
    notThis.tap()
    XCTAssertTrue(eventTitle.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(folded.firstMatch.waitForNonExistence(timeout: 10), app.debugDescription)
    // The place is still pinned to the day.
    XCTAssertTrue(app.buttons["Details for Invented Reservation Room"].exists, app.debugDescription)
  }

  func testLogVisitIsOnTheRowFromTheDayItself() {
    // The stay arrived yesterday, so the reservation's day is today.
    var newYork = Calendar(identifier: .gregorian)
    newYork.timeZone = TimeZone(identifier: "America/New_York")!
    let elevenDaysAgo = newYork.date(byAdding: .day, value: -11, to: newYork.startOfDay(for: Date()))!
    let app = launchCalendarApp(["-BrightLightsReservationUITest"], seedDate: elevenDaysAgo)
    selectSidebar("Current Visit", in: app)
    XCTAssertTrue(app.buttons["Log visit to Invented Reservation Room"].waitForExistence(timeout: 10),
      app.debugDescription)
  }

  func testLoggingAReservationVisitPinsThePlaceAndReadsWent() {
    let seedDate = Date()
    let app = launchCalendarApp(["-BrightLightsReservationUITest"], seedDate: seedDate)
    selectSidebar("Next Visit", in: app)
    let details = app.buttons["Details for Invented Saved Table"]
    XCTAssertTrue(details.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(app.buttons["Log visit"].exists, app.debugDescription)
    // Ten days out, Log visit is in the row's menu.
    let reservation = app.cells.containing(.button, identifier: "Details for Invented Saved Table").firstMatch
    XCTAssertTrue(reservation.exists, app.debugDescription)
    reservation.press(forDuration: 1.2)
    let logVisit = app.buttons["Log visit"]
    XCTAssertTrue(logVisit.waitForExistence(timeout: 5), app.debugDescription)
    logVisit.tap()
    XCTAssertTrue(app.navigationBars["Log visit"].waitForExistence(timeout: 10), app.debugDescription)
    app.navigationBars["Log visit"].buttons["Save"].tap()

    let went = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Went ·")).firstMatch
    XCTAssertTrue(went.waitForExistence(timeout: 10), app.debugDescription)
    let pinned = app.descendants(matching: .any).matching(NSPredicate(
      format: "identifier == %@ AND label CONTAINS %@ AND label CONTAINS %@ AND label CONTAINS %@",
      planDayID(2, after: seedDate), "Invented Saved Table", "Dinner", "7 PM"
    )).firstMatch
    XCTAssertTrue(pinned.exists, app.debugDescription)
  }

  func testMyNewYorkCalendarAppearsBesideSharedEventsOnStay() {
    let seedDate = Date()
    let app = launchSeededApp(
      extraArguments: ["-BrightLightsNextStayUITest", "-BrightLightsCalendarUITest", "-BrightLightsTripPlanUITest",
        "-BrightLightsMyNewYorkUITest", "-brightLightsReadCalendar", "invented-shared",
        "-brightLightsMyNewYorkCalendar", "invented-home"],
      staySeedDate: seedDate
    )
    selectSidebar("All Visits", in: app)
    let card = app.descendants(matching: .any)["stay-card-00000000-0000-4000-8000-000000000701"].firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription)
    card.tap()
    for title in ["Invented Dentist", "Invented My New York Event"] {
      let row = app.descendants(matching: .any).matching(NSPredicate(
        format: "identifier == %@ AND label CONTAINS %@", planDayID(1, after: seedDate), title
      )).firstMatch
      XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    }
  }

  func testReadFromOffLeavesOneSetupLineAndTheOtherRows() {
    // No launch argument names the calendar: it would override what Settings writes.
    let app = launchSeededApp(
      extraArguments: ["-BrightLightsNextStayUITest", "-BrightLightsCalendarUITest", "-BrightLightsTripPlanUITest"],
      staySeedDate: Date()
    )
    func setReadFrom(on: Bool) {
      selectSidebar("Settings", in: app)
      openSettingsPane("Errands and calendar", in: app)
      let control = app.switches["Read from"]
      XCTAssertTrue(control.waitForExistence(timeout: 10), app.debugDescription)
      let switchControl = control.switches.firstMatch
      // The chosen calendar lives in UserDefaults, which outlives a test on its simulator clone.
      if on, control.value as? String == "1" { switchControl.tap() }
      switchControl.tap()
      if on {
        XCTAssertTrue(app.buttons["Invented Shared"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["Invented Shared"].tap()
        XCTAssertTrue(app.navigationBars["Read from"].waitForNonExistence(timeout: 10), app.debugDescription)
      } else {
        XCTAssertTrue(app.buttons["read-calendar-row"].waitForNonExistence(timeout: 10), app.debugDescription)
      }
    }
    let event = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Invented Dentist"))
      .firstMatch
    let setup = app.staticTexts.matching(NSPredicate(format: "label == %@", "Choose a calendar in Settings to see it here"))

    setReadFrom(on: true)
    selectSidebar("Next Visit", in: app)
    XCTAssertTrue(event.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(setup.count, 0, app.debugDescription)

    setReadFrom(on: false)
    selectSidebar("Next Visit", in: app)
    XCTAssertTrue(setup.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(setup.count, 1, app.debugDescription)
    XCTAssertFalse(event.exists, app.debugDescription)
    for kept in ["Invented Booked Show", "Fictional Trip Cafe", "Invented Day Option"] {
      let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", kept)).firstMatch
      XCTAssertTrue(row.exists, "\(kept) is gone: \(app.debugDescription)")
    }
  }

  func testBookedShowWithoutTimeSaysTimeNotStated() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsNextStayUITest", "-BrightLightsUntimedShowUITest"])
    selectSidebar("Next Visit", in: app)
    let row = app.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS[c] %@ AND label CONTAINS[c] %@", "Invented Untimed Show", "time not stated"
    )).firstMatch
    for _ in 0..<8 where !row.exists { scrollTripList(in: app) }
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(row.label.contains("12:00 AM"), app.debugDescription)
  }

  func testWhileHereListsEveryDayWithOptionsLast() {
    let seedDate = Date()
    let app = launchCalendarApp(["-BrightLightsTripPlanUITest"], seedDate: seedDate)
    selectSidebar("Next Visit", in: app)

    func inDay(_ day: Int, _ label: String) -> XCUIElement {
      app.descendants(matching: .any).matching(NSPredicate(
        format: "identifier == %@ AND label CONTAINS %@", planDayID(day, after: seedDate), label
      )).firstMatch
    }
    let option = inDay(1, "Invented Day Option")
    XCTAssertTrue(option.waitForExistence(timeout: 10), app.debugDescription)
    for fixed in ["Invented Dentist", "Invented Booked Show", "Fictional Trip Cafe"] {
      let element = inDay(1, fixed)
      XCTAssertTrue(element.exists, app.debugDescription)
      XCTAssertLessThan(element.frame.minY, option.frame.minY, "\(fixed) isn't above the options")
    }

    XCTAssertTrue(inDay(0, "Fictional Stay Option").exists, app.debugDescription)
    for day in 2...4 {
      let empty = inDay(day, "Nothing planned")
      for _ in 0..<6 where !empty.exists { scrollTripList(in: app) }
      XCTAssertTrue(empty.exists, "Day \(day) doesn't say Nothing planned: \(app.debugDescription)")
    }
    let last = inDay(5, "Invented Last Night Bar")
    for _ in 0..<6 where !last.exists { scrollTripList(in: app) }
    XCTAssertTrue(last.exists, app.debugDescription)
    let through = app.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS %@", "Through \(shortDay(30, after: seedDate))"
    )).firstMatch
    for _ in 0..<6 where !through.exists { scrollTripList(in: app) }
    XCTAssertTrue(through.exists, app.debugDescription)
    let onAllWeek = app.staticTexts["On all week"]
    XCTAssertTrue(onAllWeek.exists, app.debugDescription)
    XCTAssertGreaterThan(through.frame.minY, onAllWeek.frame.minY, app.debugDescription)
  }

  func testTappingATripMapPinSelectsAndShowsItsRow() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let seedDate = Date()
    let app = launchCalendarApp(["-BrightLightsTripPlanUITest", "-BrightLightsTripPaddingUITest"], seedDate: seedDate)
    selectSidebar("Next Visit", in: app)
    let map = app.descendants(matching: .any)["stay-trip-map"]
    XCTAssertTrue(map.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    let row = app.descendants(matching: .any).matching(NSPredicate(
      format: "identifier == %@ AND label CONTAINS %@", planDayID(5, after: seedDate), "Invented Last Night Bar"
    )).firstMatch
    XCTAssertFalse(row.exists && row.isHittable, app.debugDescription)
    let pin = map.buttons["Invented Last Night Bar"]
    XCTAssertTrue(pin.waitForExistence(timeout: 10), app.debugDescription)
    let unselectedWidth = pin.frame.width
    pin.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(row.isHittable, app.debugDescription)
    XCTAssertGreaterThan(pin.frame.width, unselectedWidth, app.debugDescription)
  }

  func testGotItFromTheStaysPlanShowsBookedOnThatDay() {
    let seedDate = Date()
    let app = launchSeededApp(
      extraArguments: ["-BrightLightsNextStayUITest", "-BrightLightsTableTryUITest"], staySeedDate: seedDate)
    selectSidebar("Next Visit", in: app)
    let trying = app.buttons["stay-table-try-00000000-0000-4000-8000-000000000760"]
    XCTAssertTrue(app.descendants(matching: .any)["stay-trip-map"].firstMatch.waitForExistence(timeout: 10))
    for _ in 0..<8 where !(trying.exists && trying.isHittable) { scrollTripList(in: app) }
    XCTAssertTrue(trying.exists && trying.isHittable, app.debugDescription)
    XCTAssertTrue(trying.label.contains("Open now"), app.debugDescription)

    trying.press(forDuration: 1.2)
    let gotIt = app.buttons["Got it"]
    XCTAssertTrue(gotIt.waitForExistence(timeout: 5), app.debugDescription)
    gotIt.tap()
    let sheet = app.navigationBars["Got it"]
    XCTAssertTrue(sheet.waitForExistence(timeout: 10), app.debugDescription)
    sheet.buttons["Save"].tap()

    XCTAssertTrue(trying.waitForNonExistence(timeout: 10), app.debugDescription)
    // Save keeps the first night, which is above the section.
    let booked = app.descendants(matching: .any).matching(NSPredicate(
      format: "identifier == %@ AND label CONTAINS %@ AND label CONTAINS %@",
      planDayID(0, after: seedDate), "Invented Table House", "Booked"
    )).firstMatch
    for _ in 0..<8 where !booked.exists { scrollTripListBack(in: app) }
    XCTAssertTrue(booked.waitForExistence(timeout: 10), app.debugDescription)
  }

  func testNotThisTimeInPossibleBookingsOffersTryAfterAll() {
    let app = launchSeededApp(
      extraArguments: ["-BrightLightsNextStayUITest", "-BrightLightsTableTryUITest"], staySeedDate: Date())
    selectSidebar("Possible Bookings", in: app)
    let skip = app.buttons["Not this time"].firstMatch
    XCTAssertTrue(skip.waitForExistence(timeout: 10), app.debugDescription)
    skip.tap()
    XCTAssertTrue(skip.waitForNonExistence(timeout: 10), app.debugDescription)
    let row = app.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS %@", "Invented Table House")).firstMatch
    XCTAssertTrue(row.waitForNonExistence(timeout: 10), app.debugDescription)
    selectSidebar("Next Visit", in: app)
    let retry = app.buttons["Try after all"].firstMatch
    XCTAssertTrue(app.descendants(matching: .any)["stay-trip-map"].firstMatch.waitForExistence(timeout: 10))
    for _ in 0..<8 where !(retry.exists && retry.isHittable) { scrollTripList(in: app) }
    XCTAssertTrue(retry.exists && retry.isHittable, app.debugDescription)
  }

  func testAWaitingTryInDeadlinesOffersTheCalendarNotTheAnswers() {
    // The stay starts 35 days out, so booking 30 days ahead hasn't opened for any night.
    let app = launchSeededApp(
      extraArguments: ["-BrightLightsNextStayUITest", "-BrightLightsTableTryUITest"],
      staySeedDate: Date().addingTimeInterval(25 * 86_400))
    selectSidebar("Possible Bookings", in: app)
    let row = app.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS %@", "Invented Table House")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.buttons["Add to Calendar"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(app.buttons["Got it"].exists, app.debugDescription)
    XCTAssertFalse(app.buttons["Not this time"].exists, app.debugDescription)
  }

  func testPossibleBookingsListsDeadlinesWithoutStays() {
    let seedDate = Date()
    let app = launchCalendarApp(["-BrightLightsTripPlanUITest"], seedDate: seedDate)
    selectSidebar("Possible Bookings", in: app)
    let header = app.staticTexts["Opening"]
    let sale = app.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS %@", "Invented On Sale Show"
    )).firstMatch
    XCTAssertTrue(header.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(sale.exists, app.debugDescription)
    XCTAssertLessThan(header.frame.minY, sale.frame.minY, app.debugDescription)
    var ny = Calendar(identifier: .gregorian)
    ny.timeZone = TimeZone(identifier: "America/New_York")!
    let arrival = ny.date(byAdding: .day, value: 10, to: ny.startOfDay(for: seedDate))!
    let departure = ny.date(byAdding: .day, value: 5, to: arrival)!
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = ny.timeZone
    formatter.dateFormat = "MMM d"
    let end = ny.isDate(arrival, equalTo: departure, toGranularity: .month)
      ? String(ny.component(.day, from: departure)) : formatter.string(from: departure)
    let title = "\(formatter.string(from: arrival))–\(end)"
    let stays = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title))
    XCTAssertEqual(stays.count, 0, app.debugDescription)
    selectSidebar("All Visits", in: app)
    XCTAssertTrue(stays.firstMatch.waitForExistence(timeout: 10), "The stay's title is \(title)")
  }

  func testStaysSaysWhenNoWeekStandsOut() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsNextStayUITest"], staySeedDate: Date())
    selectSidebar("All Visits", in: app)
    let line = app.staticTexts["No week stands out yet. Little we'd want is announced that far ahead."]
    XCTAssertTrue(line.waitForExistence(timeout: 10), app.debugDescription)
    let card = app.descendants(matching: .any)["stay-card-00000000-0000-4000-8000-000000000701"].firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertGreaterThan(line.frame.minY, card.frame.maxY, app.debugDescription)
    XCTAssertFalse(app.buttons["Add this stay"].exists, app.debugDescription)
  }

  func testAddThisStayOpensTheEditorWithTheWeekTentative() {
    let seedDate = Date()
    let app = launchSeededApp(extraArguments: ["-BrightLightsFarListingUITest"])
    selectSidebar("All Visits", in: app)
    let add = app.buttons["Add this stay"].firstMatch
    XCTAssertTrue(add.waitForExistence(timeout: 10), app.debugDescription)
    add.tap()
    XCTAssertTrue(app.navigationBars["New stay"].waitForExistence(timeout: 10), app.debugDescription)
    let departure = app.descendants(matching: .any).matching(NSPredicate(
      format: "label CONTAINS %@ AND (label CONTAINS %@ OR value CONTAINS %@)", "Departure", "Tentative", "Tentative"
    )).firstMatch
    XCTAssertTrue(departure.exists, app.debugDescription)
    // The listing is 30 days out, so the earliest week that holds it runs from day 23 to day 30.
    var newYork = Calendar(identifier: .gregorian)
    newYork.timeZone = TimeZone(identifier: "America/New_York")!
    for offset in [23, 30] {
      let day = newYork.date(byAdding: .day, value: offset, to: newYork.startOfDay(for: seedDate))!
      let text = day.formatted(Date.FormatStyle(timeZone: newYork.timeZone).month(.abbreviated).day().year())
      let picked = app.descendants(matching: .any).matching(NSPredicate(
        format: "label CONTAINS %@ OR value CONTAINS %@", text, text
      )).firstMatch
      XCTAssertTrue(picked.waitForExistence(timeout: 5), "No date picker reads \(text): \(app.debugDescription)")
    }
  }

  func testArtistPlaysShowOnTheReviewRowAndTheDetail() {
    let app = launchSeededApp(extraArguments: ["-BrightLightsArtistPlaysUITest"])
    selectSidebar("Events to Review", in: app)
    let line = "Jon played 42× · Invented Harbor Lights"
    let row = app.buttons.matching(NSPredicate(
      format: "label CONTAINS %@ AND label CONTAINS %@", "Invented Harbor Show", line
    )).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    row.tap()
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Keep 1")).firstMatch.tap()

    selectSidebar("Possible Bookings", in: app)
    let menu = app.navigationBars.buttons["More"]
    XCTAssertTrue(menu.waitForExistence(timeout: 10), app.debugDescription)
    menu.tap()
    let everything = app.buttons["Show everything"]
    XCTAssertTrue(everything.waitForExistence(timeout: 10), app.debugDescription)
    everything.tap()
    let listing = app.staticTexts["Invented Harbor Show"].firstMatch
    XCTAssertTrue(listing.waitForExistence(timeout: 10), app.debugDescription)
    listing.tap()
    XCTAssertTrue(app.staticTexts["Performers"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.staticTexts[line].exists, app.debugDescription)
  }

  func testAPlaceWhoseBookingIsOpenShowsBookAndItsNameOpensThePlace() {
    let app = launchSeededApp(
      extraArguments: ["-BrightLightsNextStayUITest", "-BrightLightsOpenBookingUITest"], staySeedDate: Date())
    selectSidebar("Possible Bookings", in: app)
    XCTAssertTrue(app.staticTexts["Open now"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.buttons["Book"].waitForExistence(timeout: 10), app.debugDescription)
    let name = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Invented Booking Bar")).firstMatch
    XCTAssertTrue(name.waitForExistence(timeout: 10), app.debugDescription)
    name.tap()
    XCTAssertTrue(app.staticTexts["place-detail-metadata"].waitForExistence(timeout: 10), app.debugDescription)
  }

  private func launchCalendarApp(_ scenario: [String], seedDate: Date = Date()) -> XCUIApplication {
    launchSeededApp(
      extraArguments: ["-BrightLightsNextStayUITest", "-BrightLightsCalendarUITest",
        "-brightLightsReadCalendar", "invented-shared"] + scenario,
      staySeedDate: seedDate
    )
  }

  /// The trip's list is left of the map; a swipe at the window's center can land on the map.
  private func scrollTripList(in app: XCUIApplication) {
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.75))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.35)))
  }

  private func scrollTripListBack(in app: XCUIApplication) {
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.35))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.75)))
  }

  private func dayTileID(_ day: Int, after seedDate: Date) -> String {
    "stay-card-day-\(Int(stayDay(day, after: seedDate).date.timeIntervalSince1970))"
  }

  /// The day's header text, which names the month on the stay's first day and on the 1st.
  private func dayHeader(_ day: Int, isFirst: Bool = false, after seedDate: Date, in app: XCUIApplication) -> XCUIElement {
    let value = stayDay(day, after: seedDate)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = value.timeZone
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = value.timeZone
    formatter.dateFormat = isFirst || calendar.component(.day, from: value.date) == 1 ? "EEEE, MMM d" : "EEEE d"
    return app.staticTexts.matching(NSPredicate(
      format: "identifier == %@ AND label ==[c] %@", planDayID(day, after: seedDate), formatter.string(from: value.date)
    )).firstMatch
  }

  private func stayDay(_ day: Int, after seedDate: Date) -> (date: Date, timeZone: TimeZone) {
    var newYork = Calendar(identifier: .gregorian)
    newYork.timeZone = TimeZone(identifier: "America/New_York")!
    return (newYork.date(byAdding: .day, value: 10 + day, to: newYork.startOfDay(for: seedDate))!, newYork.timeZone)
  }

  private func glanceDayID(_ day: Int, after seedDate: Date) -> String {
    "stay-glance-day-\(Int(stayDay(day, after: seedDate).date.timeIntervalSince1970))"
  }

  private func planDayID(_ day: Int, after seedDate: Date) -> String {
    "stay-plan-day-\(Int(stayDay(day, after: seedDate).date.timeIntervalSince1970))"
  }

  private func shortDay(_ day: Int, after seedDate: Date) -> String {
    let value = stayDay(day, after: seedDate)
    return value.date.formatted(Date.FormatStyle(timeZone: value.timeZone).month(.abbreviated).day())
  }

}
