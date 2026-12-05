import Dependencies
import Foundation
import SQLiteData

public enum BrightLightsStorage {
  /// The existing Debug store path used by SQLiteData's live default database.
  public static func developmentDatabaseURL(applicationSupportDirectory: URL) -> URL {
    applicationSupportDirectory.appendingPathComponent("SQLiteData.db")
  }

  public static func releaseDatabaseURL(applicationSupportDirectory: URL) -> URL {
    applicationSupportDirectory.appendingPathComponent("BrightLights-Production.sqlite")
  }
}

extension DependencyValues {
  public mutating func bootstrapBrightLightsDatabase() throws {
    var configuration = Configuration()
    configuration.prepareDatabase { db in
      try db.attachMetadatabase(containerIdentifier: "iCloud.com.jonphillips.BrightLights")
    }
    let database: any DatabaseWriter
    let support = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
    )
    #if DEBUG
      let storeURL = BrightLightsStorage.developmentDatabaseURL(applicationSupportDirectory: support)
    #else
      let storeURL = BrightLightsStorage.releaseDatabaseURL(applicationSupportDirectory: support)
    #endif
    database = try SQLiteData.defaultDatabase(path: storeURL.path, configuration: configuration)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(database)
    defaultDatabase = database
    defaultSyncEngine = try SyncEngine(
      for: database,
      tables: Household.self, Source.self, Listing.self, Stay.self, Reaction.self, TasteRecord.self, Person.self,
      TasteNote.self, Place.self, PlaceVisit.self, StayPlanItem.self, PlaceList.self, PlaceListEntry.self,
      PlaceImage.self,
      PlaceFacet.self, PlaceLabel.self, PlaceLabelAssignment.self,
      containerIdentifier: "iCloud.com.jonphillips.BrightLights",
      startImmediately: false
    )
  }
}
