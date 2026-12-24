import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct BLRefreshContractTests {
  @Test func lookupFieldsAndNotesAreValidated() throws {
    let prefix = #"{"places":[{"ref":"abc","name":"Cafe Invented","#
    let searched = try BLRefreshContract.decode(prefix + #""not_found":["status","booking"],"note":"Pages disagree."}]}"#)
    #expect(searched.places[0].searchedFields == [.status, .booking])
    let emptyList = try BLRefreshContract.decode(prefix + #""not_found":[],"status":{"value":"open","source":"https://example.test","quote":"Open"}}]}"#)
    #expect(emptyList.places[0].searchedFields == [.status])
    let note = try BLRefreshContract.decode(prefix + #""note":"Site unavailable.","nothing_found":true}]}"#)
    #expect(note.places[0].searchedFields.isEmpty)
    let legacy = try BLRefreshContract.decode(prefix + #""nothing_found":true}]}"#)
    #expect(legacy.places[0].searchedFields == Set(RefreshField.allCases))
    #expect(throws: (any Error).self) {
      try BLRefreshContract.decode(prefix + #""not_found":["status"],"status":{"value":"open","source":"https://example.test","quote":"Open"}}]}"#)
    }
    #expect(throws: (any Error).self) {
      try BLRefreshContract.decode(prefix + #""not_found":["unknown"]}]}"#)
    }
    #expect(throws: (any Error).self) {
      try BLRefreshContract.decode(prefix + "\"note\":\"" + String(repeating: "x", count: 301) + "\"}]}")
    }
  }
  @Test func decodesEveryBookingRuleAndHeaderlessWarning() throws {
    let rules = [
      #"{"kind":"days_ahead","days":30,"time":"09:00"}"#,
      #"{"kind":"same_day_months_ahead","months":1,"time":"10:00"}"#,
      #"{"kind":"monthly","day_of_month":1,"months_ahead":1,"time":"12:00"}"#,
      #"{"kind":"fixed","at":"2027-03-15T10:00"}"#,
      #"{"kind":"any_time"}"#,
      #"{"kind":"no_reservations"}"#
    ]
    for rule in rules {
      let text = "{\"places\":[{\"ref\":\"a1b2c3d4\",\"name\":\"Cafe Invented\",\"booking\":{\"rule\":\(rule),\"source\":\"https://example.test/book\",\"quote\":\"Reservations open here.\"}}]}"
      #expect(try BLRefreshContract.decode(text).places.count == 1)
    }
    let unmarked = try BLRefreshContract.decode(#"{"places":[{"ref":"a1b2c3d4","name":"Cafe Invented","nothing_found":true}]}"#)
    #expect(unmarked.warnings == ["Missing BL-REFRESH v1 contract line."])
  }

  @Test func reportsFieldErrorsWithThePlaceRef() throws {
    let invalid = [
      #""price":{"value":5,"source":"https://example.test","quote":"$$"}"#,
      #""hours":{"lines":["somewhere noonish"],"source":"https://example.test","quote":"Hours"}"#,
      #""status":{"value":"closed","source":"http://example.test","quote":"Closed"}"#,
      #""booking":{"rule":{"kind":"days_ahead","days":366},"source":"https://example.test","quote":"30 days"}"#,
      #""nothing_found":true,"known_for":{"value":"Pasta","source":"https://example.test"}"#
    ]
    for finding in invalid {
      let text = "{\"places\":[{\"ref\":\"a1b2c3d4\",\"name\":\"Cafe Invented\",\(finding)}]}"
      #expect(throws: BLRefreshContract.ContractError.self) { try BLRefreshContract.decode(text) }
      do { _ = try BLRefreshContract.decode(text) }
      catch { #expect(error.localizedDescription.contains("a1b2c3d4"), "\(error.localizedDescription)") }
    }
  }

  @Test func collectsProblemsAndAcceptsLongHoursQuotes() throws {
    let raw = #"{"places":[{"ref":"first","name":"One","price":{"value":5,"source":"https://example.test","quote":"Price"},"hours":{"lines":["bad"],"source":"https://example.test","quote":"Hours"}},{"ref":"second","name":"Two","status":{"value":"wrong","source":"https://example.test","quote":"Status"},"menu":{"url":"http://example.test"}}]}"#
    do { _ = try BLRefreshContract.decode(raw); Issue.record("Expected four problems") }
    catch { #expect(error.localizedDescription.components(separatedBy: "\n").count == 4) }
    for length in [600, 601] {
      let quote = String(repeating: "x", count: length)
      let text = #"{"places":[{"ref":"first","name":"One","hours":{"lines":["Tu-Th 17:30-22:00","Fr 12:00-15:00","Fr 17:30-23:00","Sa 18:00-02:00"],"source":"https://example.test","quote":"\#(quote)"}}]}"#
      if length == 600 { #expect(throws: Never.self) { try BLRefreshContract.decode(text) } }
      else { #expect(throws: BLRefreshContract.ContractError.self) { try BLRefreshContract.decode(text) } }
    }
  }

  @Test func reportsMalformedRowsAndIndependentErrorsTogether() throws {
    let badRow = #"{"places":[null,{"ref":"second","name":"Two","hours":{"lines":["bad"],"source":"https://example.test","quote":"Hours"}}]}"#
    do { _ = try BLRefreshContract.decode(badRow); Issue.record("Expected errors") }
    catch { #expect(error.localizedDescription.contains("places[0]")); #expect(error.localizedDescription.contains("hours line")) }
    let badHours = #"{"places":[{"ref":"first","name":"One","hours":{"lines":["bad"],"source":"http://example.test"}}]}"#
    do { _ = try BLRefreshContract.decode(badHours); Issue.record("Expected errors") }
    catch { #expect(error.localizedDescription.contains("hours.quote")); #expect(error.localizedDescription.contains("hours source")); #expect(error.localizedDescription.contains("hours line")) }
    let conflict = #"{"places":[{"ref":"first","name":"One","nothing_found":true,"menu":{"url":"https://example.test"},"price":{"value":5,"source":"https://example.test","quote":"Price"}}]}"#
    do { _ = try BLRefreshContract.decode(conflict); Issue.record("Expected errors") }
    catch { #expect(error.localizedDescription.contains("price must")); #expect(error.localizedDescription.contains("include findings")) }
    let badSecond = #"{"places":[{"ref":"first","name":"One","nothing_found":true},{"ref":"second","name":"Two","booking":{"rule":{"kind":"days_ahead","days":30,"time":"wrong"},"source":"https://example.test","quote":"Book"}}]}"#
    do { _ = try BLRefreshContract.decode(badSecond); Issue.record("Expected error") }
    catch { #expect(error.localizedDescription.contains("places[1].booking.rule.time")) }
  }

  @Test func reportsOneProblemOnceAndNeverHidesTheNext() throws {
    let ok = #""source":"https://example.test","quote":"Quoted""#
    let findings = #""status":{"value":"open",\#(ok)},"price":{"value":2,\#(ok)},"menu":{"url":"https://example.test"}"#
    let cases: [(place: String, problems: [String])] = [
      (#""ref":"r1",\#(findings)"#, ["place r1: Could not decode BL-REFRESH JSON: places[0].name is required."]),
      (#""ref":"r1","name":"",\#(findings)"#, ["place r1: ref and name are required."]),
      (#""ref":"r1","name":"One","ratings":[]"#, ["place r1: include findings or nothing_found: true, not both."]),
      (#""ref":"r1","name":"One","ratings":[],"hours":null"#, ["place r1: include findings or nothing_found: true, not both."]),
      (#""ref":"r1","name":"One","hours":{"lines":[5,"bad"],"source":"http://example.test","quote":"Hours"}"#, [
        "place r1: Could not decode BL-REFRESH JSON: places[0].hours.lines[0] must be String.",
        "place r1: hours source must be an https URL.",
        "place r1: hours line 2, 'bad', doesn't parse; use 'Tu-Th 17:30-22:00'."
      ]),
      (#""ref":"r1","name":"One","known_for":{"value":"Noodles","dishes":[5],"source":"http://example.test"}"#, [
        "place r1: Could not decode BL-REFRESH JSON: places[0].known_for.dishes[0] must be String.",
        "place r1: known_for source must be an https URL."
      ])
    ]
    for (place, problems) in cases {
      #expect(throws: BLRefreshContract.ContractError.message(problems.joined(separator: "\n"))) {
        try BLRefreshContract.decode("{\"places\":[{\(place)}]}")
      }
    }
  }

  @Test func nameFoldContainmentAndMismatch() {
    #expect(BLRefreshContract.validateName("Cafe Invented", matches: "Café Invented"))
    #expect(BLRefreshContract.validateName("Invented", matches: "The Invented Café"))
    #expect(!BLRefreshContract.validateName("Different Place", matches: "Invented Café"))
  }

  @Test func refIsStableAndCollisionNamesBothPlaces() throws {
    let now = Date(timeIntervalSince1970: 1)
    let household = UUID()
    let first = Place(id: UUID(), householdID: household, name: "First Invented", latitude: 0, longitude: 0, createdAt: now, updatedAt: now)
    let second = Place(id: UUID(), householdID: household, name: "Second Invented", latitude: 0, longitude: 0, createdAt: now, updatedAt: now)
    let firstRef = PlaceRefreshQueue.ref(for: first.id)
    #expect(firstRef == PlaceRefreshQueue.ref(for: first.id))
    #expect(throws: BLRefreshContract.ContractError.self) {
      try PlaceRefreshQueue.resolve("same-ref", in: [first, second], using: { _ in "same-ref" })
    }
    do { _ = try PlaceRefreshQueue.resolve("same-ref", in: [first, second], using: { _ in "same-ref" }) }
    catch { #expect(error.localizedDescription.contains("First Invented")); #expect(error.localizedDescription.contains("Second Invented")) }
  }

  @Test func everyRuleFailsNamingThePlace() throws {
    let long = String(repeating: "a", count: 601)
    let ok = #""source":"https://example.test","quote":"Quoted""#
    let invalid: [(finding: String, message: String)] = [
      (#""status":{"value":"shut",\#(ok)}"#, "status must be"),
      (#""status":{"value":"open","source":"https://example.test"}"#, "status quote"),
      (#""hours":{"lines":["Tu-Th 17:30-22:00"],"source":"https://example.test","quote":"\#(long)"}"#, "hours quote"),
      (#""hours":{"lines":[],\#(ok)}"#, "at least one line"),
      (#""hours":{"lines":["Mo closed","Tues-Thurs 5:30-10"],\#(ok)}"#, "hours line 2, 'Tues-Thurs 5:30-10', doesn't parse"),
      (#""hours":{"lines":["Tu-Th"],\#(ok)}"#, "hours line 1"),
      (#""hours":{"lines":["Tu - Th 17:30-22:00"],\#(ok)}"#, "hours line 1"),
      (#""website":{"value":"http://example.test","source":"https://example.test"}"#, "website must be"),
      (#""price":{"value":0,\#(ok)}"#, "price must be 1–4"),
      (#""price":{"value":2,"source":"https://example.test"}"#, "price quote"),
      (#""known_for":{"value":"\#(long)","source":"https://example.test"}"#, "known_for must be"),
      (#""known_for":{"value":"Noodles","dishes":["a","b","c","d","e","f"],"source":"https://example.test"}"#, "five dishes"),
      (#""known_for":{"value":"Noodles","source":"ftp://example.test"}"#, "known_for source"),
      ("\"ratings\":[" + Array(repeating: #"{"site":"Invented","value":4,"scale":5,"count":10,"url":"https://example.test"}"#, count: 7).joined(separator: ",") + "]", "six ratings"),
      (#""ratings":[{"site":"Invented","value":6,"scale":5,"count":10,"url":"https://example.test"}]"#, "out of range"),
      (#""ratings":[{"site":"Invented","value":4,"scale":5,"count":10,"url":"http://example.test"}]"#, "rating url"),
      (#""menu":{"url":"example.test/menu"}"#, "menu url"),
      (#""booking":{"rule":{"kind":"same_day_months_ahead","months":13},\#(ok)}"#, "months must be 1–12"),
      (#""booking":{"rule":{"kind":"monthly","day_of_month":32,"months_ahead":1},\#(ok)}"#, "day_of_month"),
      (#""booking":{"rule":{"kind":"monthly","day_of_month":1,"months_ahead":13},\#(ok)}"#, "months_ahead"),
      (#""booking":{"rule":{"kind":"days_ahead","days":30,"time":"9am"},\#(ok)}"#, "booking.rule.time: Use HH:mm."),
      (#""booking":{"rule":{"kind":"fixed","at":"2027-3-15T10:00"},\#(ok)}"#, "booking.rule.at: Use YYYY-MM-DDTHH:mm."),
      (#""booking":{"rule":{"kind":"any_time"},"source":"https://example.test"}"#, "booking.quote is required"),
      (#""booking":{"rule":{"kind":"any_time"},"source":"https://example.test","quote":""}"#, "booking quote"),
      (#""booking":{"rule":{"kind":"any_time"},"url":"http://example.test",\#(ok)}"#, "booking url"),
      ("\"name\":\"Cafe Invented\"", "include findings or nothing_found")
    ]
    for (finding, message) in invalid {
      let text = "BL-REFRESH v1\n{\"places\":[{\"ref\":\"a1b2c3d4\",\"name\":\"Cafe Invented\",\(finding)}]}"
      do {
        _ = try BLRefreshContract.decode(text)
        Issue.record("Expected an error for \(finding)")
      } catch {
        #expect(error.localizedDescription.contains("place a1b2c3d4"), "\(error.localizedDescription)")
        #expect(error.localizedDescription.contains(message), "\(error.localizedDescription)")
        #expect(!error.localizedDescription.contains("\n"), "\(error.localizedDescription)")
      }
    }
    let tooMany = (0..<26).map { #"{"ref":"r\#($0)","name":"Invented \#($0)","nothing_found":true}"# }.joined(separator: ",")
    #expect(throws: BLRefreshContract.ContractError.self) { try BLRefreshContract.decode("{\"places\":[\(tooMany)]}") }
    let twice = #"{"places":[{"ref":"a1b2c3d4","name":"Cafe Invented","nothing_found":true},{"ref":"a1b2c3d4","name":"Cafe Invented","nothing_found":true}]}"#
    #expect(throws: BLRefreshContract.ContractError.message("place a1b2c3d4: appears more than once; send one entry per place.")) {
      try BLRefreshContract.decode(twice)
    }
  }

  @Test func acceptsTheHoursLinesTheInstructionsShow() throws {
    let text = #"{"places":[{"ref":"a1b2c3d4","name":"Cafe Invented","hours":{"lines":["Tu-Th 17:30-22:00","Fr 12:00-15:00, 17:30-23:00","Sa,Su 11:00-23:30","Mo closed"],"source":"https://example.test","quote":"Hours"}}]}"#
    #expect(try BLRefreshContract.decode(text).places.first?.hours?.lines.count == 4)
  }

  @Test func refIsPinnedForAKnownID() throws {
    let id = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
    #expect(PlaceRefreshQueue.ref(for: id) == "pla3rvyb")
  }

  @Test func nameCheckRequiresSomethingToMatch() {
    #expect(BLRefreshContract.validateName("Café Invented", matches: "Café Invented"))
    #expect(!BLRefreshContract.validateName("—", matches: "Café Invented"))
  }
}
