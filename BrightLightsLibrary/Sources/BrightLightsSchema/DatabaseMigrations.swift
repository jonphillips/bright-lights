import SQLiteData

public enum BrightLightsDatabaseMigrations {
  public static func makeMigrator() -> DatabaseMigrator {
    var migrator = DatabaseMigrator()
    registerInitialSchemaV1(on: &migrator)
    registerSourceCheckingV2(on: &migrator)
    registerSourceFixesV3(on: &migrator)
    registerTasteRecordsV4(on: &migrator)
    registerRegistryVersionV5(on: &migrator)
    registerPeopleV6(on: &migrator)
    registerTasteNotesV7(on: &migrator)
    registerTasteSuggestionV8(on: &migrator)
    registerPlacesV8(on: &migrator)
    registerStayPlanItemsV9(on: &migrator)
    registerPlaceListsV10(on: &migrator)
    registerPlaceListShortNameV11(on: &migrator)
    registerPlaceImagesV12(on: &migrator)
    registerPlaceLabelsV13(on: &migrator)
    registerPlaceListRatingV14(on: &migrator)
    registerPlaceHoursV15(on: &migrator)
    registerPlaceDossierV16(on: &migrator)
    registerListingEventURLV17(on: &migrator)
    registerPlaceLensesV18(on: &migrator)
    registerCapturePagesV19(on: &migrator)
    registerCrowdListsV20(on: &migrator)
    registerListEntryPagesV21(on: &migrator)
    registerArtistPlaysV22(on: &migrator)
    registerApartmentV23(on: &migrator)
    registerTryForTableV24(on: &migrator)
    migrator.registerMigration("Add attending night v25") { db in
      try db.execute(sql: "ALTER TABLE \"reactions\" ADD COLUMN \"attendsAt\" TEXT")
    }
    migrator.registerMigration("Add list publisher icon v26") { db in
      try db.execute(sql: "ALTER TABLE \"placeLists\" ADD COLUMN \"publisherIcon\" BLOB")
    }
    migrator.registerMigration("Add artist plays index v27") { db in
      try db.execute(sql: """
        CREATE INDEX "index_artistPlays_on_householdID_and_artistKey" ON "artistPlays"("householdID", "artistKey", "id")
        """)
    }
    return migrator
  }

  private static func registerInitialSchemaV1(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Create Bright Lights shared schema v1") { db in
      try db.execute(sql: """
        CREATE TABLE "households" (
          "id" TEXT PRIMARY KEY NOT NULL, "name" TEXT NOT NULL, "createdAt" TEXT NOT NULL
        ) STRICT;
        CREATE TABLE "sources" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "householdID" TEXT NOT NULL REFERENCES "households"("id") ON DELETE CASCADE,
          "registryID" TEXT NOT NULL, "name" TEXT NOT NULL, "type" TEXT NOT NULL,
          "priority" TEXT NOT NULL, "area" TEXT NOT NULL, "mode" TEXT NOT NULL,
          "method" TEXT NOT NULL, "adapter" TEXT, "adapterVenue" TEXT,
          "listingURL" TEXT NOT NULL, "registeredHosts" TEXT NOT NULL,
          "excludedHosts" TEXT NOT NULL, "cadence" TEXT NOT NULL,
          "lastCheckedAt" TEXT, "lastCheckOutcome" TEXT NOT NULL,
          "lastListingCount" INTEGER, "consecutiveFailures" INTEGER NOT NULL,
          "createdAt" TEXT NOT NULL
        ) STRICT;
        CREATE TABLE "listings" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "sourceID" TEXT NOT NULL REFERENCES "sources"("id") ON DELETE CASCADE,
          "stableKey" TEXT NOT NULL, "title" TEXT NOT NULL, "performers" TEXT NOT NULL,
          "room" TEXT, "ticketURL" TEXT, "onSaleAt" TEXT, "startsAt" TEXT NOT NULL,
          "closesAt" TEXT, "status" TEXT NOT NULL, "rung" TEXT NOT NULL,
          "capturedBy" TEXT NOT NULL, "firstSeenAt" TEXT NOT NULL, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE TABLE "stays" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "householdID" TEXT NOT NULL REFERENCES "households"("id") ON DELETE CASCADE,
          "arrivesOn" TEXT NOT NULL, "departureKind" TEXT NOT NULL, "departsOn" TEXT
        ) STRICT;
        CREATE TABLE "reactions" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "listingID" TEXT NOT NULL REFERENCES "listings"("id") ON DELETE CASCADE,
          "kind" TEXT NOT NULL, "note" TEXT, "authorID" TEXT, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE INDEX "index_sources_on_householdID" ON "sources"("householdID");
        CREATE INDEX "index_listings_on_sourceID" ON "listings"("sourceID");
        CREATE INDEX "index_stays_on_householdID" ON "stays"("householdID");
        CREATE INDEX "index_reactions_on_listingID" ON "reactions"("listingID");
        """)
    }
  }

  private static func registerSourceCheckingV2(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add source checking state v2") { db in
      try db.execute(sql: """
        ALTER TABLE "households" ADD COLUMN "checkerDeviceID" TEXT;
        ALTER TABLE "households" ADD COLUMN "checkerDeviceName" TEXT;
        ALTER TABLE "households" ADD COLUMN "checkerClaimedAt" TEXT;
        ALTER TABLE "sources" ADD COLUMN "pagination" TEXT;
        ALTER TABLE "sources" ADD COLUMN "feedURL" TEXT;
        ALTER TABLE "sources" ADD COLUMN "retiredAt" TEXT;
        ALTER TABLE "sources" ADD COLUMN "lastContentHash" TEXT;
        ALTER TABLE "sources" ADD COLUMN "lastCheckNote" TEXT;
        """)
    }
  }

  private static func registerTasteSuggestionV8(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add taste suggestion v8") { db in
      try db.execute(sql: "ALTER TABLE \"tasteRecords\" ADD COLUMN \"suggestion\" TEXT")
    }
  }

  private static func registerPlacesV8(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add places v8") { db in
      try db.execute(sql: """
        CREATE TABLE "places" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "householdID" TEXT NOT NULL REFERENCES "households"("id") ON DELETE CASCADE,
          "name" TEXT NOT NULL, "latitude" REAL NOT NULL, "longitude" REAL NOT NULL,
          "address" TEXT, "mapItemIdentifier" TEXT, "websiteURL" TEXT,
          "kind" TEXT NOT NULL, "meals" TEXT NOT NULL DEFAULT '', "standing" TEXT NOT NULL,
          "authorID" TEXT, "note" TEXT, "whenKind" TEXT NOT NULL DEFAULT 'always',
          "seasonStart" INTEGER, "seasonEnd" INTEGER, "onceStart" TEXT, "onceEnd" TEXT,
          "createdAt" TEXT NOT NULL, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE TABLE "placeVisits" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "placeID" TEXT NOT NULL REFERENCES "places"("id") ON DELETE CASCADE,
          "day" TEXT NOT NULL, "meal" TEXT, "note" TEXT, "authorID" TEXT,
          "createdAt" TEXT NOT NULL
        ) STRICT;
        CREATE INDEX "index_places_on_householdID" ON "places"("householdID");
        CREATE INDEX "index_places_on_mapItemIdentifier" ON "places"("mapItemIdentifier");
        CREATE INDEX "index_placeVisits_on_placeID" ON "placeVisits"("placeID");
        """)
    }
  }

  private static func registerStayPlanItemsV9(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add stay plan items v9") { db in
      try db.execute(sql: """
        CREATE TABLE "stayPlanItems" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "stayID" TEXT NOT NULL REFERENCES "stays"("id") ON DELETE CASCADE,
          "placeID" TEXT NOT NULL, "day" TEXT, "meal" TEXT, "authorID" TEXT,
          "createdAt" TEXT NOT NULL, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE INDEX "index_stayPlanItems_on_stayID" ON "stayPlanItems"("stayID");
        """)
    }
  }

  private static func registerPlaceListsV10(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add place lists v10") { db in
      try db.execute(sql: """
        CREATE TABLE "placeLists" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "householdID" TEXT NOT NULL REFERENCES "households"("id") ON DELETE CASCADE,
          "title" TEXT NOT NULL, "publisher" TEXT, "pageURL" TEXT NOT NULL,
          "importedAt" TEXT NOT NULL, "createdAt" TEXT NOT NULL, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE TABLE "placeListEntries" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "listID" TEXT NOT NULL REFERENCES "placeLists"("id") ON DELETE CASCADE,
          "placeID" TEXT NOT NULL, "rank" INTEGER, "nameAsListed" TEXT NOT NULL,
          "detailsAsListed" TEXT, "addressAsListed" TEXT, "blurb" TEXT,
          "firstSeenOn" TEXT NOT NULL, "leftOn" TEXT,
          "createdAt" TEXT NOT NULL, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE INDEX "index_placeLists_on_householdID" ON "placeLists"("householdID");
        CREATE INDEX "index_placeLists_on_pageURL" ON "placeLists"("pageURL");
        CREATE INDEX "index_placeListEntries_on_listID" ON "placeListEntries"("listID");
        CREATE INDEX "index_placeListEntries_on_placeID" ON "placeListEntries"("placeID");
        """)
    }
  }

  private static func registerPlaceListShortNameV11(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add place list short name v11") { db in
      try db.execute(sql: "ALTER TABLE \"placeLists\" ADD COLUMN \"shortName\" TEXT")
    }
  }

  private static func registerPlaceImagesV12(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add place images v12") { db in
      try db.execute(sql: """
        CREATE TABLE "placeImages" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "placeID" TEXT NOT NULL REFERENCES "places"("id") ON DELETE CASCADE,
          "display" BLOB NOT NULL, "thumbnail" BLOB NOT NULL,
          "width" INTEGER NOT NULL, "height" INTEGER NOT NULL,
          "sourceKind" TEXT NOT NULL, "sourceURL" TEXT,
          "position" INTEGER NOT NULL, "createdAt" TEXT NOT NULL
        ) STRICT;
        CREATE INDEX "index_placeImages_on_placeID" ON "placeImages"("placeID");
        """)
    }
  }

  private static func registerPlaceLabelsV13(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add labels v13") { db in
      try db.execute(sql: """
        CREATE TABLE "placeFacets" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "householdID" TEXT NOT NULL REFERENCES "households"("id") ON DELETE CASCADE,
          "name" TEXT NOT NULL, "seedKey" TEXT, "position" INTEGER NOT NULL,
          "createdAt" TEXT NOT NULL, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE TABLE "placeLabels" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "householdID" TEXT NOT NULL REFERENCES "households"("id") ON DELETE CASCADE,
          "facetID" TEXT, "name" TEXT NOT NULL, "createdAt" TEXT NOT NULL, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE TABLE "placeLabelAssignments" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "placeID" TEXT NOT NULL REFERENCES "places"("id") ON DELETE CASCADE,
          "labelID" TEXT NOT NULL, "authorID" TEXT, "createdAt" TEXT NOT NULL
        ) STRICT;
        CREATE INDEX "index_placeFacets_on_householdID" ON "placeFacets"("householdID");
        CREATE INDEX "index_placeLabels_on_householdID" ON "placeLabels"("householdID");
        CREATE INDEX "index_placeLabels_on_facetID" ON "placeLabels"("facetID");
        CREATE INDEX "index_placeLabelAssignments_on_placeID" ON "placeLabelAssignments"("placeID");
        CREATE INDEX "index_placeLabelAssignments_on_labelID" ON "placeLabelAssignments"("labelID");
        """)
    }
  }

  private static func registerPlaceListRatingV14(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add list entry rating v14") { db in
      try db.execute(sql: "ALTER TABLE \"placeListEntries\" ADD COLUMN \"ratingAsListed\" TEXT")
    }
  }

  private static func registerPlaceHoursV15(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add place hours v15") { db in
      try db.execute(sql: """
        ALTER TABLE "places" ADD COLUMN "hours" TEXT;
        ALTER TABLE "places" ADD COLUMN "hoursSource" TEXT;
        ALTER TABLE "places" ADD COLUMN "hoursSourceURL" TEXT;
        ALTER TABLE "places" ADD COLUMN "hoursAsPrinted" TEXT;
        ALTER TABLE "places" ADD COLUMN "hoursReadAt" TEXT;
        ALTER TABLE "places" ADD COLUMN "hoursCheckedAt" TEXT;
        """)
    }
  }

  private static func registerPlaceDossierV16(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add place dossier v16") { db in
      try db.execute(sql: """
        ALTER TABLE "places" ADD COLUMN "businessStatus" TEXT;
        ALTER TABLE "places" ADD COLUMN "priceLevel" INTEGER;
        ALTER TABLE "places" ADD COLUMN "bookingWindow" TEXT;
        ALTER TABLE "places" ADD COLUMN "bookingURL" TEXT;
        ALTER TABLE "places" ADD COLUMN "dossier" TEXT;
        ALTER TABLE "places" ADD COLUMN "refreshedAt" TEXT;
        """)
    }
  }

  private static func registerListingEventURLV17(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add listing event URL v17") { db in
      try db.execute(sql: "ALTER TABLE \"listings\" ADD COLUMN \"eventURL\" TEXT")
    }
  }

  private static func registerRegistryVersionV5(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add registry version v5") { db in
      try db.execute(sql: "ALTER TABLE \"households\" ADD COLUMN \"registryVersion\" TEXT")
    }
  }

  private static func registerPeopleV6(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add people v6") { db in
      try db.execute(sql: """
        CREATE TABLE "people" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "householdID" TEXT NOT NULL REFERENCES "households"("id") ON DELETE CASCADE,
          "iCloudUserRecordName" TEXT NOT NULL,
          "displayName" TEXT NOT NULL DEFAULT '',
          "createdAt" TEXT NOT NULL
        ) STRICT;
        CREATE INDEX "index_people_on_householdID" ON "people"("householdID");
        """)
    }
  }

  private static func registerTasteNotesV7(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add taste notes v7") { db in
      try db.execute(sql: """
        CREATE TABLE "tasteNotes" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "householdID" TEXT NOT NULL REFERENCES "households"("id") ON DELETE CASCADE,
          "authorID" TEXT, "subject" TEXT, "body" TEXT NOT NULL,
          "createdAt" TEXT NOT NULL, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE INDEX "index_tasteNotes_on_householdID" ON "tasteNotes"("householdID");
        """)
    }
  }

  private static func registerTasteRecordsV4(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add taste records v4") { db in
      try db.execute(sql: """
        CREATE TABLE "tasteRecords" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "householdID" TEXT NOT NULL REFERENCES "households"("id") ON DELETE CASCADE,
          "sourceRegistryID" TEXT NOT NULL, "sourceName" TEXT NOT NULL,
          "stableKey" TEXT NOT NULL, "title" TEXT NOT NULL, "performers" TEXT NOT NULL,
          "room" TEXT, "startsAt" TEXT NOT NULL, "closesAt" TEXT,
          "kind" TEXT NOT NULL, "note" TEXT, "authorID" TEXT,
          "firstDecidedAt" TEXT NOT NULL, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE INDEX "index_tasteRecords_on_sourceRegistryID_and_stableKey"
          ON "tasteRecords"("sourceRegistryID", "stableKey");
        """)
    }
  }

  private static func registerSourceFixesV3(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add source fixes v3") { db in
      try db.execute(sql: """
        ALTER TABLE "sources" ADD COLUMN "startPageURL" TEXT;
        ALTER TABLE "sources" ADD COLUMN "flaggedAt" TEXT;
        ALTER TABLE "sources" ADD COLUMN "flagNote" TEXT;
        """)
    }
  }

  private static func registerPlaceLensesV18(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add place lenses v18") { db in
      try db.execute(sql: """
        CREATE TABLE "placeLenses" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "householdID" TEXT NOT NULL REFERENCES "households"("id") ON DELETE CASCADE,
          "name" TEXT NOT NULL, "baseQuery" TEXT NOT NULL, "showsRemainder" INTEGER NOT NULL,
          "position" INTEGER NOT NULL, "createdAt" TEXT NOT NULL, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE TABLE "placeLensShelves" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "lensID" TEXT NOT NULL REFERENCES "placeLenses"("id") ON DELETE CASCADE,
          "title" TEXT, "query" TEXT NOT NULL, "position" INTEGER NOT NULL,
          "createdAt" TEXT NOT NULL, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE INDEX "index_placeLenses_on_householdID" ON "placeLenses"("householdID");
        CREATE INDEX "index_placeLensShelves_on_lensID" ON "placeLensShelves"("lensID");
        """)
    }
  }

  private static func registerCapturePagesV19(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add capture pages v19") { db in
      try db.execute(sql: "ALTER TABLE \"sources\" ADD COLUMN \"capturePages\" TEXT")
    }
  }

  private static func registerCrowdListsV20(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add crowd lists v20") { db in
      try db.execute(sql: "ALTER TABLE \"placeListEntries\" ADD COLUMN \"mentions\" INTEGER")
      try db.execute(sql: "ALTER TABLE \"placeLists\" ADD COLUMN \"coverage\" TEXT")
    }
  }
  private static func registerListEntryPagesV21(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add list entry pages v21") { db in
      try db.execute(sql: "ALTER TABLE \"placeListEntries\" ADD COLUMN \"pageURL\" TEXT")
    }
  }

  private static func registerArtistPlaysV22(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add artist plays v22") { db in
      try db.execute(sql: """
        CREATE TABLE "artistPlays" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "householdID" TEXT NOT NULL REFERENCES "households"("id") ON DELETE CASCADE,
          "artistKey" TEXT NOT NULL, "name" TEXT NOT NULL, "plays" INTEGER NOT NULL,
          "selectionsYear" INTEGER, "replayYear" INTEGER, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE INDEX "index_artistPlays_on_householdID" ON "artistPlays"("householdID");
        """)
    }
  }
  private static func registerApartmentV23(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add the apartment v23") { db in
      try db.execute(sql: """
        ALTER TABLE "households" ADD COLUMN "homeAddress" TEXT;
        ALTER TABLE "households" ADD COLUMN "homeLatitude" REAL;
        ALTER TABLE "households" ADD COLUMN "homeLongitude" REAL;
        """)
    }
  }

  private static func registerTryForTableV24(on migrator: inout DatabaseMigrator) {
    migrator.registerMigration("Add try for a table v24") { db in
      try db.execute(sql: """
        ALTER TABLE "places" ADD COLUMN "triesForTableSince" TEXT;
        CREATE TABLE "tableOutcomes" (
          "id" TEXT PRIMARY KEY NOT NULL,
          "stayID" TEXT NOT NULL REFERENCES "stays"("id") ON DELETE CASCADE,
          "placeID" TEXT NOT NULL, "outcome" TEXT NOT NULL, "authorID" TEXT,
          "createdAt" TEXT NOT NULL, "updatedAt" TEXT NOT NULL
        ) STRICT;
        CREATE INDEX "index_tableOutcomes_on_stayID" ON "tableOutcomes"("stayID");
        """)
    }
  }

}
