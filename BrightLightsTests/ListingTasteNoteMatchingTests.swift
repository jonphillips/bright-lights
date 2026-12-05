import BrightLightsSchema
import Foundation
import Testing
@testable import BrightLights

struct ListingTasteNoteMatchingTests {
  @Test func matchesPerformerAndVenueCaseInsensitivelyWithinHousehold() {
    let householdID = UUID()
    let notes = [
      TasteNote(id: UUID(), householdID: householdID, subject: "Juniper Vale", body: "performer"),
      TasteNote(id: UUID(), householdID: householdID, subject: "BROOKLYN LANTERN ROOM", body: "venue"),
      TasteNote(id: UUID(), householdID: householdID, subject: "Comedy", body: "unrelated"),
      TasteNote(id: UUID(), householdID: UUID(), subject: "Juniper Vale", body: "other household")
    ]

    let matched = ListingDisplay.matchingTasteNotes(
      notes, householdID: householdID, performerNames: ["Juniper Vale"], venueName: "Brooklyn Lantern Room"
    )
    #expect(Set(matched.map(\.body)) == ["performer", "venue"])
  }
}
