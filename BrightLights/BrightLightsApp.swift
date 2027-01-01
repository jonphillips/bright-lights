import CloudKit
import ChatAccessKit
import CloudSyncKit
import CalendarKit
import CalendarKitEventKit
import Dependencies
import ImagingKit
#if os(macOS)
import AppKit
import Darwin
import Dispatch
#endif
import OSLog
import SQLiteData
import SwiftUI
import BrightLightsSchema
import BrightLightsPlaces
import Sharing
#if os(iOS)
import UIKit
#endif

@main
struct BrightLightsApp: App {
  @State private var travelTimes: TravelTimes
#if os(macOS)
  @NSApplicationDelegateAdaptor(BrightLightsMacDelegate.self) private var macDelegate
  private let checker = CheckerRuntime()
#elseif os(iOS)
  @UIApplicationDelegateAdaptor(BrightLightsIOSDelegate.self) private var iosDelegate
#endif

  init() {
    if ProcessInfo.processInfo.arguments.contains("-BrightLightsCloudKitSyncEnabled") {
      UserDefaults.standard.set(true, forKey: "BrightLightsCloudKitSyncEnabled")
    }
    @Dependency(\.brightLightsChatAccessContainer) var chatAccessContainer
    @Shared(.checkerDeviceID) var checkerDeviceID
    if UUID(uuidString: checkerDeviceID) == nil {
      $checkerDeviceID.withLock { $0 = UUID().uuidString }
    }
    let syncStartGate = SyncStartGate()
    let bootstrap: () throws -> Void = {
      try prepareDependencies {
        $0.syncStartGate = syncStartGate
        #if DEBUG
          if ProcessInfo.processInfo.arguments.contains(where: {
            $0.hasPrefix("-BrightLights") && ($0.hasSuffix("UITest") || $0 == "-BrightLightsNavigationCrashTest")
          }) {
            #if os(iOS)
              if ProcessInfo.processInfo.arguments.contains("-BrightLightsLocationOfferedUITest") {
                // Not asked yet; starting the stream is the ask, and it's answered yes.
                let asked = LockIsolated(false)
                $0.locationClient = LocationClient(
                  authorization: { asked.value ? .authorized : .notDetermined },
                  updates: { asked.setValue(true); return AsyncStream { $0.finish() } })
              }
            #endif
            if ProcessInfo.processInfo.arguments.contains("-BrightLightsCalendarUITest") {
              var reader = CalendarReader.testValue
              reader.calendars = {
                [
                  CalendarSource(id: "invented-shared", title: "Invented Shared", allowsContentModifications: true, colorHex: nil),
                  CalendarSource(id: "invented-home", title: "Invented Home", allowsContentModifications: true, colorHex: nil),
                  CalendarSource(id: "invented-holidays", title: "Invented Holidays", allowsContentModifications: false, colorHex: nil),
                ]
              }
              reader.events = { _, ids in
                calendarUITestEvents().filter { event in
                  ids.contains(event.title == "Invented My New York Event" ? "invented-home" : "invented-shared")
                }
              }
              $0.calendarReader = reader
              $0.calendarWriter = CalendarWriter.testValue
            }
            if ProcessInfo.processInfo.arguments.contains("-BrightLightsRefreshReviewUITest") {
              try useRefreshReviewUITestInbox(&$0)
            }
            if ProcessInfo.processInfo.arguments.contains("-BrightLightsGettingHomeUITest") {
              $0.travelTimeClient = TravelTimeClient { _, _, mode, _ in mode == .walking ? 14 : 22 }
            }
            var configuration = Configuration()
            configuration.prepareDatabase { db in
              try db.attachMetadatabase(containerIdentifier: "iCloud.com.jonphillips.BrightLights")
            }
            let url = FileManager.default.temporaryDirectory
              .appending(path: "BrightLightsUITest-\(UUID().uuidString).sqlite")
            let database = try DatabaseQueue(path: url.path(percentEncoded: false), configuration: configuration)
            try BrightLightsDatabaseMigrations.makeMigrator().migrate(database)
            let syncEngine = try DependencyValues.makeBrightLightsSyncEngine(for: database)
            $0.defaultDatabase = database
            $0.defaultSyncEngine = syncEngine
            $0.syncEngineAvailable = false
            if ProcessInfo.processInfo.arguments.contains("-BrightLightsOneReviewUITest") {
              try database.write { db in
                guard try Source.fetchCount(db) == 0 else { throw ReviewFixtureError.nonemptyDatabase }
                let household = try Household.ensureDefault(in: db, sharing: { _ in .private })
                try seedOneReviewUITestData(householdID: household.id, in: db)
              }
              return
            }
          } else {
            try $0.bootstrapBrightLightsDatabase()
          }
        #else
          try $0.bootstrapBrightLightsDatabase()
        #endif
        let willSync = BrightLightsSyncPolicy.isEnabled(
          debugOptIn: UserDefaults.standard.bool(forKey: "BrightLightsCloudKitSyncEnabled")
        ) && $0.syncEngineAvailable
        try $0.defaultDatabase.write { db in
          let sharing = try Household.sharingLookup(in: db)
          let household = try Household.ensureDefault(in: db, sharing: sharing)
          try PlaceLabelOperations.converge(householdID: household.id, now: .now, in: db)
          try PlaceListOperations.converge(householdID: household.id, now: .now, in: db)
          try Source.syncAtLaunch(willSync: willSync, in: db, sharing: sharing)
          _ = try TasteRecord.backfill(in: db)
          #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-BrightLightsApartmentUITest") {
              try Household.setApartment(.init(address: "12 Imaginary Lane", latitude: 40.72, longitude: -73.96),
                householdID: household.id, in: db)
              for (name, latitude) in [("Imaginary Zebra", 40.7202), ("Imaginary Mango", 40.722), ("Imaginary Apple", 40.725)] {
                let place = Place(id: UUID(), householdID: household.id, name: name,
                  latitude: latitude, longitude: -73.96, kind: .food, createdAt: .now, updatedAt: .now)
                try Place.insert { Place.Draft(place) }.execute(db)
              }
            }
            if ProcessInfo.processInfo.arguments.contains("-BrightLightsGettingHomeUITest") {
              if !ProcessInfo.processInfo.arguments.contains("-BrightLightsNoApartmentUITest") {
                try Household.setApartment(.init(address: "12 Imaginary Lane", latitude: 40.72, longitude: -73.96),
                  householdID: household.id, in: db)
              }
              var calendar = Calendar(identifier: .gregorian)
              calendar.timeZone = TimeZone(identifier: "America/New_York")!
              let seedDate = ProcessInfo.processInfo.environment["BRIGHT_LIGHTS_STAY_SEED_DATE"]
                .flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) ?? .now
              let day = calendar.date(byAdding: .day, value: 10, to: calendar.startOfDay(for: seedDate))!
              if let venue = try Source.where({ $0.registryID.eq("bell-house") }).fetchOne(db) {
                let start = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: day)!
                let listing = Listing(id: UUID(), sourceID: venue.id, stableKey: "imaginary-evening-show",
                  title: "Imaginary Evening Show", startsAt: start, rung: .adapter, capturedBy: .browser)
                try Listing.insert { Listing.Draft(listing) }.execute(db)
                let reaction = Reaction(id: listing.id, listingID: listing.id, kind: .kept, updatedAt: .now)
                try Reaction.insert { Reaction.Draft(reaction) }.execute(db)
              }
            }
            if ProcessInfo.processInfo.arguments.contains("-BrightLightsResponsivenessUITest") {
              try seedResponsivenessUITestData(householdID: household.id, in: db)
            }
            if ProcessInfo.processInfo.arguments.contains("-BrightLightsNavigationUITest") {
              if ProcessInfo.processInfo.arguments.contains("-BrightLightsListCleanupUITest") {
                for id in ["00000000-0000-4000-8000-000000000097", "00000000-0000-4000-8000-000000000105"] {
                  if let id = UUID(uuidString: id) { try PlaceOperations.deletePlace(id, in: db) }
                }
              }
              try seedNavigationUITestData(householdID: household.id,
                includeCrashList: ProcessInfo.processInfo.arguments.contains("-BrightLightsNavigationCrashTest"), in: db)
              if ProcessInfo.processInfo.arguments.contains("-BrightLightsDossierUITest") {
                try seedDossierUITestData(householdID: household.id, in: db)
              }
              if ProcessInfo.processInfo.arguments.contains("-BrightLightsEverySourceUITest") {
                try seedEverySourceUITestData(householdID: household.id, in: db)
              }
              try seedDeviceGateUITestData(householdID: household.id, in: db)
            }
          #endif
        }
      }
    }
    do {
      #if os(iOS)
        try syncStartGate.performExpiringBootstrap(bootstrap)
      #else
        try bootstrap()
      #endif
    } catch {
      #if os(iOS)
        if syncStartGate.shouldExitBootstrap(for: error) {
          Logger(subsystem: "com.jonphillips.BrightLights", category: "Bootstrap")
            .notice("Bootstrap expired and database setup was interrupted; exiting for a clean launch")
          exit(0)
        }
      #endif
      fatalError("Bright Lights database setup failed: \(error)")
    }
    @Dependency(\.travelTimeClient) var travelTimeClient
    _travelTimes = State(initialValue: TravelTimes(client: travelTimeClient))
    Task { await startSyncIfEnabled() }
#if os(macOS)
    @Dependency(\.context) var context
    TerminationSignalHandler.installIfNeeded(context: context)
    @Dependency(\.defaultDatabase) var database
    if context == .live {
      let writer = ChatSnapshotWriter()
#if DEBUG
      let isDebug = true
#else
      let isDebug = false
#endif
      let destination = BrightLightsStorage.chatSnapshotURL(
        home: FileManager.default.homeDirectoryForCurrentUser,
        isDebug: isDebug
      )
      Task { await writer.start(database: database, destination: destination) }
    }
    Task {
      do {
        _ = try await chatAccessContainer.resolveAndCreateInbox()
      } catch {
        Logger(subsystem: "com.jonphillips.BrightLights", category: "Chat Access")
          .error("Chat Access inbox could not be prepared: \(error.localizedDescription, privacy: .public)")
      }
    }
    let checker = self.checker
    Task {
      await checker.restoreLoginItemIfNeeded()
      checker.startIfEnabled()
    }
#endif
  }

  var body: some Scene {
    #if os(macOS)
    WindowGroup { AppContainer().environment(checker).environment(\.travelTimes, travelTimes) }
      .commands { CommandGroup(replacing: .appSettings) { SettingsCommand() } }
    #else
    WindowGroup { AppContainer().environment(\.travelTimes, travelTimes) }
    #endif
  }
}

#if os(macOS)
private struct SettingsCommand: View {
  @FocusedValue(AppRouter.self) private var router

  var body: some View {
    Button("Settings…") { router?.selection = .settings }
      .keyboardShortcut(",", modifiers: .command)
      .disabled(router == nil)
  }
}

@MainActor
private enum TerminationSignalHandler {
  private static var source: DispatchSourceSignal?

  static func installIfNeeded(context: DependencyContext) {
    guard shouldInstallTerminationSignalHandler(context: context) else { return }
    signal(SIGTERM, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    source.setEventHandler {
      MainActor.assumeIsolated {
        NSApplication.shared.terminate(nil)
      }
    }
    source.resume()
    self.source = source
  }
}
#endif

func shouldInstallTerminationSignalHandler(context: DependencyContext) -> Bool {
  context == .live
}

func startSyncIfEnabled() async {
  guard BrightLightsSyncPolicy.isEnabled(
    debugOptIn: UserDefaults.standard.bool(forKey: "BrightLightsCloudKitSyncEnabled")
  ) else { return }
  @Dependency(\.syncEngineAvailable) var engineAvailable
  guard engineAvailable else { return }
  @Dependency(\.syncStartGate) var gate
  @Dependency(\.defaultSyncEngine) var engine
  @Dependency(\.defaultDatabase) var database
  await gate.run {
    do {
      guard try await CKContainer(identifier: "iCloud.com.jonphillips.BrightLights").accountStatus() == .available else { return }
      try await gate.start {
        try await engine.start()
        try await engine.syncChanges()
        let recordName = try? await CKContainer(identifier: "iCloud.com.jonphillips.BrightLights").userRecordID().recordName
        try await reconcileHouseholdAndSync(recordName: recordName, database: database, engine: engine)
      }
    } catch {
      Logger(subsystem: "com.jonphillips.BrightLights", category: "Sync")
        .error("CloudKit sync could not start; Bright Lights remains local-only: \(error)")
    }
  }
}

private func reconcileHouseholdAndSync(
  recordName: String?, database: any DatabaseWriter, engine: SyncEngine
) async throws {
  try await database.write { db in
    let sharing = try Household.sharingLookup(in: db)
    let household = try Household.ensureDefault(in: db, sharing: sharing)
    try PlaceLabelOperations.converge(householdID: household.id, now: .now, in: db)
    try PlaceListOperations.converge(householdID: household.id, now: .now, in: db)
    try Source.syncFromRegistry(in: db, sharing: sharing)
    _ = try TasteRecord.backfill(in: db)
    try bindCurrentPerson(recordName, household, in: db)
  }
  try await engine.syncChanges()
}

private func bindCurrentPerson(_ recordName: String?, _ household: Household, in db: Database) throws {
  guard let recordName else { return }
  let metadata = try Household.syncMetadata(for: household, in: db)
  let givenName = metadata?.share?.currentUserParticipant?.userIdentity.nameComponents?.givenName
  let id = try Person.bind(recordName: recordName, participantGivenName: givenName, in: household, db: db)
  @Shared(.currentPersonID) var currentPersonID
  $currentPersonID.withLock { $0 = id.uuidString }
}

#if DEBUG
private enum ReviewFixtureError: Error { case nonemptyDatabase }

private func seedOneReviewUITestData(householdID: UUID, in db: Database) throws {
  let now = Date.now
  for (index, name) in ["First", "Second", "Third"].enumerated() {
    let id = UUID(uuidString: "00000000-0000-4000-8000-00000000190\(index)")!
    let source = Source(
      id: id, householdID: householdID, registryID: "fictional-review-\(index)",
      name: "Fictional \(name) Review Source", type: "venue", priority: "core", area: "Example",
      mode: .manual, method: "fixture", listingURL: "https://example.com/\(index)",
      registeredHosts: "[]", cadence: "weekly", createdAt: now
    )
    try Source.insert { Source.Draft(source) }.execute(db)
    if index < 2 {
      let listing = Listing(
        id: UUID(uuidString: "00000000-0000-4000-8000-00000000191\(index)")!,
        sourceID: id, stableKey: "fictional-review-\(index)", title: "Fictional \(name) Review Show",
        startsAt: now.addingTimeInterval(86_400), rung: .adapter, capturedBy: .browser,
        firstSeenAt: now, updatedAt: now
      )
      try Listing.insert { Listing.Draft(listing) }.execute(db)
    }
  }
}

// UI-test fixture only: the brief sizes this to 300 places, four lists with 20–100
// entries, two facets, and three pictures on 50 places to match Jon's store.
private func seedResponsivenessUITestData(householdID: UUID, in db: Database) throws {
  let now = Date.now
  let focusPlaceID = UUID(uuidString: "00000000-0000-4000-8000-000000000200")!
  let placeIDs = (0..<300).map { index in
    index == 0 ? focusPlaceID : UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", 201 + index))!
  }
  var places: [Place] = []
  for (index, id) in placeIDs.enumerated() {
    let name = index == 0 ? "Responsiveness Test Place" : String(format: "Responsiveness Test Place %03d", index)
    places.append(Place(id: id, householdID: householdID, name: name,
      latitude: 40.70 + Double(index % 20) * 0.001, longitude: -73.98 + Double(index % 20) * 0.001,
      kind: .food, createdAt: now, updatedAt: now))
  }
  try Place.upsert { places.map(Place.Draft.init) }.execute(db)

  let headerWidthPlaces = [
    Place(id: UUID(uuidString: "00000000-0000-4000-8000-000000000510")!, householdID: householdID,
      name: "Header Portrait Test Place", latitude: 40.72, longitude: -73.95, kind: .food,
      createdAt: now, updatedAt: now),
    Place(id: UUID(uuidString: "00000000-0000-4000-8000-000000000511")!, householdID: householdID,
      name: "Header Wide Test Place", latitude: 40.72, longitude: -73.94, kind: .food,
      createdAt: now, updatedAt: now),
    Place(id: UUID(uuidString: "00000000-0000-4000-8000-000000000512")!, householdID: householdID,
      name: "Header No Picture Test Place", latitude: 40.72, longitude: -73.93, kind: .food,
      createdAt: now, updatedAt: now),
  ]
  try Place.upsert { headerWidthPlaces.map(Place.Draft.init) }.execute(db)

  #if os(iOS)
    // Test a tall and a wide image against the detail's fixed 180-point header.
    let rendererFormat = UIGraphicsImageRendererFormat()
    rendererFormat.scale = 1
    let portraitSize = CGSize(width: 72, height: 180)
    let portrait = UIGraphicsImageRenderer(size: portraitSize, format: rendererFormat).pngData { context in
      UIColor.systemIndigo.setFill()
      context.fill(CGRect(origin: .zero, size: portraitSize))
    }
    let wideSize = CGSize(width: 180, height: 72)
    let wide = UIGraphicsImageRenderer(size: wideSize, format: rendererFormat).pngData { context in
      UIColor.systemTeal.setFill()
      context.fill(CGRect(origin: .zero, size: wideSize))
    }
    let portraitImage = PlaceImage(id: UUID(uuidString: "00000000-0000-4000-8000-000000000520")!,
      placeID: headerWidthPlaces[0].id,
      image: ProcessedImage(display: portrait, thumbnail: portrait, width: 72, height: 180),
      sourceKind: .photos, position: 0, createdAt: now)
    let wideImage = PlaceImage(id: UUID(uuidString: "00000000-0000-4000-8000-000000000521")!,
      placeID: headerWidthPlaces[1].id,
      image: ProcessedImage(display: wide, thumbnail: wide, width: 180, height: 72),
      sourceKind: .photos, position: 0, createdAt: now)
    try PlaceImage.upsert { [portraitImage, wideImage].map(PlaceImage.Draft.init) }.execute(db)
  #endif

  let seededFacets = try PlaceFacet.fetchAll(db).filter { $0.householdID == householdID }
  guard let cuisineFacet = seededFacets.first(where: { $0.seedKey == .cuisine }),
    let neighborhoodFacet = seededFacets.first(where: { $0.seedKey == .neighborhood }) else { return }
  let facetIDs = [cuisineFacet.id, neighborhoodFacet.id]
  var labels: [PlaceLabel] = []
  for index in 0..<12 {
    let labelID = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", 700 + index))!
    let labelName: String
    if index == 0 {
      labelName = "Sichuan"
    } else if index < 6 {
      labelName = "Cuisine \(index + 1)"
    } else {
      labelName = "Neighborhood \(index - 5)"
    }
    labels.append(PlaceLabel(id: labelID, householdID: householdID, facetID: facetIDs[index / 6],
      name: labelName, createdAt: now, updatedAt: now))
  }
  try PlaceLabel.upsert { labels.map(PlaceLabel.Draft.init) }.execute(db)
  var assignments: [PlaceLabelAssignment] = []
  for (index, place) in places.enumerated() {
    let cuisineIndex = index % 6
    let neighborhoodIndex = 6 + cuisineIndex
    for labelIndex in [cuisineIndex, neighborhoodIndex] {
      let assignmentID = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", 900 + index * 2 + labelIndex / 6))!
      assignments.append(PlaceLabelAssignment(id: assignmentID, placeID: place.id,
        labelID: labels[labelIndex].id, createdAt: now))
    }
  }
  try PlaceLabelAssignment.upsert { assignments.map(PlaceLabelAssignment.Draft.init) }.execute(db)

  let listSizes = [20, 40, 60, 100]
  for (listIndex, count) in listSizes.enumerated() {
    let listID = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", 1200 + listIndex))!
    let list = PlaceList(id: listID, householdID: householdID,
      title: "Responsiveness Test List \(listIndex + 1)", pageURL: "https://example.com/list-\(listIndex + 1)",
      importedAt: now, createdAt: now, updatedAt: now)
    try PlaceList.upsert { PlaceList.Draft(list) }.execute(db)
    let entries = (0..<count).map { index in
      let place = places[(index + listIndex * 37) % places.count]
      return PlaceListEntry(id: PlaceListEntry.id(listID: listID, placeID: place.id), listID: listID,
        placeID: place.id, rank: index + 1, nameAsListed: place.name, firstSeenOn: now,
        createdAt: now, updatedAt: now)
    }
    try PlaceListEntry.upsert { entries.map(PlaceListEntry.Draft.init) }.execute(db)
  }

  let pixel = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j2ioAAAAASUVORK5CYII=")!
  for (placeIndex, place) in places.prefix(50).enumerated() {
    for position in 0..<3 {
      let idValue = 2000 + placeIndex * 3 + position
      let id = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", idValue))!
      let image = PlaceImage(id: id, placeID: place.id,
        image: ProcessedImage(display: pixel, thumbnail: pixel, width: 1, height: 1),
        sourceKind: .photos, position: position, createdAt: now)
      try PlaceImage.upsert { PlaceImage.Draft(image) }.execute(db)
    }
  }
}

// UI-test fixture for the filing order and dossier layout.
private func seedDossierUITestData(householdID: UUID, in db: Database) throws {
  let now = Date.now
  func id(_ value: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", value))! }
  let source = PlaceSource(url: "https://example.com/fable/about", at: now)
  let facts = PlaceFacts(dossier: PlaceDossier(knownFor: .init(value: "A fictional supper club.", source: source)))!
  let places = [
    Place(id: id(600), householdID: householdID, name: "Eagle Room", latitude: 40.71, longitude: -73.95,
      kind: .food, createdAt: now, updatedAt: now),
    Place(id: id(601), householdID: householdID, name: "The Fable Room", latitude: 40.72, longitude: -73.95,
      kind: .food, meals: Meals([.dinner]), createdAt: now, updatedAt: now, facts: facts),
    Place(id: id(602), householdID: householdID, name: "Garnet Room", latitude: 40.73, longitude: -73.95,
      kind: .food, createdAt: now, updatedAt: now),
  ]
  try Place.upsert { places.map(Place.Draft.init) }.execute(db)
  let facets = try PlaceFacet.fetchAll(db).filter { $0.householdID == householdID }
  let atmosphere = PlaceFacet(id: id(603), householdID: householdID, name: "Atmosphere", position: 2,
    createdAt: now, updatedAt: now)
  try PlaceFacet.upsert { PlaceFacet.Draft(atmosphere) }.execute(db)
  let labels = [
    PlaceLabel(id: id(604), householdID: householdID, facetID: facets.first { $0.seedKey == .neighborhood }?.id,
      name: "Greenpoint", createdAt: now, updatedAt: now),
    PlaceLabel(id: id(605), householdID: householdID, facetID: facets.first { $0.seedKey == .cuisine }?.id,
      name: "Fable cuisine", createdAt: now, updatedAt: now),
    PlaceLabel(id: id(606), householdID: householdID, facetID: atmosphere.id,
      name: "Cozy", createdAt: now, updatedAt: now),
    PlaceLabel(id: id(607), householdID: householdID, name: "Late night", createdAt: now, updatedAt: now),
  ]
  try PlaceLabel.upsert { labels.map(PlaceLabel.Draft.init) }.execute(db)
  let assignments = labels.map {
    PlaceLabelAssignment(id: PlaceLabelAssignment.id(placeID: places[1].id, labelID: $0.id),
      placeID: places[1].id, labelID: $0.id, createdAt: now)
  }
  try PlaceLabelAssignment.upsert { assignments.map(PlaceLabelAssignment.Draft.init) }.execute(db)
  let galleryTitles = ProcessInfo.processInfo.arguments.contains("-BrightLightsGalleryUITest")
    ? ["Aardvark Guide to Fictional Supper Rooms Across the Entire City and Beyond", "Fictional Night Guide"]
    : ["Fictional Supper Guide", "Fictional Night Guide"]
  for (index, title) in galleryTitles.enumerated() {
    let list = PlaceList(id: id(610 + index), householdID: householdID, title: title,
      pageURL: "https://example.com/fable-guide-\(index)", importedAt: now, createdAt: now, updatedAt: now)
    try PlaceList.upsert { PlaceList.Draft(list) }.execute(db)
    if ProcessInfo.processInfo.arguments.contains("-BrightLightsGalleryUITest") { continue }
    let entry = PlaceListEntry(id: PlaceListEntry.id(listID: list.id, placeID: places[1].id),
      listID: list.id, placeID: places[1].id, rank: index + 1, nameAsListed: ProcessInfo.processInfo.arguments.contains("-BrightLightsListNamesUITest") ? places[1].name.lowercased() : places[1].name,
      blurb: "A fictional recommendation from the guide.", firstSeenOn: now, createdAt: now, updatedAt: now)
    try PlaceListEntry.upsert { PlaceListEntry.Draft(entry) }.execute(db)
  }
  if ProcessInfo.processInfo.arguments.contains("-BrightLightsListNamesUITest") {
    let rated = PlaceListEntry(id: PlaceListEntry.id(listID: id(611), placeID: places[2].id), listID: id(611),
      placeID: places[2].id, rank: nil, nameAsListed: places[2].name, ratingAsListed: "8.4",
      firstSeenOn: now, createdAt: now, updatedAt: now)
    try PlaceListEntry.upsert { PlaceListEntry.Draft(rated) }.execute(db)
  }
  if ProcessInfo.processInfo.arguments.contains("-BrightLightsSeveralListsUITest") {
    // A second untried place and a tried one on both guides, so Not yet has something to drop.
    let tried = Place(id: id(615), householdID: householdID, name: "Heron Room", latitude: 40.72, longitude: -73.93,
      kind: .food, standing: .tried(nil), createdAt: now, updatedAt: now)
    try Place.upsert { Place.Draft(tried) }.execute(db)
    for listID in [id(610), id(611)] {
      for place in [places[2], tried] {
        let entry = PlaceListEntry(id: PlaceListEntry.id(listID: listID, placeID: place.id),
          listID: listID, placeID: place.id, rank: nil, nameAsListed: place.name,
          firstSeenOn: now, createdAt: now, updatedAt: now)
        try PlaceListEntry.upsert { PlaceListEntry.Draft(entry) }.execute(db)
      }
    }
  }
  // Files between the Night and Supper guides, and would come last if "The" counted.
  let filedList = PlaceList(id: id(613), householdID: householdID, title: "The Fictional Opera Guide",
    pageURL: "https://example.com/opera-guide", importedAt: now, createdAt: now, updatedAt: now)
  try PlaceList.upsert { PlaceList.Draft(filedList) }.execute(db)
  #if os(iOS)
    let size = CGSize(width: 600, height: 240)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let image = UIGraphicsImageRenderer(size: size, format: format).pngData { context in
      UIColor.systemIndigo.setFill()
      context.fill(CGRect(origin: .zero, size: size))
      UIColor.systemTeal.setFill()
      context.fill(CGRect(x: 0, y: 170, width: 600, height: 70))
      UIColor.systemOrange.setFill()
      context.fill(CGRect(x: 245, y: 42, width: 110, height: 110))
    }
    let photo = PlaceImage(id: id(612), placeID: places[1].id,
      image: ProcessedImage(display: image, thumbnail: image, width: 600, height: 240),
      sourceKind: .photos, position: 0, createdAt: now)
    try PlaceImage.upsert { PlaceImage.Draft(photo) }.execute(db)
  #endif
}

// UI-test fixture only: Release builds, TestFlight included, never contain it.
private func seedEverySourceUITestData(householdID: UUID, in db: Database) throws {
  let now = Date.now
  for (suffix, name, mode) in [
    ("701", "Fictional Current Manual", SourceMode.manual),
    ("702", "Fictional Mini Alpha", .automated),
    ("703", "Fictional Mini Beta", .automated),
    ("704", "The Fictional Mini Alto", .automated),
  ] {
    let id = UUID(uuidString: "00000000-0000-4000-8000-000000000\(suffix)")!
    let source = Source(id: id, householdID: householdID, registryID: "fictional-every-source-\(suffix)",
      name: name, type: "venue", priority: "core", area: "Example", mode: mode, method: "fixture",
      listingURL: "https://example.com/\(suffix)", registeredHosts: "[]", cadence: "nightly",
      lastCheckedAt: now.addingTimeInterval(-3_600), lastCheckOutcome: .succeeded,
      lastListingCount: mode == .automated ? 1 : nil, createdAt: now)
    try Source.upsert { Source.Draft(source) }.execute(db)
    if mode == .automated {
      let listingID = UUID(uuidString: "00000000-0000-4000-8000-0000000008\(suffix.suffix(2))")!
      let listing = Listing(id: listingID, sourceID: id, stableKey: "fictional-\(suffix)",
        title: "\(name) Show", startsAt: now.addingTimeInterval(2 * 86_400),
        rung: .adapter, capturedBy: .mac, firstSeenAt: now, updatedAt: now)
      try Listing.upsert { Listing.Draft(listing) }.execute(db)
      let reaction = Reaction(id: listingID, listingID: listingID, kind: .cleared, updatedAt: now)
      try Reaction.upsert { Reaction.Draft(reaction) }.execute(db)
    }
  }
}

private let uiTestCalendarToken = UUID().uuidString

/// A New York time on a day of the seeded next stay; day 0 is its arrival.
private func uiTestStayTime(day: Int, hour: Int) -> Date {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(identifier: "America/New_York")!
  let seedDate = ProcessInfo.processInfo.environment["BRIGHT_LIGHTS_STAY_SEED_DATE"]
    .flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) ?? .now
  let date = calendar.date(byAdding: .day, value: 10 + day, to: calendar.startOfDay(for: seedDate))!
  return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: date)!
}

// UI-test fixture only: an inbox holding one invented refresh set, one of whose places we don't have.
private func useRefreshReviewUITestInbox(_ values: inout DependencyValues) throws {
  let root = FileManager.default.temporaryDirectory
    .appending(path: "BrightLightsUITestInbox-\(UUID().uuidString)", directoryHint: .isDirectory)
  let folder = ChatAccessFolder(containerURL: root, isDevelopment: false)
  try FileManager.default.createDirectory(at: folder.inboxURL, withIntermediateDirectories: true)
  let file = folder.inboxURL.appending(path: "invented.blrefresh")
  let ref = PlaceRefreshQueue.ref(for: UUID(uuidString: "00000000-0000-4000-8000-000000000097")!)
  try """
    {"places":[
    {"ref":"\(ref)","name":"Fictional Map Test Place","price":{"value":2,"source":"https://example.com","quote":"$$"}},
    {"ref":"00000000","name":"Invented Vanished Room","nothing_found":true}]}
    """.write(to: file, atomically: true, encoding: .utf8)
  values.brightLightsPlacesChatAccessContainer = ChatAccessContainerClient(
    resolveFolder: { folder }, resolveAndCreateInbox: { folder })
  values.chatInboxFiles = .live
  values.chatInboxRefreshFiles = .live
  values.chatInboxWatcher = { _ in
    ChatInboxObservation(snapshots: AsyncStream {
      $0.yield([ChatInboxSnapshot(url: file, name: file.lastPathComponent, isCurrent: true)])
    }, stop: {})
  }
}

// UI-test fixture only: invented events on the invented calendar.
private func calendarUITestEvents() -> [CalendarObservedEvent] {
  let arguments = ProcessInfo.processInfo.arguments
  func event(_ title: String, day: Int, hour: Int, location: String? = nil) -> CalendarObservedEvent {
    let start = uiTestStayTime(day: day, hour: hour)
    return CalendarObservedEvent(
      id: "\(uiTestCalendarToken)-\(title)", title: title, location: location,
      temporal: .absolute(start: start, end: start.addingTimeInterval(3_600),
        timeZone: TimeZone(identifier: "America/New_York")!),
      calendarTitle: "Invented Shared"
    )
  }
  var events: [CalendarObservedEvent] = []
  if arguments.contains("-BrightLightsCalendarBookingUITest") {
    events.append(event("Invented Calendar Booking", day: 0, hour: 18))
    events.append(event("Invented Calendar Errand", day: 2, hour: 10))
  }
  if arguments.contains("-BrightLightsBusyDayUITest") {
    events.append(event("Invented Lunch Counter", day: 1, hour: 12))
  }
  if arguments.contains("-BrightLightsMarkBookedUITest") {
    events.append(event("An Invented Night", day: 0, hour: 19, location: "Fictional Navigation Test Source"))
  }
  if arguments.contains("-BrightLightsReservationUITest") {
    events.append(event("Dinner at Invented Reservation Room", day: 1, hour: 19))
    events.append(event("Dinner at Invented Saved Table", day: 2, hour: 19))
  }
  if arguments.contains("-BrightLightsTripPlanUITest") {
    events.append(event("Invented Dentist", day: 1, hour: 9))
  }
  if arguments.contains("-BrightLightsMyNewYorkUITest") {
    events.append(event("Invented My New York Event", day: 1, hour: 11))
  }
  if arguments.contains("-BrightLightsWeeksBetweenUITest") {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let first = calendar.startOfDay(for: uiTestStayTime(day: -7, hour: 0))
    let lastExclusive = calendar.date(byAdding: .day, value: 4, to: first)!
    let startParts = calendar.dateComponents([.year, .month, .day], from: first)
    let endParts = calendar.dateComponents([.year, .month, .day], from: lastExclusive)
    events.append(CalendarObservedEvent(
      id: "\(uiTestCalendarToken)-Invented Away Trip", title: "Invented Away Trip",
      temporal: .allDay(
        start: CalendarCivilDate(year: startParts.year!, month: startParts.month!, day: startParts.day!)!,
        endExclusive: CalendarCivilDate(year: endParts.year!, month: endParts.month!, day: endParts.day!)!
      ), calendarTitle: "Invented Shared"
    ))
  }
  return events
}

// UI-test fixture only: rows for the device-gate steps a test can prove.
private func seedDeviceGateUITestData(householdID: UUID, in db: Database) throws {
  let arguments = ProcessInfo.processInfo.arguments
  let now = Date.now
  func id(_ value: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", value))! }
  func listing(
    _ value: Int, _ title: String, startsAt: Date, closesAt: Date? = nil, onSaleAt: Date? = nil,
    performers: String = "[]", reaction: ReactionKind? = .kept, status: ListingStatus = .listed
  ) throws {
    let listing = Listing(id: id(value), sourceID: id(94), stableKey: "invented-\(value)", title: title,
      performers: performers, onSaleAt: onSaleAt, startsAt: startsAt, closesAt: closesAt, status: status,
      rung: .adapter, capturedBy: .browser, firstSeenAt: now, updatedAt: now)
    try Listing.upsert { Listing.Draft(listing) }.execute(db)
    if let reaction {
      let row = Reaction(id: id(value), listingID: id(value), kind: reaction, updatedAt: now)
      try Reaction.upsert { Reaction.Draft(row) }.execute(db)
    }
  }
  func place(_ value: Int, _ name: String, latitude: Double, longitude: Double = -73.94, pinnedOn day: Int? = nil, meal: Meal? = nil) throws {
    let place = Place(id: id(value), householdID: householdID, name: name, latitude: latitude,
      longitude: longitude, kind: .food, createdAt: now, updatedAt: now)
    try Place.upsert { Place.Draft(place) }.execute(db)
    guard let day else { return }
    let item = StayPlanItem(id: StayPlanItem.id(stayID: id(701), placeID: place.id), stayID: id(701),
      placeID: place.id, day: uiTestStayTime(day: day, hour: 0), meal: meal, createdAt: now, updatedAt: now)
    try StayPlanItem.upsert { StayPlanItem.Draft(item) }.execute(db)
  }

  if arguments.contains("-BrightLightsTripMapFrameUITest") {
    try place(725, "Invented West Cafe", latitude: 40.72, longitude: -73.95, pinnedOn: 0)
    try place(726, "Invented East Cafe", latitude: 40.72, longitude: -73.93, pinnedOn: 1)
  }
  if arguments.contains("-BrightLightsReservationUITest") {
    try place(710, "Invented Reservation Room", latitude: 40.745, pinnedOn: 1, meal: .dinner)
    try place(711, "Invented Saved Table", latitude: 40.75)
  }
  if arguments.contains("-BrightLightsCancelledBookingUITest") {
    try listing(742, "Invented Cancelled Show", startsAt: uiTestStayTime(day: 1, hour: 20), reaction: .booked, status: .cancelled)
  }
  if arguments.contains("-BrightLightsTripPlanUITest") {
    try listing(720, "Invented Booked Show", startsAt: uiTestStayTime(day: 1, hour: 20), reaction: .booked)
    try listing(721, "Invented Long Run", startsAt: uiTestStayTime(day: -2, hour: 12),
      closesAt: uiTestStayTime(day: 30, hour: 12))
    try listing(722, "Invented Day Option", startsAt: uiTestStayTime(day: 1, hour: 21))
    try listing(723, "Invented On Sale Show", startsAt: now.addingTimeInterval(45 * 86_400),
      onSaleAt: now.addingTimeInterval(3 * 86_400))
    try place(724, "Invented Last Night Bar", latitude: 40.74, pinnedOn: 5)
  }
  if arguments.contains("-BrightLightsTableTryUITest") {
    // Booking 30 days ahead of a stay 10 days out: every night is already open.
    let window = PlaceBookingWindow(rule: .daysAhead(30, releaseTime: nil), timeZoneID: "America/New_York",
      source: .hand, foundAt: now)
    let table = Place(id: id(760), householdID: householdID, name: "Invented Table House", latitude: 40.735,
      longitude: -73.945, kind: .food, meals: Meals([.dinner]), createdAt: now, updatedAt: now,
      facts: PlaceFacts(bookingWindow: window) ?? .empty, triesForTableSince: now)
    try Place.upsert { Place.Draft(table) }.execute(db)
  }
  if arguments.contains("-BrightLightsOpenBookingUITest") {
    // Booking 30 days ahead of a day 11 days out is already open.
    let link = "https://example.invalid/book"
    let window = PlaceBookingWindow(rule: .daysAhead(30, releaseTime: nil), timeZoneID: "America/New_York",
      source: .hand, foundAt: now)
    let dossier = PlaceDossier(sources: .init(bookingURL: PlaceSource(url: link, quote: "Invented", at: now)))
    let bar = Place(id: id(770), householdID: householdID, name: "Invented Booking Bar", latitude: 40.73,
      longitude: -73.945, kind: .food, meals: Meals([.dinner]), createdAt: now, updatedAt: now,
      facts: PlaceFacts(bookingWindow: window, bookingURL: link, dossier: dossier) ?? .empty)
    try Place.upsert { Place.Draft(bar) }.execute(db)
    let item = StayPlanItem(id: StayPlanItem.id(stayID: id(701), placeID: bar.id), stayID: id(701),
      placeID: bar.id, day: uiTestStayTime(day: 1, hour: 0), meal: .dinner, createdAt: now, updatedAt: now)
    try StayPlanItem.upsert { StayPlanItem.Draft(item) }.execute(db)
  }
  if arguments.contains("-BrightLightsTripPaddingUITest") {
    for value in 750..<760 {
      try listing(value, "Invented Filler Show \(value)", startsAt: uiTestStayTime(day: 1, hour: 22))
    }
  }
  if arguments.contains("-BrightLightsFarListingUITest") {
    try listing(730, "Invented Far Show", startsAt: now.addingTimeInterval(30 * 86_400))
  }
  if arguments.contains("-BrightLightsArtistPlaysUITest") {
    try listing(740, "Invented Harbor Show", startsAt: now.addingTimeInterval(2 * 86_400),
      performers: "[\"Invented Harbor Lights\"]", reaction: nil)
    let play = ArtistPlay(id: id(741), householdID: householdID, artistKey: "invented harbor lights",
      name: "Invented Harbor Lights", plays: 42, selectionsYear: nil, replayYear: nil, updatedAt: now)
    try ArtistPlay.upsert { ArtistPlay.Draft(play) }.execute(db)
  }
}

private func seedNavigationUITestData(householdID: UUID, includeCrashList: Bool, in db: Database) throws {
  let now = Date.now
  if ProcessInfo.processInfo.arguments.contains("-BrightLightsNextStayUITest") {
    let stayID = UUID(uuidString: "00000000-0000-4000-8000-000000000701")!
    if try Stay.fetchCount(db) == 0 || Stay.find(stayID).fetchOne(db) != nil {
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = TimeZone(identifier: "America/New_York")!
      let seedDate = ProcessInfo.processInfo.environment["BRIGHT_LIGHTS_STAY_SEED_DATE"]
        .flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) ?? now
      let arrival = calendar.date(byAdding: .day, value: 10, to: calendar.startOfDay(for: seedDate))!
      let departure = calendar.date(byAdding: .day, value: 5, to: arrival)!
      let stay = Stay(id: stayID, householdID: householdID, arrivesOn: arrival, departure: .booked(departure))
      try Stay.upsert { Stay.Draft(stay) }.execute(db)
      if !ProcessInfo.processInfo.arguments.contains("-BrightLightsTripMapFrameUITest") {
        let placeID = UUID(uuidString: "00000000-0000-4000-8000-000000000702")!
        let place = Place(id: placeID, householdID: householdID, name: "Fictional Trip Cafe",
          latitude: 40.73, longitude: -73.95, createdAt: now, updatedAt: now)
        try Place.upsert { Place.Draft(place) }.execute(db)
        let day = calendar.date(byAdding: .day, value: 1, to: arrival)!
        let item = StayPlanItem(id: StayPlanItem.id(stayID: stayID, placeID: placeID),
          stayID: stayID, placeID: placeID, day: day, createdAt: now, updatedAt: now)
        try StayPlanItem.upsert { StayPlanItem.Draft(item) }.execute(db)
      }
    }
  }
  let sourceID = UUID(uuidString: "00000000-0000-4000-8000-000000000094")!
  let source = Source(
    id: sourceID, householdID: householdID, registryID: "fictional-navigation-ui-test",
    name: "Fictional Navigation Test Source", type: "performance", priority: "core", area: "Example",
    mode: .manual, method: "fixture", listingURL: "https://example.com/events", registeredHosts: "[]",
    cadence: "monthly", createdAt: now
  )
  try Source.upsert { Source.Draft(source) }.execute(db)
  if ProcessInfo.processInfo.arguments.contains("-BrightLightsOutsideVisitUITest") {
    let id = UUID(uuidString: "00000000-0000-4000-8000-000000000704")!
    let listing = Listing(id: id, sourceID: sourceID, stableKey: "outside-visit-show",
      title: "Invented Outside Visit Show", startsAt: uiTestStayTime(day: -7, hour: 20),
      rung: .adapter, capturedBy: .browser, firstSeenAt: now, updatedAt: now)
    try Listing.upsert { Listing.Draft(listing) }.execute(db)
    let reaction = Reaction(id: id, listingID: id, kind: .kept, updatedAt: now)
    try Reaction.upsert { Reaction.Draft(reaction) }.execute(db)
  }
  if ProcessInfo.processInfo.arguments.contains("-BrightLightsNextStayUITest") {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let seedDate = ProcessInfo.processInfo.environment["BRIGHT_LIGHTS_STAY_SEED_DATE"]
      .flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) ?? now
    let day = calendar.date(byAdding: .day, value: 10, to: calendar.startOfDay(for: seedDate))!
    let optionID = UUID(uuidString: "00000000-0000-4000-8000-000000000703")!
    let option = Listing(id: optionID, sourceID: sourceID, stableKey: "fictional-stay-option",
      title: "Fictional Stay Option", startsAt: day.addingTimeInterval(19 * 3600),
      rung: .adapter, capturedBy: .browser, firstSeenAt: now, updatedAt: now)
    try Listing.upsert { Listing.Draft(option) }.execute(db)
    if ProcessInfo.processInfo.arguments.contains("-BrightLightsRunNightUITest") {
      let id = UUID(uuidString: "00000000-0000-4000-8000-000000000705")!
      let run = Listing(id: id, sourceID: sourceID, stableKey: "fictional-run",
        title: "Fictional Run", startsAt: day, closesAt: calendar.date(byAdding: .day, value: 3, to: day),
        rung: .model, capturedBy: .browser)
      try Listing.upsert { Listing.Draft(run) }.execute(db)
      try Reaction.upsert { Reaction.Draft(Reaction(id: id, listingID: id, kind: .kept)) }.execute(db)
    }
    if ProcessInfo.processInfo.arguments.contains("-BrightLightsUntimedShowUITest") {
      let id = UUID(uuidString: "00000000-0000-4000-8000-000000000704")!
      let show = Listing(id: id, sourceID: sourceID, stableKey: "fictional-untimed",
        title: "Invented Untimed Show", startsAt: day, rung: .model, capturedBy: .browser)
      try Listing.upsert { Listing.Draft(show) }.execute(db)
      let booking = Reaction(id: id, listingID: id, kind: .booked, updatedAt: now)
      try Reaction.upsert { Reaction.Draft(booking) }.execute(db)
    }
    let reaction = Reaction(id: optionID, listingID: optionID, kind: .kept, updatedAt: now)
    try Reaction.upsert { Reaction.Draft(reaction) }.execute(db)
  }
  let listingID = UUID(uuidString: "00000000-0000-4000-8000-000000000095")!
  let listing = Listing(
    id: listingID, sourceID: sourceID, stableKey: "fictional-navigation-ui-test",
    title: "Fictional Navigation Test Listing", startsAt: now.addingTimeInterval(86_400),
    rung: .adapter, capturedBy: .browser, firstSeenAt: now, updatedAt: now
  )
  try Listing.upsert { Listing.Draft(listing) }.execute(db)
  for reaction in try Reaction.where({ $0.listingID.eq(listingID) }).fetchAll(db) {
    try Reaction.find(reaction.id).delete().execute(db)
  }
  let tasteRecordID = TasteRecord.id(
    householdID: householdID, sourceRegistryID: source.registryID, stableKey: listing.stableKey
  )
  if try TasteRecord.find(tasteRecordID).fetchOne(db) != nil {
    try TasteRecord.find(tasteRecordID).delete().execute(db)
  }
  let place = Place(
    id: UUID(uuidString: "00000000-0000-4000-8000-000000000097")!, householdID: householdID,
    name: "Fictional Map Test Place", latitude: 40.72, longitude: -73.96,
    mapItemIdentifier: "fictional-map-ui-test", kind: .food, createdAt: now, updatedAt: now
  )
  try Place.upsert { Place.Draft(place) }.execute(db)
  if let neighborhoodFacet = try PlaceFacet.fetchAll(db).first(where: {
    $0.householdID == householdID && $0.seedKey == .neighborhood
  }) {
    let label = PlaceLabel(id: UUID(uuidString: "00000000-0000-4000-8000-000000000103")!,
      householdID: householdID, facetID: neighborhoodFacet.id, name: "Greenpoint", createdAt: now, updatedAt: now)
    try PlaceLabel.upsert { PlaceLabel.Draft(label) }.execute(db)
    let assignment = PlaceLabelAssignment(id: PlaceLabelAssignment.id(placeID: place.id, labelID: label.id),
      placeID: place.id, labelID: label.id, createdAt: now)
    try PlaceLabelAssignment.upsert { PlaceLabelAssignment.Draft(assignment) }.execute(db)
  }
  // A second invented place outside the fixture neighborhood, so the Neighborhood filter has something to hide.
  let otherPlace = Place(
    id: UUID(uuidString: "00000000-0000-4000-8000-000000000105")!, householdID: householdID,
    name: "Fictional Other Test Place", latitude: 40.73, longitude: -73.95,
    mapItemIdentifier: "fictional-other-ui-test", kind: .food, createdAt: now, updatedAt: now
  )
  try Place.upsert { Place.Draft(otherPlace) }.execute(db)
  if ProcessInfo.processInfo.arguments.contains("-BrightLightsFarNeighborhoodUITest"),
    let neighborhoodFacet = try PlaceFacet.fetchAll(db).first(where: {
      $0.householdID == householdID && $0.seedKey == .neighborhood
    }) {
    // A neighborhood whose only place is far outside the map's first view.
    let farPlace = Place(
      id: UUID(uuidString: "00000000-0000-4000-8000-000000000106")!, householdID: householdID,
      name: "Fictional Far Test Place", latitude: 41.6, longitude: -73.9,
      mapItemIdentifier: "fictional-far-ui-test", kind: .food, createdAt: now, updatedAt: now
    )
    try Place.upsert { Place.Draft(farPlace) }.execute(db)
    let farLabel = PlaceLabel(id: UUID(uuidString: "00000000-0000-4000-8000-000000000107")!,
      householdID: householdID, facetID: neighborhoodFacet.id, name: "Faraway Hills", createdAt: now, updatedAt: now)
    try PlaceLabel.upsert { PlaceLabel.Draft(farLabel) }.execute(db)
    let farAssignment = PlaceLabelAssignment(id: PlaceLabelAssignment.id(placeID: farPlace.id, labelID: farLabel.id),
      placeID: farPlace.id, labelID: farLabel.id, createdAt: now)
    try PlaceLabelAssignment.upsert { PlaceLabelAssignment.Draft(farAssignment) }.execute(db)
  }
  let listID = UUID(uuidString: "00000000-0000-4000-8000-000000000096")!
  let list = PlaceList(
    id: listID, householdID: householdID, title: "Fictional Navigation Test List",
    shortName: "Alpha", pageURL: "https://example.com/list", importedAt: now, createdAt: now, updatedAt: now
  )
  try PlaceList.upsert { PlaceList.Draft(list) }.execute(db)
  // The long blurb lets UI tests verify that dossier actions remain above list text.
  let entry = PlaceListEntry(
    id: PlaceListEntry.id(listID: listID, placeID: place.id), listID: listID, placeID: place.id,
    rank: 1, nameAsListed: place.name,
    blurb: String(repeating: "A fictional tasting note for a long dossier. ", count: 24),
    firstSeenOn: now, createdAt: now, updatedAt: now
  )
  try PlaceListEntry.upsert { PlaceListEntry.Draft(entry) }.execute(db)
  var extraLists = [
    ("00000000-0000-4000-8000-000000000098", "Fictional Navigation Test List B"),
    ("00000000-0000-4000-8000-000000000099", "Fictional Navigation Test List C"),
  ]
  if includeCrashList {
    extraLists.append(("00000000-0000-4000-8000-000000000102", "Fictional Navigation Test List D"))
  }
  for (id, title) in extraLists {
    let shortName = title.hasSuffix(" B") ? "Beta" : title.hasSuffix(" C") ? "Gamma" : "Delta"
    let extraList = PlaceList(
      id: UUID(uuidString: id)!, householdID: householdID, title: title,
      shortName: shortName, pageURL: "https://example.com/\(id)", importedAt: now, createdAt: now, updatedAt: now
    )
    try PlaceList.upsert { PlaceList.Draft(extraList) }.execute(db)
  }
  let settingsSource = Source(
    id: UUID(uuidString: "00000000-0000-4000-8000-000000000104")!, householdID: householdID,
    registryID: "fictional-settings-ui-test", name: "Fictional Settings Test Source", type: "performance",
    priority: "core", area: "Example", mode: .manual, method: "fixture",
    listingURL: "https://example.com/source-settings", registeredHosts: "[\"example.com\"]", cadence: "monthly",
    capturePages: CapturePage.encode([
      CapturePage(title: "Fictional Recommended Page", url: "https://example.com/recommended"),
      CapturePage(title: "Fictional Popular Page", url: "https://example.com/popular"),
      CapturePage(title: "Fictional Upcoming Page", url: "https://example.com/upcoming"),
    ]), createdAt: now
  )
  try Source.upsert { Source.Draft(settingsSource) }.execute(db)
  let emptyQuery = try PlaceQuery().encode()
  for (id, title, position) in [
    ("00000000-0000-4000-8000-000000000100", "Fictional Navigation Test Lens A", 0),
    ("00000000-0000-4000-8000-000000000101", "Fictional Navigation Test Lens B", 1),
  ] {
    let lens = PlaceLens(
      id: UUID(uuidString: id)!, householdID: householdID, name: title,
      baseQuery: emptyQuery, position: position, createdAt: now, updatedAt: now
    )
    try PlaceLens.upsert { PlaceLens.Draft(lens) }.execute(db)
  }
}
#endif

#if os(iOS)
@MainActor
final class BrightLightsIOSDelegate: NSObject, UIApplicationDelegate {
  private var databaseSuspensionController: DatabaseSuspensionController?

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    databaseSuspensionController = DatabaseSuspensionController(
      application: application,
      startSync: { await startSyncIfEnabled() }
    )
    return true
  }

  func application(
    _ application: UIApplication,
    configurationForConnecting connectingSceneSession: UISceneSession,
    options: UIScene.ConnectionOptions
  ) -> UISceneConfiguration {
    let configuration = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    configuration.delegateClass = BrightLightsSceneDelegate.self
    return configuration
  }
}

final class BrightLightsSceneDelegate: UIResponder, UIWindowSceneDelegate {
  @Dependency(\.defaultSyncEngine) private var syncEngine
  @Dependency(\.defaultDatabase) private var database

  func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
    accept(metadata)
  }

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
    if let metadata = options.cloudKitShareMetadata { accept(metadata) }
  }

  private func accept(_ metadata: CKShare.Metadata) {
    Task {
      do {
        try await syncEngine.acceptShare(metadata: metadata)
        try await syncEngine.syncChanges()
        let recordName = try? await CKContainer(identifier: "iCloud.com.jonphillips.BrightLights").userRecordID().recordName
        try await reconcileHouseholdAndSync(recordName: recordName, database: database, engine: syncEngine)
      } catch {
        Logger(subsystem: "com.jonphillips.BrightLights", category: "Sharing")
          .error("CloudKit share acceptance failed: \(error.localizedDescription, privacy: .public)")
      }
    }
  }
}
#endif
