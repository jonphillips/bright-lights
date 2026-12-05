import BrightLightsSchema
import Foundation
import Testing
@testable import BrightLights

struct ListingTasteNoteMatchingTests {
  @Test func matchesPerformerAndVenueCaseInsensitivelyWithinHousehold() {
    let householdID = UUID()
    let notes = [
      TasteNote(id: UUID(), householdID: householdID, subject: "Molly Baz", body: "performer"),
      TasteNote(id: UUID(), householdID: householdID, subject: "UNION HALL", body: "venue"),
      TasteNote(id: UUID(), householdID: householdID, subject: "Comedy", body: "unrelated"),
      TasteNote(id: UUID(), householdID: UUID(), subject: "Molly Baz", body: "other household")
    ]

    let matched = ListingDisplay.matchingTasteNotes(
      notes, householdID: householdID, performerNames: ["Molly Baz"], venueName: "Union Hall"
    )
    #expect(Set(matched.map(\.body)) == ["performer", "venue"])
  }
}
