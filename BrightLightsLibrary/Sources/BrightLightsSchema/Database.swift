import CloudSyncKit
import Dependencies
import Foundation
import OSLog
import SQLiteData

public enum BrightLightsStorage {
  public static let appGroupInfoKey = "BrightLightsAppGroupID"
  public static let migrationNoticeDefaultsKey = "BrightLightsStoreMigrationNotice"

  public enum StorageError: Error {
    case appGroupIdentifierUnavailable
    case appGroupUnavailable
  }

  public enum StoreMovePlan: Equatable, Sendable {
    case nothing
    case move([String])
    case conflict
  }

  public enum StoreMoveOutcome: Equatable, Sendable {
    case unchanged
    case moved
    case conflict
    case failed(String)

    public var notice: String? {
      switch self {
      case .unchanged, .moved:
        nil
      case .conflict:
        "Both the old and shared Bright Lights stores exist. The shared store is open; the old store was kept."
      case let .failed(message):
        "Bright Lights could not move its store into the shared container. The old store is open; the move will retry next launch. \(message)"
      }
    }
  }

  /// The app group per configuration. `project.yml`'s `BRIGHT_LIGHTS_APP_GROUP` must match; the app reads its own
  /// from `Info.plist`, and the Mac's chat helper, which has no bundle, uses this.
  public static func appGroupID(isDebug: Bool) -> String {
    isDebug ? "group.com.jonphillips.BrightLights.dev" : "group.com.jonphillips.BrightLights"
  }

  /// The Mac app-group store path, retained for diagnostics and tests. The chat helper reads `chatSnapshotURL`.
  public static func macDatabaseURL(home: URL, isDebug: Bool) -> URL {
    let container = home.appendingPathComponent("Library/Group Containers", isDirectory: true)
      .appendingPathComponent(appGroupID(isDebug: isDebug), isDirectory: true)
    return databaseURL(in: container, fileName: databaseFileName(isDebug: isDebug))
  }

  /// The read-only copy the chat helper can open outside the app group.
  public static func chatSnapshotURL(home: URL, isDebug: Bool) -> URL {
    let container = home.appendingPathComponent("Library/Application Support/BrightLights", isDirectory: true)
    return databaseURL(in: container, fileName: isDebug ? "chat-snapshot-development.sqlite" : "chat-snapshot.sqlite")
  }

  public static func databaseFileName(isDebug: Bool) -> String {
    isDebug ? "SQLiteData.db" : "BrightLights-Production.sqlite"
  }

  public static func databaseURL(in directory: URL, fileName: String) -> URL {
    directory.appendingPathComponent(fileName)
  }

  public static func appGroupID(from infoDictionary: [String: Any]) throws -> String {
    guard let identifier = infoDictionary[appGroupInfoKey] as? String, !identifier.isEmpty else {
      throw StorageError.appGroupIdentifierUnavailable
    }
    return identifier
  }

  public static func liveDatabaseURL(
    infoDictionary: [String: Any], fileManager: FileManager = .default
  ) throws -> URL {
    let identifier = try appGroupID(from: infoDictionary)
    guard let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: identifier) else {
      throw StorageError.appGroupUnavailable
    }
    return databaseURL(in: container, fileName: databaseFileName(isDebug: _isDebugBuild))
  }

  public static func planStoreMove(
    storeFileName: String,
    containerIdentifier: String,
    oldFileNames: Set<String>,
    sharedFileNames: Set<String>
  ) -> StoreMovePlan {
    let oldHasStore = oldFileNames.contains(storeFileName)
    let sharedHasStore = sharedFileNames.contains(storeFileName)
    if oldHasStore && sharedHasStore { return .conflict }
    guard oldHasStore else { return .nothing }

    let storeNameWithoutExtension = URL(fileURLWithPath: storeFileName).deletingPathExtension().lastPathComponent
    let metadataName = ".\(storeNameWithoutExtension).metadata-\(containerIdentifier).sqlite"
    let candidates = [
      "\(storeFileName)-wal",
      "\(storeFileName)-shm",
      "\(metadataName)-wal",
      "\(metadataName)-shm",
      metadataName,
      storeFileName,
    ]
    return .move(candidates.filter(oldFileNames.contains))
  }

  /// Moves the old store and SQLite sidecars before any connection opens. A partial
  /// move is rolled back so the caller can safely open the old location and retry later.
  public static func moveLegacyStore(
    from oldDirectory: URL,
    to sharedDirectory: URL,
    storeFileName: String,
    containerIdentifier: String,
    fileManager: FileManager = .default,
    moveItem injectedMoveItem: ((URL, URL) throws -> Void)? = nil
  ) throws -> StoreMoveOutcome {
    func fileNames(in directory: URL) throws -> Set<String> {
      guard fileManager.fileExists(atPath: directory.path) else { return [] }
      return Set(try fileManager.contentsOfDirectory(atPath: directory.path))
    }

    let plan = planStoreMove(
      storeFileName: storeFileName, containerIdentifier: containerIdentifier,
      oldFileNames: try fileNames(in: oldDirectory), sharedFileNames: try fileNames(in: sharedDirectory)
    )
    let moveItem = injectedMoveItem ?? { try fileManager.moveItem(at: $0, to: $1) }
    switch plan {
    case .nothing:
      return .unchanged
    case .conflict:
      return .conflict
    case let .move(fileNames):
      var moved: [String] = []
      do {
        for fileName in fileNames {
          try moveItem(oldDirectory.appendingPathComponent(fileName), sharedDirectory.appendingPathComponent(fileName))
          moved.append(fileName)
        }
        return .moved
      } catch {
        let moveFailure = error.localizedDescription
        var rollbackFailures: [String] = []
        for fileName in moved.reversed() {
          do {
            try moveItem(sharedDirectory.appendingPathComponent(fileName), oldDirectory.appendingPathComponent(fileName))
          } catch {
            rollbackFailures.append("\(fileName): \(error.localizedDescription)")
          }
        }
        let rollback = rollbackFailures.isEmpty ? "" : " Rollback errors: \(rollbackFailures.joined(separator: "; "))."
        return .failed("\(moveFailure).\(rollback)")
      }
    }
  }
}

private let _isDebugBuild: Bool = {
  #if DEBUG
    true
  #else
    false
  #endif
}()

extension DependencyValues {
  public mutating func bootstrapBrightLightsDatabase() throws {
    @Dependency(\.context) var context
    let logger = Logger(subsystem: "com.jonphillips.BrightLights", category: "Bootstrap")
    var configuration = Configuration()
    configuration.observesSuspensionNotifications = context == .live
    configuration.prepareDatabase { db in
      try db.attachMetadatabase(containerIdentifier: "iCloud.com.jonphillips.BrightLights")
    }

    let database: any DatabaseWriter
    if context == .live {
      let fileManager = FileManager.default
      let support = try fileManager.url(
        for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
      )
      let sharedStoreURL = try BrightLightsStorage.liveDatabaseURL(
        infoDictionary: Bundle.main.infoDictionary ?? [:], fileManager: fileManager
      )
      let outcome = try BrightLightsStorage.moveLegacyStore(
        from: support,
        to: sharedStoreURL.deletingLastPathComponent(),
        storeFileName: sharedStoreURL.lastPathComponent,
        containerIdentifier: "iCloud.com.jonphillips.BrightLights",
        fileManager: fileManager
      )
      let storeURL = switch outcome {
      case .failed:
        BrightLightsStorage.databaseURL(in: support, fileName: sharedStoreURL.lastPathComponent)
      default:
        sharedStoreURL
      }
      if let notice = outcome.notice {
        UserDefaults.standard.set(notice, forKey: BrightLightsStorage.migrationNoticeDefaultsKey)
        logger.error("Store migration issue: \(notice, privacy: .public)")
      } else {
        UserDefaults.standard.removeObject(forKey: BrightLightsStorage.migrationNoticeDefaultsKey)
        if outcome == .moved { logger.notice("Moved the database into the shared container") }
      }
      database = try SQLiteData.defaultDatabase(path: storeURL.path, configuration: configuration)
      syncStartGate.repeatBootstrapSuspensionIfExpired {
        NotificationCenter.default.post(name: Database.suspendNotification, object: nil)
      }
    } else {
      database = try SQLiteData.defaultDatabase(configuration: configuration)
    }
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(database)
    defaultDatabase = database
    syncEngineAvailable = false
    defaultSyncEngine = try Self.makeBrightLightsSyncEngine(for: database)
    syncEngineAvailable = true
  }

  /// The one list of synced tables. The bootstrap and the UI-test fixture store both build their engine here.
  public static func makeBrightLightsSyncEngine(for database: any DatabaseWriter) throws -> SyncEngine {
    try SyncEngine(
      for: database,
      tables: Household.self, Source.self, Listing.self, Stay.self, Reaction.self, TasteRecord.self, Person.self,
      TasteNote.self, Place.self, PlaceVisit.self, StayPlanItem.self, TableOutcome.self, PlaceList.self, PlaceListEntry.self,
      PlaceImage.self,
      PlaceFacet.self, PlaceLabel.self, PlaceLabelAssignment.self,
      PlaceLens.self, PlaceLensShelf.self,
      ArtistPlay.self,
      containerIdentifier: "iCloud.com.jonphillips.BrightLights",
      startImmediately: false
    )
  }
}
