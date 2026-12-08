import BrightLightsPlaces
import BrightLightsSchema
import ChatAccessKit
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing

@Suite(.serialized, .dependencies {
  try $0.bootstrapBrightLightsDatabase()
  $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
})
@MainActor
struct PlaceRefreshReviewModelTests {
  @Dependency(\.defaultDatabase) private var database

  @Test func summarySectionsAndTogglesBelongToTheModel() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let household = Household(id: UUID())
    let flagged = Place(id: UUID(), householdID: household.id, name: "Cafe Flagged", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now)
    let added = Place(id: UUID(), householdID: household.id, name: "Cafe Added", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now)
    let confirmed = Place(id: UUID(), householdID: household.id, name: "Cafe Confirmed", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now)
    let declined = Place(id: UUID(), householdID: household.id, name: "Cafe Declined", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now, facts: try #require(PlaceFacts(dossier: .init(declined: [
        .init(field: "priceLevel", valueKey: "2", at: now)
      ]))))
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      for place in [flagged, added, confirmed, declined] { try Place.insert { Place.Draft(place) }.execute(db) }
    }
    let contract = try BLRefreshContract.decode("""
    {"places":[
      {"ref":"\(PlaceRefreshQueue.ref(for: flagged.id))","name":"Cafe Flagged","status":{"value":"closed","source":"https://flagged.example","quote":"Closed."},"price":{"value":2,"source":"https://flagged.example","quote":"Two."}},
      {"ref":"\(PlaceRefreshQueue.ref(for: added.id))","name":"Cafe Added","price":{"value":2,"source":"https://added.example","quote":"Two."}},
      {"ref":"\(PlaceRefreshQueue.ref(for: confirmed.id))","name":"Cafe Confirmed","nothing_found":true}
      ,{"ref":"\(PlaceRefreshQueue.ref(for: declined.id))","name":"Cafe Declined","price":{"value":2,"source":"https://declined.example","quote":"Two."}}
      ,{"ref":"ffffffff","name":"Missing Cafe","nothing_found":true}
    ]}
    """)
    let model = PlaceRefreshReviewModel()
    await model.prepare(contract)
    #expect(model.summary == .init(places: 4, additions: 2, changes: 0, flags: 1, confirmed: 1))
    #expect(model.places(in: .flags).map(\.place.id) == [flagged.id])
    #expect(model.places(in: .additions).map(\.place.id) == [added.id])
    #expect(model.places(in: .changes).isEmpty)
    let flagLines = try #require(model.places(in: .flags).first?.lines)
    #expect(flagLines.count == 2)
    #expect(flagLines.first(where: { if case .flag = $0.kind { true } else { false } }).map(model.isEnabled) == false)
    #expect(flagLines.first(where: { $0.kind == .addition }).map(model.isEnabled) == true)
    let declinedLine = try #require(model.declinedPlaces.first?.lines.first)
    #expect(declinedLine.kind == .declinedBefore)
    #expect(!model.isEnabled(declinedLine))
    #expect(model.actionTitle == "Accept 2")
    let additionLines = model.activeLines.filter { $0.kind == .addition }
    model.setEnabled(false, for: model.activeLines)
    #expect(model.actionTitle == "Confirm 1")
    model.setEnabled(true, for: try #require(additionLines.first))
    #expect(model.actionTitle == "Accept 1")
    model.setEnabled(true, for: try #require(additionLines.last))
    #expect(model.actionTitle == "Accept 2")
  }

  @Test func undoMarksItsReceiptAndRefusesASecondUndo() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appending(path: "refresh.blrefresh")
    try Data("BL-REFRESH v1\n{\"places\":[{\"ref\":\"a1b2c3d4\",\"name\":\"Cafe Invented\",\"nothing_found\":true}]}".utf8).write(to: url)
    let snapshot = PlaceRefreshOperations.UndoSnapshot(before: [], after: [], acceptedAt: now)
    let model = PlaceRefreshReviewModel()
    try await withDependencies {
      $0.date.now = now
      $0.chatInboxFiles = ChatInboxFileClient(read: { try String(contentsOf: $0, encoding: .utf8) },
        claim: { _, _, _ in }, maintain: { _, _, _ in })
    } operation: {
      try await ChatInboxRefreshFileClient.live.saveReceipt(snapshot, url)
      let receipt = try #require(RefreshReceipt.decode(String(contentsOf: url, encoding: .utf8)))
      #expect(await model.undo(receipt, at: url))
      let updatedReceipt = try #require(RefreshReceipt.decode(String(contentsOf: url, encoding: .utf8)))
      #expect(updatedReceipt.isUndone)
      #expect(!(await model.undo(receipt, at: url)))
      #expect(model.errorMessage == "This refresh has already been undone or has no undo receipt.")
    }
  }
}
