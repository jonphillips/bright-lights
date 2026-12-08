import Dependencies
import DependenciesTestSupport
import Foundation
import BrightLightsSchema
import SQLiteData
import Testing

@Suite(.serialized)
struct ChatSnapshotWriterTests {
  @Test func writesSnapshotWhenStarted() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let destination = directory.appendingPathComponent("chat-snapshot.sqlite")
    let database = try DatabaseQueue(path: directory.appendingPathComponent("store.sqlite").path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(database)
    let clock = TestClock<Duration>()
    let writer = ChatSnapshotWriter()
    try await withDependencies {
      $0.continuousClock = clock
      $0.date = .constant(Date(timeIntervalSince1970: 1_800_000_000))
    } operation: {
      await writer.start(database: database, destination: destination)
      for _ in 0..<10_000 where !FileManager.default.fileExists(atPath: destination.path) { await Task.yield() }
      let failure = UserDefaults.standard.string(forKey: ChatSnapshotWriter.lastFailureKey) ?? "no error was recorded"
      #expect(FileManager.default.fileExists(atPath: destination.path), "Writer error: \(failure)")
      let initialFileNumber = try FileManager.default.attributesOfItem(atPath: destination.path)[.systemFileNumber] as? NSNumber

      let household = Household(id: UUID(), name: "Invented Household")
      let place = Place(id: UUID(), householdID: household.id, name: "Invented Bistro", latitude: 40.7, longitude: -73.9)
      try await database.write { db in
        try Household.insert { Household.Draft(household) }.execute(db)
        try Place.insert { Place.Draft(place) }.execute(db)
      }
      for _ in 0..<1_000 { await Task.yield() }
      await clock.advance(by: .seconds(4))
      for _ in 0..<100 { await Task.yield() }
      let beforeDebounceFileNumber = try FileManager.default.attributesOfItem(atPath: destination.path)[.systemFileNumber] as? NSNumber
      #expect(beforeDebounceFileNumber == initialFileNumber)

      await clock.advance(by: .seconds(1))
      var updatedFileNumber = initialFileNumber
      for _ in 0..<1_000 where updatedFileNumber == initialFileNumber {
        await Task.yield()
        updatedFileNumber = try FileManager.default.attributesOfItem(atPath: destination.path)[.systemFileNumber] as? NSNumber
      }
      #expect(updatedFileNumber != initialFileNumber)
      var readConfiguration = Configuration()
      readConfiguration.readonly = true
      let snapshot = try DatabaseQueue(path: destination.path, configuration: readConfiguration)
      let containsPlace = try await snapshot.read { db in try Place.fetchAll(db).contains { $0.name == place.name } }
      #expect(containsPlace)
    }
  }

  @Test func failedWriteIsReportedAndNextSuccessClearsIt() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let blockingFile = directory.appendingPathComponent("blocked")
    try Data("file".utf8).write(to: blockingFile)
    let destination = blockingFile.appendingPathComponent("chat-snapshot.sqlite")
    let database = try DatabaseQueue(path: directory.appendingPathComponent("store.sqlite").path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(database)
    let clock = TestClock<Duration>()
    let writer = ChatSnapshotWriter()
    let priorFailure = UserDefaults.standard.object(forKey: ChatSnapshotWriter.lastFailureKey)
    let priorFailureDate = UserDefaults.standard.object(forKey: ChatSnapshotWriter.lastFailureDateKey)
    defer {
      if let priorFailure { UserDefaults.standard.set(priorFailure, forKey: ChatSnapshotWriter.lastFailureKey) }
      else { UserDefaults.standard.removeObject(forKey: ChatSnapshotWriter.lastFailureKey) }
      if let priorFailureDate { UserDefaults.standard.set(priorFailureDate, forKey: ChatSnapshotWriter.lastFailureDateKey) }
      else { UserDefaults.standard.removeObject(forKey: ChatSnapshotWriter.lastFailureDateKey) }
    }

    try await withDependencies {
      $0.continuousClock = clock
      $0.date = .constant(Date(timeIntervalSince1970: 1_800_000_000))
    } operation: {
      await writer.start(database: database, destination: destination)
      for _ in 0..<10_000 where UserDefaults.standard.string(forKey: ChatSnapshotWriter.lastFailureKey) == nil {
        await Task.yield()
      }
      #expect(UserDefaults.standard.string(forKey: ChatSnapshotWriter.lastFailureKey) != nil)

      try FileManager.default.removeItem(at: blockingFile)
      try FileManager.default.createDirectory(at: blockingFile, withIntermediateDirectories: true)
      let household = Household(id: UUID(), name: "Invented Recovery")
      try await database.write { db in
        try Household.insert { Household.Draft(household) }.execute(db)
      }
      for _ in 0..<1_000 { await Task.yield() }
      await clock.advance(by: .seconds(5))
      for _ in 0..<10_000 where !FileManager.default.fileExists(atPath: destination.path) { await Task.yield() }
      #expect(FileManager.default.fileExists(atPath: destination.path))
      #expect(UserDefaults.standard.string(forKey: ChatSnapshotWriter.lastFailureKey) == nil)
      await writer.stop()
    }
  }
}
