import XCTest

@MainActor
final class StaysUITests: BrightLightsUITestCase {
  func testGettingHomeWithAndWithoutApartment() {
    for hasApartment in [true, false] {
      let arguments = ["-BrightLightsNextStayUITest", "-BrightLightsGettingHomeUITest"]
        + (hasApartment ? [] : ["-BrightLightsNoApartmentUITest"])
      let app = launchSeededApp(extraArguments: arguments, staySeedDate: Date())
      selectSidebar("While we're here", in: app)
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
    let pin = app.descendants(matching: .any)["stay-trip-map"].buttons["Fictional Trip Cafe"]
    XCTAssertTrue(pin.waitForExistence(timeout: 10), app.debugDescription)
    let weekday = secondDay.formatted(Date.FormatStyle(timeZone: ny.timeZone).weekday(.wide))
    XCTAssertEqual(pin.value as? String, weekday, app.debugDescription)
    let chip = app.buttons[label]
    XCTAssertTrue(chip.waitForExistence(timeout: 10), app.debugDescription)
    chip.tap()
    let section = app.descendants(matching: .any)["stay-plan-day-\(Int(secondDay.timeIntervalSince1970))"].firstMatch
    XCTAssertTrue(section.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(section.isHittable, app.debugDescription)
  }

}
