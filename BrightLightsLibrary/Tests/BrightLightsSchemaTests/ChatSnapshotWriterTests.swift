import Dependencies
import DependenciesTestSupport
import Foundation
@testable import BrightLightsSchema
import SQLiteData
import Sharing
import Testing

@Suite(.serialized, .dependencies { $0.defaultAppStorage = .inMemory })
struct ChatSnapshotWriterTests {
  @Shared(.chatSnapshotLastWritten) var lastWritten
  @Shared(.chatSnapshotFailure) var failure
  @Shared(.chatSnapshotFailureDate) var failureDate

  @Test func writesOnceFiveSecondsAfterTheLastOfThreeChanges() async throws {
    let (directory, database, household) = try await makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    let destination = directory.appendingPathComponent("chat-snapshot.sqlite")
    let existingPlace = Place(id: UUID(), householdID: household.id, name: "Invented Existing Place",
      latitude: 40.7, longitude: -73.9)
    try await database.write { db in try Place.insert { Place.Draft(existingPlace) }.execute(db) }
    let clock = TestClock<Duration>()
    let writer = ChatSnapshotWriter()
    try await withDependencies {
      $0.continuousClock = clock
      $0.date = .constant(Date(timeIntervalSince1970: 1_800_000_000))
    } operation: {
      await writer.start(database: database, destination: destination)
      try await waitUntil("launch write") { await writer.writes == 1 && self.lastWritten != nil }
      #expect(FileManager.default.fileExists(atPath: destination.path))

      for change in 1...3 {
        try await database.write { db in
          if change < 3 {
            let place = Place(id: UUID(), householdID: household.id, name: "Invented Place \(change)",
              latitude: 40.7, longitude: -73.9)
            try Place.insert { Place.Draft(place) }.execute(db)
          } else {
            try Place.update { $0.name = #bind("Invented Updated Place") }
              .where { $0.id.eq(existingPlace.id) }.execute(db)
          }
        }
        let expectedChanges = change
        try await waitUntil("observed change \(expectedChanges)") { await writer.observedChanges == expectedChanges }
        if change < 3 { await clock.advance(by: .seconds(1)) }
      }

      await clock.advance(by: .seconds(4))
      #expect(await writer.writes == 1)
      await clock.advance(by: .seconds(1))
      try await waitUntil("debounced write") { await writer.writes == 2 && self.lastWritten != nil }
      let snapshot = try readPlaces(at: destination)
      #expect(snapshot.count == 3)
      #expect(snapshot.contains { $0.name == "Invented Updated Place" })
      await writer.stop()
    }
  }

  @Test func failedWriteIsReportedAndNextSuccessClearsIt() async throws {
    let (directory, database, household) = try await makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    let blockingFile = directory.appendingPathComponent("blocked")
    try Data("file".utf8).write(to: blockingFile)
    let destination = blockingFile.appendingPathComponent("chat-snapshot.sqlite")
    let clock = TestClock<Duration>()
    let writer = ChatSnapshotWriter()

    try await withDependencies {
      $0.continuousClock = clock
      $0.date = .constant(Date(timeIntervalSince1970: 1_800_000_000))
    } operation: {
      await writer.start(database: database, destination: destination)
      try await waitUntil("initial failure") {
        let errors = await writer.writeErrors
        let completedWrites = await writer.writes
        return errors > 0 || completedWrites > 0
      }
      let completedWrites = await writer.writes
      #expect(completedWrites == 0)
      #expect(self.failure != nil, "Unexpected successful write: \(completedWrites)")
      #expect(self.failureDate != nil)

      try FileManager.default.removeItem(at: blockingFile)
      try FileManager.default.createDirectory(at: blockingFile, withIntermediateDirectories: true)
      let place = Place(id: UUID(), householdID: household.id, name: "Invented Recovery", latitude: 40.7, longitude: -73.9)
      try await database.write { db in try Place.insert { Place.Draft(place) }.execute(db) }
      try await waitUntil("recovery change observed") { await writer.observedChanges == 1 }
      await clock.advance(by: .seconds(5))
      try await waitUntil("recovery write") { await writer.writes == 1 && self.failure == nil && self.lastWritten != nil }
      #expect(FileManager.default.fileExists(atPath: destination.path))
      await writer.stop()
    }
  }

  @Test func changeDuringWriteCausesExactlyOneFollowUpWrite() async throws {
    let (directory, database, household) = try await makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    let destination = directory.appendingPathComponent("chat-snapshot.sqlite")
    let clock = TestClock<Duration>()
    let injectedWrite = WriteThatChangesDatabase(database: database, householdID: household.id)
    let writer = ChatSnapshotWriter(write: { reader, url in try await injectedWrite.call(reader, to: url) })

    try await withDependencies {
      $0.continuousClock = clock
      $0.date = .constant(Date(timeIntervalSince1970: 1_800_000_000))
    } operation: {
      await writer.start(database: database, destination: destination)
      try await waitUntil("injected writer launch") { await writer.writes == 1 && self.lastWritten != nil }

      let first = Place(id: UUID(), householdID: household.id, name: "First update", latitude: 40.7, longitude: -73.9)
      try await database.write { db in try Place.insert { Place.Draft(first) }.execute(db) }
      try await waitUntil("injected first change observed") { await writer.observedChanges == 1 }
      await clock.advance(by: .seconds(5))
      try await waitUntil("write with mid-write change") {
        let writeCount = await writer.writes
        let injectedCount = await injectedWrite.count
        return writeCount == 2 && injectedCount == 2
      }
      try await waitUntil("change during write observed") { await writer.observedChanges == 2 }

      await clock.advance(by: .seconds(5))
      try await waitUntil("follow-up write") {
        let writeCount = await writer.writes
        let injectedCount = await injectedWrite.count
        return writeCount == 3 && injectedCount == 3
      }
      await clock.advance(by: .seconds(5))
      try await ContinuousClock().sleep(for: .milliseconds(50))
      #expect(await writer.writes == 3)
      await writer.stop()
    }
  }

  @Test func aChangeDuringASlowWriteWaitsForItToFinish() async throws {
    let (directory, database, household) = try await makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    let destination = directory.appendingPathComponent("chat-snapshot.sqlite")
    let clock = TestClock<Duration>()
    let gated = GatedSecondWrite()
    let writer = ChatSnapshotWriter(write: { reader, url in try await gated.call(reader, to: url) })

    try await withDependencies {
      $0.continuousClock = clock
      $0.date = .constant(Date(timeIntervalSince1970: 1_800_000_000))
    } operation: {
      await writer.start(database: database, destination: destination)
      try await waitUntil("launch write") { await writer.writes == 1 }

      func insert(_ name: String) async throws {
        let place = Place(id: UUID(), householdID: household.id, name: name, latitude: 40.7, longitude: -73.9)
        try await database.write { db in try Place.insert { Place.Draft(place) }.execute(db) }
      }
      try await insert("Invented Slow Write")
      try await waitUntil("first change observed") { await writer.observedChanges == 1 }
      await clock.advance(by: .seconds(5))
      try await waitUntil("second write held open") { await gated.count == 2 }

      try await insert("Invented During Write")
      try await waitUntil("second change observed") { await writer.observedChanges == 2 }
      await clock.advance(by: .seconds(5))
      try await ContinuousClock().sleep(for: .milliseconds(50))
      #expect(await gated.count == 2)

      await gated.open()
      try await waitUntil("held write finishes") { await writer.writes == 2 }
      try await waitUntil("follow-up write") {
        await clock.advance(by: .seconds(1))
        return await writer.writes == 3
      }
      #expect(await gated.count == 3)
      #expect(try readPlaces(at: destination).contains { $0.name == "Invented During Write" })
      await writer.stop()
    }
  }

  private func makeStore() async throws -> (URL, DatabaseQueue, Household) {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let database = try DatabaseQueue(path: directory.appendingPathComponent("store.sqlite").path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(database)
    let household = Household(id: UUID(), name: "Invented Household")
    try await database.write { db in try Household.insert { Household.Draft(household) }.execute(db) }
    return (directory, database, household)
  }

  private func readPlaces(at url: URL) throws -> [Place] {
    var configuration = Configuration()
    configuration.readonly = true
    let snapshot = try DatabaseQueue(path: url.path, configuration: configuration)
    return try snapshot.read { try Place.fetchAll($0) }
  }

  private func waitUntil(
    _ label: String,
    timeout: Duration = .seconds(2),
    _ predicate: @escaping @Sendable () async -> Bool
  ) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while !(await predicate()) {
      guard clock.now < deadline else { throw WaitError.timedOut(label) }
      try await clock.sleep(for: .milliseconds(10))
    }
  }
}

private actor WriteThatChangesDatabase {
  private let database: any DatabaseWriter
  private let householdID: UUID
  private(set) var count = 0

  init(database: any DatabaseWriter, householdID: UUID) {
    self.database = database
    self.householdID = householdID
  }

  func call(_ reader: any DatabaseReader, to destination: URL) async throws {
    count += 1
    if count == 2 {
      let place = Place(id: UUID(), householdID: householdID, name: "Changed during write", latitude: 40.7, longitude: -73.9)
      try await database.write { db in try Place.insert { Place.Draft(place) }.execute(db) }
    }
    try BrightLightsChatSnapshot.write(from: reader, to: destination)
  }
}

private actor GatedSecondWrite {
  private(set) var count = 0
  private var isOpen = false
  private var waiting: CheckedContinuation<Void, Never>?

  func call(_ reader: any DatabaseReader, to destination: URL) async throws {
    count += 1
    if count == 2 && !isOpen { await withCheckedContinuation { waiting = $0 } }
    try BrightLightsChatSnapshot.write(from: reader, to: destination)
  }

  func open() {
    isOpen = true
    waiting?.resume()
    waiting = nil
  }
}

private enum WaitError: Error {
  case timedOut(String)
}
