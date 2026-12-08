import BrightLightsPlaces
import Foundation
import Testing

@Suite struct ChatPasteTests {
  @Test func routesBothContractsWithOrWithoutTheirContractLine() throws {
    let refresh = #"{"places":[{"ref":"a1b2c3d4","name":"Cafe Invented","nothing_found":true}]}"#
    let places = #"{"title":"Invented places","places":[{"name":"Cafe Invented","why":"Invented reason"}]}"#
    #expect(try ChatPaste.decode(refresh) == .refresh(BLRefreshContract.decode(refresh)))
    #expect(try ChatPaste.decode("BL-REFRESH v1\n\(refresh)") == .refresh(BLRefreshContract.decode("BL-REFRESH v1\n\(refresh)")))
    #expect(try ChatPaste.decode(places) == .places(BLPlacesContract.decodePaste(places)))
    #expect(try ChatPaste.decode("BL-PLACES v1\n\(places)") == .places(BLPlacesContract.decodePaste("BL-PLACES v1\n\(places)")))
  }

  @Test func removesFenceWithTrailingBlankLineAndReportsRefreshVersion() throws {
    let body = #"{"places":[{"ref":"a1b2c3d4","name":"Cafe Invented","nothing_found":true}]}"#
    let pasted = "```json\nBL-REFRESH v1\n\(body)\n\n```\n"
    guard case .refresh(let contract) = try ChatPaste.decode(pasted) else {
      Issue.record("A fenced refresh paste should route as a refresh.")
      return
    }
    #expect(contract.places.count == 1)
    do {
      _ = try ChatPaste.decode("BL-REFRESH v2\n\(body)")
      Issue.record("An unsupported refresh marker should report its own version error.")
    } catch {
      #expect(error.localizedDescription.contains("Unsupported BL-REFRESH version"))
    }
  }
}
