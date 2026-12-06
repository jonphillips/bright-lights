import Foundation
import GRDB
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

    let metadata = ".\(storeName).metadata-\(containerIdentifier).sqlite"
    #expect(BrightLightsStorage.planStoreMove(
      storeFileName: storeName, containerIdentifier: containerIdentifier,
      oldFileNames: [storeName, "\(storeName)-wal", "\(storeName)-shm", metadata, "\(metadata)-wal", "\(metadata)-shm"],
      sharedFileNames: []
    ) == .move([storeName, "\(storeName)-wal", "\(storeName)-shm", metadata, "\(metadata)-wal", "\(metadata)-shm"]))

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
  func moveTransfersAllStoreAndMetadataFiles() throws {
    let (oldDirectory, sharedDirectory) = try makeDirectories()
    defer { try? FileManager.default.removeItem(at: oldDirectory.deletingLastPathComponent()) }
    let fileNames = allStoreFiles
    for fileName in fileNames {
      try Data(fileName.utf8).write(to: oldDirectory.appendingPathComponent(fileName))
    }

    let outcome = try BrightLightsStorage.moveLegacyStore(
      from: oldDirectory, to: sharedDirectory, storeFileName: storeName,
      containerIdentifier: containerIdentifier
    )

    #expect(outcome == .moved)
    #expect(try Set(FileManager.default.contentsOfDirectory(atPath: sharedDirectory.path)) == Set(fileNames))
    #expect(try FileManager.default.contentsOfDirectory(atPath: oldDirectory.path).isEmpty)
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
        if source.lastPathComponent == "\(storeName)-wal", !didFail {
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

  @Test
  func movedStoreOpensAndReadsItsRowsAtTheNewLocation() throws {
    let (oldDirectory, sharedDirectory) = try makeDirectories()
    defer { try? FileManager.default.removeItem(at: oldDirectory.deletingLastPathComponent()) }
    let oldStoreURL = oldDirectory.appendingPathComponent(storeName)
    let original = try DatabaseQueue(path: oldStoreURL.path)
    try original.write { db in
      try db.execute(sql: "CREATE TABLE move_test (value TEXT NOT NULL)")
      try db.execute(sql: "INSERT INTO move_test (value) VALUES ('bright lights')")
    }
    try original.close()

    let outcome = try BrightLightsStorage.moveLegacyStore(
      from: oldDirectory, to: sharedDirectory, storeFileName: storeName,
      containerIdentifier: containerIdentifier
    )
    let movedStoreURL = sharedDirectory.appendingPathComponent(storeName)
    let moved = try DatabaseQueue(path: movedStoreURL.path)
    let value = try moved.read { db in try String.fetchOne(db, sql: "SELECT value FROM move_test") }

    #expect(outcome == .moved)
    #expect(value == "bright lights")
  }

  private var allStoreFiles: [String] {
    let metadata = ".\(storeName).metadata-\(containerIdentifier).sqlite"
    return [storeName, "\(storeName)-wal", "\(storeName)-shm", metadata, "\(metadata)-wal", "\(metadata)-shm"]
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
