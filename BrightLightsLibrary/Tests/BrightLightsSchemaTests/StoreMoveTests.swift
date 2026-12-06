import Foundation
import GRDB
import SQLiteData
import Testing
@testable import BrightLightsSchema

@Suite
struct StoreMoveTests {
  private let storeName = "BrightLights-Production.sqlite"
  private let containerIdentifier = "iCloud.com.jonphillips.BrightLights"

  @Test
  func planHandlesMissingExistingMoveAndConflictCases() {
    #expect(BrightLightsStorage.planStoreMove(
      storeFileName: storeName, containerIdentifier: containerIdentifier,
      oldFileNames: [], sharedFileNames: []
    ) == .nothing)
    #expect(BrightLightsStorage.planStoreMove(
      storeFileName: storeName, containerIdentifier: containerIdentifier,
      oldFileNames: [], sharedFileNames: [storeName]
    ) == .nothing)

    #expect(BrightLightsStorage.planStoreMove(
      storeFileName: storeName, containerIdentifier: containerIdentifier,
      oldFileNames: [storeName, "\(storeName)-wal", "\(storeName)-shm"],
      sharedFileNames: []
    ) == .move(["\(storeName)-wal", "\(storeName)-shm", storeName]))

    #expect(BrightLightsStorage.planStoreMove(
      storeFileName: storeName, containerIdentifier: containerIdentifier,
      oldFileNames: [storeName, "\(storeName)-wal"], sharedFileNames: ["\(storeName)-shm"]
    ) == .move(["\(storeName)-wal", storeName]))
    #expect(BrightLightsStorage.planStoreMove(
      storeFileName: storeName, containerIdentifier: containerIdentifier,
      oldFileNames: [storeName], sharedFileNames: []
    ) == .move([storeName]))
    #expect(BrightLightsStorage.planStoreMove(
      storeFileName: storeName, containerIdentifier: containerIdentifier,
      oldFileNames: [storeName], sharedFileNames: [storeName]
    ) == .conflict)
  }

  @Test
  func moveTransfersStoreAndMetadatabaseCreatedBySQLiteData() throws {
    let (oldDirectory, sharedDirectory) = try makeDirectories()
    defer { try? FileManager.default.removeItem(at: oldDirectory.deletingLastPathComponent()) }
    let oldStoreURL = oldDirectory.appendingPathComponent(storeName)
    let original = try makeDatabase(at: oldStoreURL)
    try original.write { db in
      try db.execute(sql: "CREATE TABLE move_test (value TEXT NOT NULL)")
      try db.execute(sql: "INSERT INTO move_test (value) VALUES ('bright lights')")
    }
    try original.close()
    let fileNames = Set(try FileManager.default.contentsOfDirectory(atPath: oldDirectory.path))
    #expect(fileNames.contains { $0.hasPrefix(".") && $0.contains(".metadata-") })

    let outcome = try BrightLightsStorage.moveLegacyStore(
      from: oldDirectory, to: sharedDirectory, storeFileName: storeName,
      containerIdentifier: containerIdentifier
    )

    #expect(outcome == .moved)
    #expect(try Set(FileManager.default.contentsOfDirectory(atPath: sharedDirectory.path)) == Set(fileNames))
    #expect(try FileManager.default.contentsOfDirectory(atPath: oldDirectory.path).isEmpty)
    let moved = try DatabaseQueue(path: sharedDirectory.appendingPathComponent(storeName).path)
    let value = try moved.read { db in try String.fetchOne(db, sql: "SELECT value FROM move_test") }
    #expect(value == "bright lights")
  }

  @Test
  func moveResumesWhenSidecarsHaveMovedButTheStoreRemains() throws {
    let (oldDirectory, sharedDirectory) = try makeDirectories()
    defer { try? FileManager.default.removeItem(at: oldDirectory.deletingLastPathComponent()) }
    let original = try makeDatabase(at: oldDirectory.appendingPathComponent(storeName))
    try original.write { db in
      try db.execute(sql: "CREATE TABLE move_test (value TEXT NOT NULL)")
      try db.execute(sql: "INSERT INTO move_test (value) VALUES ('resumed')")
    }
    try original.close()

    let originalFiles = Set(try FileManager.default.contentsOfDirectory(atPath: oldDirectory.path))
    let metadataName = try #require(originalFiles.first { $0.hasPrefix(".") && $0.contains(".metadata-") })
    try FileManager.default.moveItem(
      at: oldDirectory.appendingPathComponent(metadataName),
      to: sharedDirectory.appendingPathComponent(metadataName)
    )

    let outcome = try BrightLightsStorage.moveLegacyStore(
      from: oldDirectory, to: sharedDirectory, storeFileName: storeName,
      containerIdentifier: containerIdentifier
    )

    #expect(outcome == .moved)
    #expect(try FileManager.default.contentsOfDirectory(atPath: oldDirectory.path).isEmpty)
    #expect(try Set(FileManager.default.contentsOfDirectory(atPath: sharedDirectory.path)) == originalFiles)
    let moved = try DatabaseQueue(path: sharedDirectory.appendingPathComponent(storeName).path)
    let value = try moved.read { db in try String.fetchOne(db, sql: "SELECT value FROM move_test") }
    #expect(value == "resumed")
  }

  @Test
  func failedMoveRollsAlreadyMovedFilesBack() throws {
    let (oldDirectory, sharedDirectory) = try makeDirectories()
    defer { try? FileManager.default.removeItem(at: oldDirectory.deletingLastPathComponent()) }
    for fileName in [storeName, "\(storeName)-wal", "\(storeName)-shm"] {
      try Data(fileName.utf8).write(to: oldDirectory.appendingPathComponent(fileName))
    }
    var didFail = false
    let outcome = try BrightLightsStorage.moveLegacyStore(
      from: oldDirectory, to: sharedDirectory, storeFileName: storeName,
      containerIdentifier: containerIdentifier,
      moveItem: { source, destination in
        if source.lastPathComponent == "\(storeName)-shm", !didFail {
          didFail = true
          throw CocoaError(.fileWriteNoPermission)
        }
        try FileManager.default.moveItem(at: source, to: destination)
      }
    )

    if case .failed = outcome {} else { Issue.record("Expected a failed move") }
    #expect(Set(try FileManager.default.contentsOfDirectory(atPath: oldDirectory.path)) == Set([storeName, "\(storeName)-wal", "\(storeName)-shm"]))
    #expect(try FileManager.default.contentsOfDirectory(atPath: sharedDirectory.path).isEmpty)
  }

  @Test
  func conflictKeepsBothStoresAndReportsThatTheSharedStoreWins() throws {
    let (oldDirectory, sharedDirectory) = try makeDirectories()
    defer { try? FileManager.default.removeItem(at: oldDirectory.deletingLastPathComponent()) }
    try Data("old".utf8).write(to: oldDirectory.appendingPathComponent(storeName))
    try Data("shared".utf8).write(to: sharedDirectory.appendingPathComponent(storeName))

    let outcome = try BrightLightsStorage.moveLegacyStore(
      from: oldDirectory, to: sharedDirectory, storeFileName: storeName,
      containerIdentifier: containerIdentifier
    )

    #expect(outcome == .conflict)
    #expect(outcome.notice?.contains("shared store is open") == true)
    #expect(try String(contentsOf: oldDirectory.appendingPathComponent(storeName), encoding: .utf8) == "old")
    #expect(try String(contentsOf: sharedDirectory.appendingPathComponent(storeName), encoding: .utf8) == "shared")
  }

  private func makeDatabase(at storeURL: URL) throws -> DatabaseQueue {
    var configuration = Configuration()
    configuration.prepareDatabase { db in
      try db.attachMetadatabase(containerIdentifier: containerIdentifier)
    }
    return try DatabaseQueue(path: storeURL.path, configuration: configuration)
  }

  private func makeDirectories() throws -> (URL, URL) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let oldDirectory = root.appendingPathComponent("Application Support")
    let sharedDirectory = root.appendingPathComponent("App Group")
    try FileManager.default.createDirectory(at: oldDirectory, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: sharedDirectory, withIntermediateDirectories: true)
    return (oldDirectory, sharedDirectory)
  }

  @Test
  func appGroupIdentifierComesFromTheBuildInfoDictionary() throws {
    #expect(try BrightLightsStorage.appGroupID(from: [
      BrightLightsStorage.appGroupInfoKey: "group.com.jonphillips.BrightLights.dev"
    ]) == "group.com.jonphillips.BrightLights.dev")
    #expect(throws: BrightLightsStorage.StorageError.self) {
      try BrightLightsStorage.appGroupID(from: [:])
    }
  }
}
