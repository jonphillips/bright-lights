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

  @Test func recentUndoRestoresRefreshWhileKeepingAHandEdit() async throws {
    let now = Date().addingTimeInterval(60)
    let household = Household(id: UUID())
    let source = PlaceSource(url: "https://invented.example", at: now)
    let facts = try #require(PlaceFacts(businessStatus: .open, priceLevel: 1,
      dossier: .init(sources: .init(businessStatus: source, priceLevel: source))))
    let place = Place(id: UUID(), householdID: household.id, name: "Invented Cafe", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now, facts: facts)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let raw = """
    BL-REFRESH v1
    {"places":[{"ref":"\(PlaceRefreshQueue.ref(for: place.id))","name":"Invented Cafe","status":{"value":"closed","source":"https://invented.example/status","quote":"Closed."},"price":{"value":2,"source":"https://invented.example/price","quote":"Two."}}]}
    """
    let contract = try BLRefreshContract.decode(raw)
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let folder = ChatAccessFolder(containerURL: root, isDevelopment: false)
    try FileManager.default.createDirectory(at: folder.processedURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = folder.processedURL.appending(path: "invented.blrefresh")
    try Data(raw.utf8).write(to: url)
    let (stream, continuation) = AsyncStream<[ChatInboxSnapshot]>.makeStream()
    let review = PlaceRefreshReviewModel()
    let inbox = ChatInboxModel()
    var claimed: [URL] = []
    try await withDependencies {
      $0.date.now = now
      $0.brightLightsPlacesChatAccessContainer = ChatAccessContainerClient(
        resolveFolder: { folder }, resolveAndCreateInbox: { folder })
      $0.chatInboxFiles = ChatInboxFileClient(read: { try String(contentsOf: $0, encoding: .utf8) },
        claim: { _, _, _ in }, maintain: { _, _, _ in })
      $0.chatInboxRefreshFiles = .live
      $0.chatInboxWatcher = { _ in ChatInboxObservation(snapshots: stream, stop: { continuation.finish() }) }
    } operation: {
      await review.prepare(contract, fileURL: url)
      review.setEnabled(true, for: review.activeLines)
      #expect(await review.accept(onClaim: { claimed.append($0) }))
      #expect(claimed == [url])
      #expect(RefreshReceipt.decode(try String(contentsOf: url, encoding: .utf8))?.isUndone == false)
      #expect(try FileManager.default.contentsOfDirectory(atPath: folder.processedURL.path) == [url.lastPathComponent])
      try await database.write { db in
        var edited = try #require(try Place.find(place.id).fetchOne(db)).facts
        #expect(edited.businessStatus == .closed)
        #expect(edited.priceLevel == 2)
        edited.priceLevel = 3
        edited.dossier.sources.priceLevel = PlaceSource(url: "https://hand-edit.example", at: now.addingTimeInterval(60))
        try PlaceOperations.setFacts(edited, for: place.id, now: now.addingTimeInterval(60), in: db)
      }
      await inbox.prepare()
      let recent = try #require(inbox.recentRefreshes.first { $0.fileURL.lastPathComponent == url.lastPathComponent })
      #expect(await review.undo(try #require(recent.receipt), at: recent.fileURL))
      let restored = try await database.read { db in try #require(try Place.find(place.id).fetchOne(db)) }
      #expect(restored.facts.businessStatus == .open)
      #expect(restored.facts.priceLevel == 3)
    }
  }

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
      {"ref":"\(PlaceRefreshQueue.ref(for: confirmed.id))","name":"Cafe Confirmed","note":"Site unavailable."}
      ,{"ref":"\(PlaceRefreshQueue.ref(for: declined.id))","name":"Cafe Declined","price":{"value":2,"source":"https://declined.example","quote":"Two."}}
      ,{"ref":"ffffffff","name":"Missing Cafe","nothing_found":true}
    ]}
    """)
    let model = PlaceRefreshReviewModel()
    await model.prepare(contract)
    #expect(model.summary == .init(places: 4, additions: 2, changes: 0, flags: 1, confirmed: 0, nothingFound: 1))
    #expect(model.notes.first?.note == "Site unavailable.")
    #expect(model.nothingFoundPlaces.first?.place.id == confirmed.id)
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
    #expect(model.actionTitle == "Mark 4 looked up")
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
      $0.chatInboxRefreshFiles = .live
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

  @Test func acceptedPasteReceiptAppearsInRecentThroughTheReviewModel() async throws {
    let now = Date().addingTimeInterval(60)
    let household = Household(id: UUID())
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe Pasted", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let rawText = "BL-REFRESH v1\n{\"places\":[{\"ref\":\"\(PlaceRefreshQueue.ref(for: place.id))\",\"name\":\"Cafe Pasted\",\"nothing_found\":true}]}"
    let contract = try BLRefreshContract.decode(rawText)
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let folder = ChatAccessFolder(containerURL: root, isDevelopment: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let (stream, continuation) = AsyncStream<[ChatInboxSnapshot]>.makeStream()
    let review = PlaceRefreshReviewModel()
    let inbox = ChatInboxModel()

    try await withDependencies {
      $0.date.now = now
      $0.uuid = .incrementing
      $0.brightLightsPlacesChatAccessContainer = ChatAccessContainerClient(
        resolveFolder: { folder }, resolveAndCreateInbox: { folder })
      $0.chatInboxFiles = ChatInboxFileClient(read: { try String(contentsOf: $0, encoding: .utf8) },
        claim: { _, _, _ in }, maintain: { _, _, _ in })
      $0.chatInboxRefreshFiles = .live
      $0.chatInboxWatcher = { _ in ChatInboxObservation(snapshots: stream, stop: { continuation.finish() }) }
    } operation: {
      await review.prepare(contract, sourceText: rawText)
      #expect(await review.accept())
      let snapshot = try #require(review.undoSnapshot)
      await inbox.prepare()
      await inbox.refreshRecent()
      let recent = try #require(inbox.recentRefreshes.first(where: { $0.fileURL.lastPathComponent.hasPrefix("paste-") }))
      #expect(recent.receipt?.snapshot == snapshot)
      #expect(recent.receipt?.isUndone == false)
    }
  }

  @Test func acceptingAnOpenFileAfterItsRemovalSavesAnUndoPaste() async throws {
    let now = Date().addingTimeInterval(60)
    let household = Household(id: UUID())
    let source = PlaceSource(url: "https://invented.example/status", at: now)
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe Open File", latitude: 0, longitude: 0,
      createdAt: now, updatedAt: now, facts: try #require(PlaceFacts(businessStatus: .open,
        dossier: .init(sources: .init(businessStatus: source)))))
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let rawText = "BL-REFRESH v1\n{\"places\":[{\"ref\":\"\(PlaceRefreshQueue.ref(for: place.id))\",\"name\":\"Cafe Open File\",\"status\":{\"value\":\"closed\",\"source\":\"https://invented.example/status\",\"quote\":\"Closed for good.\"}}]}"
    let contract = try BLRefreshContract.decode(rawText)
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let folder = ChatAccessFolder(containerURL: root, isDevelopment: false)
    let fileURL = folder.inboxURL.appending(path: "open-review.blrefresh")
    try FileManager.default.createDirectory(at: folder.inboxURL, withIntermediateDirectories: true)
    try Data(rawText.utf8).write(to: fileURL)
    defer { try? FileManager.default.removeItem(at: root) }
    let (stream, continuation) = AsyncStream<[ChatInboxSnapshot]>.makeStream()
    let review = PlaceRefreshReviewModel()
    let inbox = ChatInboxModel()
    var didClaim = false
    try await withDependencies {
      $0.date.now = now
      $0.uuid = .incrementing
      $0.brightLightsPlacesChatAccessContainer = ChatAccessContainerClient(
        resolveFolder: { folder }, resolveAndCreateInbox: { folder })
      $0.chatInboxFiles = ChatInboxFileClient(read: { try String(contentsOf: $0, encoding: .utf8) },
        claim: { _, _, _ in }, maintain: { _, _, _ in })
      $0.chatInboxRefreshFiles = .live
      $0.chatInboxWatcher = { _ in ChatInboxObservation(snapshots: stream, stop: { continuation.finish() }) }
    } operation: {
      await review.prepare(contract, fileURL: fileURL)
      review.setEnabled(true, for: review.activeLines)
      try FileManager.default.removeItem(at: fileURL)
      #expect(await review.accept(onClaim: { _ in didClaim = true }))
      #expect(!didClaim)
      let updated = try await database.read { db in try #require(try Place.find(place.id).fetchOne(db)) }
      #expect(updated.facts.businessStatus == .closed)
      await inbox.prepare()
      let recent = try #require(inbox.recentRefreshes.first { $0.fileURL.lastPathComponent.hasPrefix("paste-") })
      let receipt = try #require(recent.receipt)
      #expect(!receipt.isUndone)
      #expect(await review.undo(receipt, at: recent.fileURL))
      let restored = try await database.read { db in try #require(try Place.find(place.id).fetchOne(db)) }
      #expect(restored.facts.businessStatus == .open)
    }
  }

  @Test func prepareFromMissingFileLeavesReviewUnready() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let fileURL = root.appending(path: "missing.blrefresh")
    let folder = ChatAccessFolder(containerURL: root, isDevelopment: false)
    let contract = try BLRefreshContract.decode("{\"places\":[{\"ref\":\"a1b2c3d4\",\"name\":\"Cafe Missing\",\"nothing_found\":true}]}")
    let review = PlaceRefreshReviewModel()
    await withDependencies {
      $0.brightLightsPlacesChatAccessContainer = ChatAccessContainerClient(
        resolveFolder: { folder }, resolveAndCreateInbox: { folder })
      $0.chatInboxFiles = ChatInboxFileClient(read: { _ in throw CocoaError(.fileReadNoSuchFile) },
        claim: { _, _, _ in }, maintain: { _, _, _ in })
      $0.chatInboxRefreshFiles = .live
    } operation: {
      await review.prepare(contract, fileURL: fileURL)
      #expect(review.contract == nil)
      #expect(review.errorMessage != nil)
      #expect(!(await review.accept()))
      #expect(!FileManager.default.fileExists(atPath: folder.processedURL.path))
    }
  }

  @Test func refreshStillAcceptsAfterOneOfItsPlacesWasMerged() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let kept = Place(id: UUID(), householdID: household.id, name: "Lantern Room", latitude: 40.7, longitude: -73.9)
    let copy = Place(id: UUID(), householdID: household.id, name: "The Lantern Room", latitude: 40.7, longitude: -73.9)
    let other = Place(id: UUID(), householdID: household.id, name: "Other Cafe", latitude: 40.8, longitude: -73.9)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      for place in [kept, copy, other] { try Place.insert { Place.Draft(place) }.execute(db) }
    }
    let contract = try BLRefreshContract.decode("""
      BL-REFRESH v1
      {"places":[
      {"ref":"\(PlaceRefreshQueue.ref(for: copy.id))","name":"The Lantern Room","price":{"value":2,"source":"https://lantern.example","quote":"$$"}},
      {"ref":"\(PlaceRefreshQueue.ref(for: other.id))","name":"Other Cafe","price":{"value":1,"source":"https://other.example","quote":"$"}}]}
      """)
    try await database.write { db in try PlaceOperations.merge(copy.id, into: kept.id, now: now, in: db) }
    let review = PlaceRefreshReviewModel()
    await review.prepare(contract)
    #expect(review.errorMessage == nil)
    #expect(review.actionTitle == "Accept 1")
    #expect(review.diff.leftOut.map(\.name) == ["The Lantern Room"])
    #expect(review.diff.leftOut.map(\.reason) == [.gone])
    let accepted = await review.accept()
    #expect(accepted, "\(review.errorMessage ?? "")")
    let saved = try await database.read { db in try Place.find(other.id).fetchOne(db) }
    #expect(saved?.facts.priceLevel == 1)
  }

  @Test func refreshStillAcceptsAfterOneOfItsPlacesWasRenamed() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let renamed = Place(id: UUID(), householdID: household.id, name: "Lantern Room", latitude: 40.7, longitude: -73.9)
    let other = Place(id: UUID(), householdID: household.id, name: "Other Cafe", latitude: 40.8, longitude: -73.9)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      for place in [renamed, other] { try Place.insert { Place.Draft(place) }.execute(db) }
    }
    let contract = try BLRefreshContract.decode("""
      {"places":[
      {"ref":"\(PlaceRefreshQueue.ref(for: renamed.id))","name":"Lantern Room","price":{"value":2,"source":"https://lantern.example","quote":"$$"}},
      {"ref":"\(PlaceRefreshQueue.ref(for: other.id))","name":"Other Cafe","price":{"value":1,"source":"https://other.example","quote":"$"}}]}
      """)
    try await database.write { db in
      try PlaceOperations.updateDetails(name: "Glow Bar", kind: renamed.kind, meals: renamed.meals, address: nil,
        websiteURL: nil, note: nil, when: .always, basedOn: renamed, updatedAt: now, for: renamed.id, in: db)
    }
    let review = PlaceRefreshReviewModel()
    await review.prepare(contract)
    #expect(review.actionTitle == "Accept 1")
    #expect(review.diff.leftOut.map(\.reason) == [.renamed("Glow Bar")])
    let accepted = await review.accept()
    #expect(accepted, "\(review.errorMessage ?? "")")
    let saved = try await database.read { db in
      (try Place.find(renamed.id).fetchOne(db), try Place.find(other.id).fetchOne(db))
    }
    #expect(saved.0?.facts.priceLevel == nil)
    #expect(saved.1?.facts.priceLevel == 1)
  }

  @Test func decliningHoursDoesNotDeclineDifferentHours() async throws {
    let household = Household(id: UUID())
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe Invented", latitude: 40.7, longitude: -73.9)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    func contract(_ line: String) throws -> BLRefreshContract {
      try BLRefreshContract.decode("""
        {"places":[{"ref":"\(PlaceRefreshQueue.ref(for: place.id))","name":"Cafe Invented",
        "hours":{"lines":["\(line)"],"source":"https://cafe.example/hours","quote":"Hours"}}]}
        """)
    }
    let wrong = PlaceRefreshReviewModel()
    await wrong.prepare(try contract("Mo-Su 06:00-11:00"))
    wrong.setEnabled(false, for: wrong.activeLines)
    #expect(await wrong.accept())

    let again = PlaceRefreshReviewModel()
    await again.prepare(try contract("Mo-Su 06:00-11:00"))
    #expect(again.diff.places.first?.lines.first?.kind == .declinedBefore)

    let right = PlaceRefreshReviewModel()
    await right.prepare(try contract("Mo-Su 17:00-23:00"))
    let line = try #require(right.diff.places.first?.lines.first)
    #expect(line.kind == .addition)
    #expect(right.actionTitle == "Accept 1")
  }

  @Test func acceptCountsADeclinedLineTurnedBackOn() async throws {
    let household = Household(id: UUID())
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let place = Place(id: UUID(), householdID: household.id, name: "Cafe Invented", latitude: 40.7, longitude: -73.9,
      facts: try #require(PlaceFacts(dossier: .init(declined: [.init(field: "priceLevel", valueKey: "2", at: now)]))))
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let review = PlaceRefreshReviewModel()
    await review.prepare(try BLRefreshContract.decode("""
      {"places":[{"ref":"\(PlaceRefreshQueue.ref(for: place.id))","name":"Cafe Invented",
      "price":{"value":2,"source":"https://cafe.example","quote":"$$"}}]}
      """))
    review.setEnabled(true, for: try #require(review.declinedPlaces.first?.lines.first))
    #expect(review.actionTitle == "Accept 1")
    #expect(await review.accept())
    let saved = try await database.read { db in try Place.find(place.id).fetchOne(db) }
    #expect(saved?.facts.priceLevel == 2)
  }

  @Test func aPlaceThatStopsMatchingWhileTheReviewIsOpenIsNamedBeforeAccepting() async throws {
    let household = Household(id: UUID())
    let gone = Place(id: UUID(), householdID: household.id, name: "Lantern Room", latitude: 40.7, longitude: -73.9)
    let other = Place(id: UUID(), householdID: household.id, name: "Other Cafe", latitude: 40.8, longitude: -73.9)
    try await database.write { db in
      try Household.insert { Household.Draft(household) }.execute(db)
      for place in [gone, other] { try Place.insert { Place.Draft(place) }.execute(db) }
    }
    let review = PlaceRefreshReviewModel()
    await review.prepare(try BLRefreshContract.decode("""
      {"places":[
      {"ref":"\(PlaceRefreshQueue.ref(for: gone.id))","name":"Lantern Room","price":{"value":2,"source":"https://lantern.example","quote":"$$"}},
      {"ref":"\(PlaceRefreshQueue.ref(for: other.id))","name":"Other Cafe","price":{"value":1,"source":"https://other.example","quote":"$"}}]}
      """))
    try await database.write { db in try PlaceOperations.deletePlace(gone.id, in: db) }
    #expect(!(await review.accept()))
    #expect(review.diff.leftOut.map(\.name) == ["Lantern Room"])
    #expect(try await database.read { db in try Place.find(other.id).fetchOne(db) }?.facts.priceLevel == nil)
    #expect(await review.accept())
    #expect(try await database.read { db in try Place.find(other.id).fetchOne(db) }?.facts.priceLevel == 1)
  }

  @Test func aPlaceThatStartsMatchingWhileTheReviewIsOpenStartsOn() async throws {
    let household = Household(id: UUID())
    let late = Place(id: UUID(), householdID: household.id, name: "Lantern Room", latitude: 40.7, longitude: -73.9)
    try await database.write { db in try Household.insert { Household.Draft(household) }.execute(db) }
    let review = PlaceRefreshReviewModel()
    await review.prepare(try BLRefreshContract.decode("""
      {"places":[{"ref":"\(PlaceRefreshQueue.ref(for: late.id))","name":"Lantern Room",
      "price":{"value":2,"source":"https://lantern.example","quote":"$$"}}]}
      """))
    #expect(review.diff.leftOut.map(\.reason) == [.gone])
    try await database.write { db in try Place.insert { Place.Draft(late) }.execute(db) }
    #expect(!(await review.accept()))
    #expect(review.diff.leftOut.isEmpty)
    #expect(review.actionTitle == "Accept 1")
    #expect(await review.accept())
    let saved = try await database.read { db in try Place.find(late.id).fetchOne(db) }
    #expect(saved?.facts.priceLevel == 2)
    #expect(saved?.facts.dossier.declined.isEmpty == true)
  }
}
