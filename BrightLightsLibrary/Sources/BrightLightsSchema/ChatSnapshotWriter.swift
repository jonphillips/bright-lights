import Dependencies
import Foundation
import GRDB
import OSLog

public actor ChatSnapshotWriter {
  public static let lastWrittenKey = "BrightLightsChatSnapshotLastWritten"
  public static let lastFailureKey = "BrightLightsChatSnapshotLastFailure"
  public static let lastFailureDateKey = "BrightLightsChatSnapshotLastFailureDate"

  private var task: Task<Void, Never>?
  private let logger = Logger(subsystem: "com.jonphillips.BrightLights", category: "ChatSnapshot")

  public init() {}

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
            try write(database: database, destination: destination, now: date())
          } catch {
            record(error: error, at: date())
          }
          continue
        }
        pendingWrite?.cancel()
        pendingWrite = Task {
          do {
            try await clock.sleep(for: .seconds(5))
            try self.write(database: database, destination: destination, now: date())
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

  private func write(database: any DatabaseReader, destination: URL, now: Date) throws {
    try BrightLightsChatSnapshot.write(from: database, to: destination)
    let defaults = UserDefaults.standard
    defaults.set(now, forKey: Self.lastWrittenKey)
    defaults.removeObject(forKey: Self.lastFailureKey)
    defaults.removeObject(forKey: Self.lastFailureDateKey)
  }

  private func record(error: any Error, at date: Date) {
    let message = error.localizedDescription
    UserDefaults.standard.set(message, forKey: Self.lastFailureKey)
    UserDefaults.standard.set(date, forKey: Self.lastFailureDateKey)
    logger.error("Snapshot write failed: \(message, privacy: .public)")
  }
}
