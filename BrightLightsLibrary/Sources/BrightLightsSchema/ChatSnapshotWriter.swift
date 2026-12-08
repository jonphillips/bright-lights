import Dependencies
import Foundation
import GRDB
import OSLog
import Sharing

public actor ChatSnapshotWriter {
  typealias WriteOperation = @Sendable (any DatabaseReader, URL) async throws -> Void

  private var task: Task<Void, Never>?
  private let logger = Logger(subsystem: "com.jonphillips.BrightLights", category: "ChatSnapshot")
  private let writeSnapshot: WriteOperation
  var observedChanges = 0
  var writes = 0
  var writeErrors = 0

  public init() {
    writeSnapshot = { database, destination in
      try BrightLightsChatSnapshot.write(from: database, to: destination)
    }
  }

  init(write: @escaping WriteOperation) {
    writeSnapshot = write
  }

  public func start(database: any DatabaseWriter, destination: URL) {
    guard task == nil else { return }
    task = Task { await run(database: database, destination: destination) }
  }

  public func stop() {
    task?.cancel()
    task = nil
  }

  private func run(database: any DatabaseWriter, destination: URL) async {
    @Dependency(\.continuousClock) var clock
    @Dependency(\.date) var date
    // The value is only a trigger: a count per table tracks the same region as the rows, without reading them.
    let observation = ValueObservation.tracking { db -> [Int] in
      let tables = try String.fetchAll(db, sql: "SELECT name FROM main.sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")
        .filter { $0 != "placeImages" && $0 != "grdb_migrations" }.sorted()
      return try tables.map { table in
        let escaped = table.replacingOccurrences(of: "\"", with: "\"\"")
        return try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM main.\"\(escaped)\"") ?? 0
      }
    }
    var isInitialValue = true
    var pendingWrite: Task<Void, Never>?
    do {
      for try await _ in observation.values(in: database) {
        if isInitialValue {
          isInitialValue = false
          do {
            try await write(database: database, destination: destination, now: date())
          } catch {
            record(error: error, at: date())
          }
          continue
        }
        observedChanges += 1
        // Cancelling stops a write still waiting out its debounce. One already writing runs on, so the next waits
        // for it: two writes never overlap.
        let previousWrite = pendingWrite
        previousWrite?.cancel()
        pendingWrite = Task {
          await previousWrite?.value
          do {
            try await clock.sleep(for: .seconds(5))
            try await self.write(database: database, destination: destination, now: date())
          } catch is CancellationError {
            return
          } catch {
            self.record(error: error, at: date())
          }
        }
      }
    } catch is CancellationError {
      pendingWrite?.cancel()
      return
    } catch {
      record(error: error, at: date())
    }
    pendingWrite?.cancel()
  }

  private func write(database: any DatabaseReader, destination: URL, now: Date) async throws {
    try await writeSnapshot(database, destination)
    writes += 1
    @Shared(.chatSnapshotLastWritten) var lastWritten
    @Shared(.chatSnapshotFailure) var failure
    @Shared(.chatSnapshotFailureDate) var failureDate
    $lastWritten.withLock { $0 = now }
    $failure.withLock { $0 = nil }
    $failureDate.withLock { $0 = nil }
  }

  private func record(error: any Error, at date: Date) {
    writeErrors += 1
    let message = error.localizedDescription
    @Shared(.chatSnapshotFailure) var failure
    @Shared(.chatSnapshotFailureDate) var failureDate
    $failure.withLock { $0 = message }
    $failureDate.withLock { $0 = date }
    logger.error("Snapshot write failed: \(message, privacy: .public)")
  }
}
