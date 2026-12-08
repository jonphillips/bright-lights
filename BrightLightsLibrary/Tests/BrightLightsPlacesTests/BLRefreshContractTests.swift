import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct BLRefreshContractTests {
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
}
