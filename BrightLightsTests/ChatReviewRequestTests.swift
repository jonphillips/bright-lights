import BrightLightsPlaces
import Foundation
import Testing
@testable import BrightLights

struct ChatReviewRequestTests {
  @Test func pastedPlacesUseTheSameReviewContentAsAStagedFile() throws {
    let text = """
    BL-PLACES v1
    {"title":"Invented set","places":[{"name":"Invented Cafe","why":"Invented reason"}]}
    """
    let staged = ChatReviewRequest(places: try BLPlacesContract.decode(text),
      fileURL: URL(fileURLWithPath: "/inbox/invented.blplaces"))
    let pasted = try ChatReviewRequest.decodePaste(text)
    guard case let .places(stagedPlaces) = staged.content,
      case let .places(pastedPlaces) = pasted.content else {
      Issue.record("Both paths should open a places review")
      return
    }
    #expect(stagedPlaces == pastedPlaces)
    #expect(staged.fileURL != nil)
    #expect(pasted.fileURL == nil)
  }
}
