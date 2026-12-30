import BrightLightsMCPServer
import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import MCPServerKit
import MapPlacesKit
import OpeningHoursKit
import SQLiteData
import Testing

private actor S4CallLog {
  private(set) var placeSearches: [String] = []
  private(set) var pointSearches: [String] = []
  private(set) var walkingTargets: [(Double, Double)] = []
  func recordPlaceSearch(_ query: String) { placeSearches.append(query) }
  func recordPointSearch(_ query: String) { pointSearches.append(query) }
  func recordWalk(_ latitude: Double, _ longitude: Double) { walkingTargets.append((latitude, longitude)) }
}

@Suite struct BrightLightsMCPTests {
  @Test func findPlacesReportsPositionsInTheWholeTally() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let queue = try DatabaseQueue(path: directory.appendingPathComponent("bright-lights.sqlite").path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(queue)
    let householdID = UUID()
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let places = ["Invented Alpha", "Invented Beta", "Invented Solo"].map {
      Place(id: UUID(), householdID: householdID, name: $0, latitude: 40.7, longitude: -73.9, createdAt: now, updatedAt: now)
    }
    let lists = ["First", "Second"].map {
      PlaceList(id: UUID(), householdID: householdID, title: $0, pageURL: "https://example.test/\($0)",
        importedAt: now, createdAt: now, updatedAt: now)
    }
    try await queue.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented", createdAt: now)) }.execute(db)
      try Place.insert { places.map(Place.Draft.init) }.execute(db)
      try PlaceList.insert { lists.map(PlaceList.Draft.init) }.execute(db)
      for (listIndex, list) in lists.enumerated() {
        for (placeIndex, place) in places.enumerated() where listIndex == 0 || placeIndex < 2 {
          let entry = PlaceListEntry(id: PlaceListEntry.id(listID: list.id, placeID: place.id), listID: list.id,
            placeID: place.id, rank: placeIndex + 1, nameAsListed: place.name, firstSeenOn: now, createdAt: now, updatedAt: now)
          try PlaceListEntry.insert { PlaceListEntry.Draft(entry) }.execute(db)
        }
      }
    }
    let snapshot = directory.appendingPathComponent("chat-snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: queue, to: snapshot)
    let server = BrightLightsMCPServer.make(databaseURL: snapshot)
    func result(_ name: String) async throws -> [String: Any] {
      let output = try await call("find_places", arguments: ["name": name], on: server)
      let object = try #require(try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
      let rows = try #require(object["places"] as? [[String: Any]])
      return try #require(rows.first)
    }
    let alpha = try await result("Invented Alpha")
    let beta = try await result("Invented Beta")
    let solo = try await result("Invented Solo")
    #expect(alpha["several_lists"] as? Int == 1)
    #expect(beta["several_lists"] as? Int == 2)
    #expect(solo["several_lists"] == nil || solo["several_lists"] is NSNull)
  }

  @Test func findPlacesOnSeveralListsKeepsTallyOrderAheadOfTheCap() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let queue = try DatabaseQueue(path: directory.appendingPathComponent("bright-lights.sqlite").path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(queue)
    let householdID = UUID()
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    func place(_ name: String, standing: PlaceStanding = .toTry(.normal)) -> Place {
      Place(id: UUID(), householdID: householdID, name: name, latitude: 40.7, longitude: -73.9,
        standing: standing, createdAt: now, updatedAt: now)
    }
    // The top place files last by name and is on three lists; the rest are on two.
    let top = place("Invented Zulu")
    let tried = place("Invented Tried", standing: .tried(nil))
    let others = (1...39).map { place("Invented Place \($0)") }
    let solo = place("Invented Alone")
    let places = [top, tried, solo] + others
    let lists = ["First", "Second", "Third"].map {
      PlaceList(id: UUID(), householdID: householdID, title: $0, pageURL: "https://example.test/\($0)",
        importedAt: now, createdAt: now, updatedAt: now)
    }
    let memberships = [(lists[0], places), (lists[1], [top, tried] + others), (lists[2], [top])]
    try await queue.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented", createdAt: now)) }.execute(db)
      try Place.insert { places.map(Place.Draft.init) }.execute(db)
      try PlaceList.insert { lists.map(PlaceList.Draft.init) }.execute(db)
      for (list, members) in memberships {
        for member in members {
          let entry = PlaceListEntry(id: PlaceListEntry.id(listID: list.id, placeID: member.id), listID: list.id,
            placeID: member.id, rank: nil, nameAsListed: member.name, firstSeenOn: now, createdAt: now, updatedAt: now)
          try PlaceListEntry.insert { PlaceListEntry.Draft(entry) }.execute(db)
        }
      }
    }
    let snapshot = directory.appendingPathComponent("chat-snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: queue, to: snapshot)
    let server = BrightLightsMCPServer.make(databaseURL: snapshot)
    func names(_ arguments: [String: Any]) async throws -> (names: [String], total: Int) {
      let output = try await call("find_places", arguments: arguments, on: server)
      let object = try #require(try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
      let rows = try #require(object["places"] as? [[String: Any]])
      return (rows.compactMap { $0["name"] as? String }, try #require(object["total"] as? Int))
    }

    // 41 places are on several lists; the one on a single list isn't among them.
    let all = try await names(["several_lists": true])
    #expect(all.total == 41)
    #expect(all.names.count == 40)
    #expect(all.names.first == "Invented Zulu")
    #expect(!all.names.contains("Invented Alone"))
    let notYet = try await names(["several_lists": true, "not_yet": true])
    #expect(notYet.total == 40)
    #expect(notYet.names.first == "Invented Zulu")
    #expect(!notYet.names.contains("Invented Tried"))
    let unfiltered = try await names([:])
    #expect(unfiltered.total == 42)
    #expect(unfiltered.names.first == "Invented Alone")
  }

  @Test func readToolsUseInventedDataAndExposeNoIDs() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("bright-lights.sqlite")
    let queue = try DatabaseQueue(path: url.path)
    let migrator = BrightLightsDatabaseMigrations.makeMigrator()
    try migrator.migrate(queue)

    let householdID = UUID()
    let placeID = UUID()
    let facetID = UUID()
    let labelID = UUID()
    let listID = UUID()
    let duplicateListID = UUID()
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    try await queue.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented Household", createdAt: date)) }.execute(db)
      try Household.setApartment(.init(address: "12 Imaginary Lane", latitude: 40.72, longitude: -73.96),
        householdID: householdID, in: db)
      try PlaceFacet.insert { PlaceFacet.Draft(PlaceFacet(id: facetID, householdID: householdID,
        name: "Cuisine", seedKey: .cuisine, position: 1, createdAt: date, updatedAt: date)) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(PlaceLabel(id: labelID, householdID: householdID,
        facetID: facetID, name: "Sichuan", createdAt: date, updatedAt: date)) }.execute(db)
      try Place.insert { Place.Draft(Place(id: placeID, householdID: householdID, name: "Invented Noodle House",
        latitude: 40.7, longitude: -73.9, address: "123 Example Street", kind: .food,
        meals: Meals([.lunch, .dinner]), standing: .toTry(.someday), createdAt: date, updatedAt: date,
        hours: PlaceHours(hours: WeeklyHours(days: [
          .closed, .open([ServicePeriod(meal: .lunch)]), .unknown, .unknown, .unknown, .unknown, .unknown
        ]), source: .website, sourceURL: "https://example.test/hours", asPrinted: "Tue lunch", readAt: date))) }.execute(db)
      try PlaceLabelAssignment.insert { PlaceLabelAssignment.Draft(PlaceLabelAssignment(
        id: PlaceLabelAssignment.id(placeID: placeID, labelID: labelID), placeID: placeID, labelID: labelID, createdAt: date
      )) }.execute(db)
      try PlaceList.insert { PlaceList.Draft(PlaceList(id: listID, householdID: householdID,
        title: "Invented Neighborhood Guide", publisher: "Example Press", pageURL: "https://example.test/guide",
        importedAt: date, createdAt: date, updatedAt: date))
        PlaceList.Draft(PlaceList(id: duplicateListID, householdID: householdID,
          title: "Duplicate Guide", publisher: "Example Press", pageURL: "https://EXAMPLE.test/guide/?utm_source=test",
          importedAt: date.addingTimeInterval(10), createdAt: date.addingTimeInterval(10), updatedAt: date)) }.execute(db)
      try PlaceListEntry.insert { PlaceListEntry.Draft(PlaceListEntry(id: PlaceListEntry.id(listID: listID, placeID: placeID),
        listID: listID, placeID: placeID, rank: 2, nameAsListed: "Invented Noodle House",
        firstSeenOn: date, createdAt: date, updatedAt: date))
        PlaceListEntry.Draft(PlaceListEntry(id: UUID(), listID: duplicateListID, placeID: placeID, rank: 2,
          nameAsListed: "Invented Noodle House", firstSeenOn: date, createdAt: date, updatedAt: date)) }.execute(db)
      for index in 1...40 {
        let other = Place(id: UUID(), householdID: householdID, name: "Invented Place \(index)",
          latitude: 40.7, longitude: -73.9, kind: .other, standing: .toTry(.normal), createdAt: date, updatedAt: date)
        try Place.insert { Place.Draft(other) }.execute(db)
      }
      var endedFacts = PlaceFacts.empty
      endedFacts.refreshedAt = .distantFuture
      let ended = Place(id: UUID(), householdID: householdID, name: "Invented Ended Event",
        latitude: 40.7, longitude: -73.9, kind: .activity, standing: .toTry(.normal),
        when: .once(from: date.addingTimeInterval(-3 * 24 * 60 * 60), to: date.addingTimeInterval(-24 * 60 * 60)),
        createdAt: date, updatedAt: date, facts: endedFacts)
      try Place.insert { Place.Draft(ended) }.execute(db)
      let notForUs = Place(id: UUID(), householdID: householdID, name: "Invented Not For Us",
        latitude: 40.7, longitude: -73.9, kind: .other, standing: .notForUs, createdAt: date, updatedAt: date)
      try Place.insert { Place.Draft(notForUs) }.execute(db)
    }

    let snapshotURL = directory.appendingPathComponent("chat-snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: queue, to: snapshotURL)
    let server = BrightLightsMCPServer.make(databaseURL: snapshotURL)
    let placeSearch = MapPlaceSearchClient(search: { _, _ in [] }, complete: { _, _ in [] }, resolve: { _ in nil })
    let walkingServer = BrightLightsMCPServer.make(databaseURL: snapshotURL, now: { date }, placeSearch: placeSearch,
      walkingTimes: WalkingTimeClient { _, _, _, _ in 4 })
    let walking = try await call("find_places", arguments: ["name": "noodle", "near": "Invented Noodle House"], on: walkingServer)
    #expect(walking.contains("\"walk_minutes\":4"))
    #expect(walking.contains("\"as\":\"place\""))
    let before = try FileManager.default.attributesOfItem(atPath: snapshotURL.path)
    let vocabulary = try await call("get_vocabulary", arguments: [:], on: server)
    #expect(vocabulary.contains("Cuisine"))
    #expect(vocabulary.contains("Sichuan"))
    #expect(!vocabulary.contains(householdID.uuidString))
    #expect(!vocabulary.contains(placeID.uuidString))

    let places = try await call("find_places", arguments: ["name": "noodle", "labels": [["facet": "cuisine", "label": "Sichuán"]]], on: server)
    #expect(!places.contains("12 Imaginary Lane"))
    #expect(places.contains("Invented Noodle House"))
    #expect(places.contains("to try · someday"))
    #expect(!places.contains(placeID.uuidString))

    let byName = try await call("find_places", arguments: ["name": "NOODLE"], on: server)
    #expect(byName.contains("Invented Noodle House"))
    #expect(!byName.contains("Invented Ended Event"))
    let byStanding = try await call("find_places", arguments: ["standing": "to_try", "not_yet": true], on: server)
    #expect(byStanding.contains("Invented Noodle House"))
    #expect(byStanding.contains("\"total\":41"))
    #expect(byStanding.contains("first 40 of 41"))
    #expect(!byStanding.contains("Invented Ended Event"))
    #expect(!byStanding.contains("Invented Not For Us"))
    let defaultStanding = try await call("find_places", arguments: [:], on: server)
    #expect(!defaultStanding.contains("Invented Not For Us"))
    let notForUs = try await call("find_places", arguments: ["standing": "not_for_us"], on: server)
    #expect(notForUs.contains("Invented Not For Us"))
    let byKindAndMeal = try await call("find_places", arguments: ["kind": "food", "meal": "dinner"], on: server)
    #expect(byKindAndMeal.contains("Invented Noodle House"))
    #expect(byKindAndMeal.contains("\"day\":\"Monday\",\"display\":\"Closed\""))
    #expect(byKindAndMeal.contains("\"hours_source\":\"website\""))
    #expect(byKindAndMeal.contains("\"hours_source_url\":\"https://example.test/hours\""))
    #expect(byKindAndMeal.contains("\"hours_date\":\"2023-11-14\""))
    let closedMonday = try await call("find_places", arguments: ["kind": "food", "meal": "dinner", "open_on": "monday"], on: server)
    #expect(!closedMonday.contains("Invented Noodle House"))
    let openTuesday = try await call("find_places", arguments: ["kind": "food", "meal": "dinner", "open_on": "tuesday"], on: server)
    #expect(!openTuesday.contains("Invented Noodle House"))
    let lunchTuesday = try await call("find_places", arguments: ["kind": "food", "meal": "lunch", "open_on": "tuesday"], on: server)
    #expect(lunchTuesday.contains("Invented Noodle House"))

    let due = try await call("places_to_refresh", arguments: ["limit": 1], on: server)
    #expect(due.contains("Invented Noodle House"))
    #expect(due.contains("ref"))

    let (unknown, isError) = try await callResult("find_places", arguments: ["labels": [["facet": "Cuisine", "label": "Szechuan"]]], on: server)
    #expect(unknown.contains("Closest match: Sichuan"))
    #expect(isError)

    let lists = try await call("list_lists", arguments: [:], on: server)
    #expect(lists.contains("Invented Neighborhood Guide"))
    #expect(lists.contains("\"been\":0"))
    #expect(lists.contains("\"of\":1"))
    #expect(lists.components(separatedBy: "\"title\":").count - 1 == 1)
    #expect(!lists.contains(listID.uuidString))
    let listMembership = try await call("find_places", arguments: ["list": "Invented Neighborhood Guide"], on: server)
    #expect(listMembership.components(separatedBy: "\"list\":\"Invented Neighborhood Guide\"").count - 1 == 1)
    let noStay = try await call("get_stay", arguments: [:], on: server)
    #expect(!noStay.contains("12 Imaginary Lane"))
    #expect(noStay.contains("\"stay\":null"))
    let noListings = try await call("find_listings", arguments: [:], on: server)
    #expect(noListings.contains("\"total\":0"))
    let attributes = try FileManager.default.attributesOfItem(atPath: snapshotURL.path)
    #expect(attributes[.size] as? NSNumber == before[.size] as? NSNumber)
    #expect(attributes[.modificationDate] as? Date == before[.modificationDate] as? Date)
  }

  @Test func serverDeclaresOnlyReadToolsAndInstructionsNameThem() {
    let server = BrightLightsMCPServer.make(databaseURL: URL(fileURLWithPath: "/unused"))
    #expect(Set(server.tools.map(\.name)) == Set(["get_vocabulary", "find_places", "list_lists", "stage_places", "places_to_refresh", "stage_place_updates", "get_stay", "find_listings"]))
    #expect(MCPServer.instructionsHeadStandsAlone(server.instructions ?? ""))
    #expect(server.instructions?.contains("get_vocabulary") == true)
    #expect(server.instructions?.contains("find_places") == true)
    #expect(server.instructions?.contains("list_lists") == true)
    #expect(server.instructions?.contains("crowd list") == true)
    #expect(server.instructions?.contains("stage_places") == true)
    #expect(server.instructions?.contains("places_to_refresh") == true)
    #expect(server.instructions?.contains("stage_place_updates") == true)
    #expect(server.instructions?.contains("get_stay") == true)
    #expect(server.instructions?.contains("find_listings") == true)
    let head = String((server.instructions ?? "").prefix(512))
    for tool in server.tools { #expect(head.contains(tool.name), "\(tool.name) is past the first 512 characters") }
    #expect(server.instructions?.contains("image_page") == true)
    #expect(server.instructions?.contains("several_lists: true") == true)
    let instructions = server.instructions ?? ""
    let areaInstruction = "Give each place its neighborhood as `area`, such as \"Williamsburg\" or \"East Village\", when the thread or you know it; the app searches Maps with it."
    #expect(instructions.contains(areaInstruction))
    #expect(instructions.range(of: areaInstruction).map { $0.lowerBound.utf16Offset(in: instructions) >= 512 } == true)
  }

  @Test func nearFiltersTheFullSetBeforeTimingAndCapsWalkingRequests() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let databaseURL = directory.appendingPathComponent("store.sqlite")
    let queue = try DatabaseQueue(path: databaseURL.path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(queue)
    let householdID = UUID()
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    try await queue.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented Household", createdAt: date)) }.execute(db)
      for index in 1...44 {
        let place = Place(id: UUID(), householdID: householdID, name: String(format: "Apple Place %02d", index),
          latitude: 40.7 + Double(index) * 0.0001, longitude: -73.9, kind: index <= 29 ? .food : .other, standing: .toTry(.normal),
          createdAt: date, updatedAt: date)
        try Place.insert { Place.Draft(place) }.execute(db)
      }
      let closest = Place(id: UUID(), householdID: householdID, name: "Zest Close", latitude: 40.7, longitude: -73.9,
        kind: .food, standing: .toTry(.normal), createdAt: date, updatedAt: date)
      let far = Place(id: UUID(), householdID: householdID, name: "Invented Far Place", latitude: 40.75, longitude: -73.9,
        kind: .food, standing: .toTry(.normal), createdAt: date, updatedAt: date)
      try Place.insert { Place.Draft(closest); Place.Draft(far) }.execute(db)
    }
    let snapshotURL = directory.appendingPathComponent("snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: queue, to: snapshotURL)
    let log = S4CallLog()
    let search = MapPlaceSearchClient(search: { _, _ in [] },
      searchPointsOfInterest: { _, _ in [] }, complete: { _, _ in [] }, resolve: { _ in nil })
    let server = BrightLightsMCPServer.make(databaseURL: snapshotURL,
      placeSearch: search, walkingTimes: WalkingTimeClient { _, _, latitude, longitude in
        await log.recordWalk(latitude, longitude)
        return latitude == 40.7 && longitude == -73.9 ? 2 : 9
      })
    let output = try await call("find_places", arguments: ["near": "Zest Close", "within": 15], on: server)
    let object = try #require(try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
    let places = try #require(object["places"] as? [[String: Any]])
    #expect(places.count == 25)
    #expect(places.first?["name"] as? String == "Zest Close", "The nearest place sorts ahead even though its name sorts last.")
    #expect(object["total"] as? Int == 25)
    #expect(object["note"] as? String == "Timed the 25 nearest of 45. Narrow the filter to see others.")
    #expect(!output.contains("Invented Far Place"))
    let targets = await log.walkingTargets
    #expect(targets.count == 25)
    #expect(!targets.contains { $0.0 > 40.74 })
    let filtered30 = try await call("find_places", arguments: ["near": "Zest Close", "within": 15, "kind": "food"], on: server)
    #expect(filtered30.contains("Timed the 25 nearest of 30."))
    #expect((await log.walkingTargets).count == 50)
  }

  @Test func sameNamedPlacesKeepTheirOwnWalkingCoordinates() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let databaseURL = directory.appendingPathComponent("store.sqlite")
    let queue = try DatabaseQueue(path: databaseURL.path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(queue)
    let householdID = UUID(), now = Date(timeIntervalSince1970: 1_800_000_000)
    try await queue.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented Household", createdAt: now)) }.execute(db)
      for coordinate in [40.7, 40.7001] {
        let place = Place(id: UUID(), householdID: householdID, name: "Invented Pizza", latitude: coordinate, longitude: -73.9,
          kind: .food, standing: .toTry(.normal), createdAt: now, updatedAt: now)
        try Place.insert { Place.Draft(place) }.execute(db)
      }
    }
    let snapshotURL = directory.appendingPathComponent("snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: queue, to: snapshotURL)
    let search = MapPlaceSearchClient(search: { _, _ in [] }, complete: { _, _ in [] }, resolve: { _ in nil })
    let server = BrightLightsMCPServer.make(databaseURL: snapshotURL, placeSearch: search,
      walkingTimes: WalkingTimeClient { _, _, latitude, _ in latitude == 40.7 ? 4 : 7 })
    let output = try await call("find_places", arguments: ["near": "Invented Pizza"], on: server)
    let object = try #require(try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
    let places = try #require(object["places"] as? [[String: Any]])
    #expect(places.count == 2)
    #expect(places.compactMap { $0["walk_minutes"] as? Int } == [4, 7])
  }

  @Test func nearResolvesSavedPlaceNeighborhoodVenueAndAddressAndReportsSearchErrors() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let databaseURL = directory.appendingPathComponent("store.sqlite")
    let queue = try DatabaseQueue(path: databaseURL.path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(queue)
    let householdID = UUID(), facetID = UUID(), neighborhoodLabelID = UUID()
    let noodle = Place(id: UUID(), householdID: householdID, name: "Invented Noodle Shop", latitude: 40.7, longitude: -73.9,
      kind: .food, standing: .toTry(.normal))
    let cafe = Place(id: UUID(), householdID: householdID, name: "Invented Cafe", latitude: 40.7001, longitude: -73.9,
      kind: .food, standing: .toTry(.normal))
    let venue = Source(id: UUID(), householdID: householdID, registryID: "invented-hall", name: "Invented Hall", type: "venue",
      priority: "core", area: "North Brooklyn", mode: .manual, method: "fixture", listingURL: "https://example.test/hall",
      registeredHosts: "[\"example.test\"]", cadence: "weekly")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    try await queue.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented Household", createdAt: now)) }.execute(db)
      try Place.insert { Place.Draft(noodle); Place.Draft(cafe) }.execute(db)
      try PlaceFacet.insert { PlaceFacet.Draft(PlaceFacet(id: facetID, householdID: householdID, name: "Neighborhood",
        seedKey: .neighborhood, position: 0, createdAt: now, updatedAt: now)) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(PlaceLabel(id: neighborhoodLabelID, householdID: householdID, facetID: facetID,
        name: "Williamsburg", createdAt: now, updatedAt: now)) }.execute(db)
      try Source.insert { Source.Draft(venue) }.execute(db)
    }
    let snapshotURL = directory.appendingPathComponent("snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: queue, to: snapshotURL)
    let log = S4CallLog()
    let hit = MapPlace(id: UUID(), name: "Invented Map Address", latitude: 40.7, longitude: -73.9, address: "42 Invented Street")
    let search = MapPlaceSearchClient(search: { query, _ in
      await log.recordPlaceSearch(query)
      if query == "Failing Search" { throw NSError(domain: "InventedSearch", code: 1) }
      return query == "No Such Invented Address" ? [] : [hit]
    }, searchPointsOfInterest: { query, _ in
      await log.recordPointSearch(query); return [hit]
    }, complete: { _, _ in [] }, resolve: { _ in nil })
    let server = BrightLightsMCPServer.make(databaseURL: snapshotURL, now: { now }, placeSearch: search,
      walkingTimes: WalkingTimeClient { _, _, _, _ in 4 })

    let byExact = try await call("find_places", arguments: ["near": "Invented Noodle Shop"], on: server)
    #expect(byExact.contains("\"as\":\"place\""))
    let byContains = try await call("find_places", arguments: ["near": "Noodle"], on: server)
    #expect(byContains.contains("\"as\":\"place\""))
    let byNeighborhood = try await call("find_places", arguments: ["near": "Williamsburg"], on: server)
    #expect(byNeighborhood.contains("\"as\":\"neighborhood\""))
    #expect(byNeighborhood.contains("\"name\":\"Williamsburg\""))
    let byVenue = try await call("find_places", arguments: ["near": "Invented Hall"], on: server)
    #expect(byVenue.contains("\"as\":\"venue\""))
    let byAddress = try await call("find_places", arguments: ["near": "42 Invented Street"], on: server)
    #expect(byAddress.contains("\"as\":\"address\""))
    let (ambiguous, ambiguousError) = try await callResult("find_places", arguments: ["near": "Invented"], on: server)
    #expect(ambiguousError)
    #expect(ambiguous.contains("Invented Noodle Shop"))
    #expect(ambiguous.contains("Invented Cafe"))
    let (notFound, notFoundError) = try await callResult("find_places", arguments: ["near": "No Such Invented Address"], on: server)
    #expect(notFoundError)
    #expect(notFound.contains("Couldn't place 'No Such Invented Address' in New York"))
    let (mapFailure, mapFailureIsError) = try await callResult("find_places", arguments: ["near": "Failing Search"], on: server)
    #expect(mapFailureIsError)
    #expect(mapFailure.contains("Apple Maps couldn't search New York"))
    #expect(await log.pointSearches == ["Invented Hall North Brooklyn"])
    #expect(await log.placeSearches == ["42 Invented Street", "No Such Invented Address", "Failing Search"])
    let uuid = try Regex("[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}")
    for output in [byExact, byContains, byNeighborhood, byVenue, byAddress] { #expect(output.firstMatch(of: uuid) == nil) }
  }

  @Test func walkingFiltersLongTimesEstimatesMissingTimesAndSortsByTimeThenName() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let databaseURL = directory.appendingPathComponent("store.sqlite")
    let queue = try DatabaseQueue(path: databaseURL.path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(queue)
    let householdID = UUID(), now = Date(timeIntervalSince1970: 1_800_000_000)
    let places = [
      Place(id: UUID(), householdID: householdID, name: "Zest Origin", latitude: 40.7, longitude: -73.9,
        standing: .toTry(.normal), createdAt: now, updatedAt: now),
      Place(id: UUID(), householdID: householdID, name: "Alpha Estimated", latitude: 40.7001, longitude: -73.9,
        standing: .toTry(.normal), createdAt: now, updatedAt: now),
      Place(id: UUID(), householdID: householdID, name: "Beta Measured", latitude: 40.7002, longitude: -73.9,
        standing: .toTry(.normal), createdAt: now, updatedAt: now),
      Place(id: UUID(), householdID: householdID, name: "Gamma Measured", latitude: 40.7003, longitude: -73.9,
        standing: .toTry(.normal), createdAt: now, updatedAt: now),
      Place(id: UUID(), householdID: householdID, name: "Delta Too Long", latitude: 40.7004, longitude: -73.9,
        standing: .toTry(.normal), createdAt: now, updatedAt: now)
    ]
    try await queue.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented Household", createdAt: now)) }.execute(db)
      for place in places { try Place.insert { Place.Draft(place) }.execute(db) }
    }
    let snapshotURL = directory.appendingPathComponent("snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: queue, to: snapshotURL)
    let search = MapPlaceSearchClient(search: { _, _ in [] }, complete: { _, _ in [] }, resolve: { _ in nil })
    let server = BrightLightsMCPServer.make(databaseURL: snapshotURL, placeSearch: search,
      walkingTimes: WalkingTimeClient { _, _, latitude, _ in
        switch latitude {
        case 40.7: 5
        case 40.7001: nil
        case 40.7002, 40.7003: 3
        default: 20
        }
      })
    let output = try await call("find_places", arguments: ["near": "Zest Origin"], on: server)
    let object = try #require(try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
    let results = try #require(object["places"] as? [[String: Any]])
    #expect(results.map { $0["name"] as? String } == ["Alpha Estimated", "Beta Measured", "Gamma Measured", "Zest Origin"])
    #expect(results.compactMap { $0["walk_minutes"] as? Int } == [1, 3, 3, 5])
    #expect(results[0]["walk_estimated"] as? Bool == true)
    #expect(results[1]["walk_estimated"] as? Bool == false)
    #expect(!output.contains("Delta Too Long"))
    #expect(object["total"] as? Int == 4)
    #expect((object["note"] as? String)?.contains("Some walking times are estimates") == true)
    let uuid = try Regex("[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}")
    #expect(output.firstMatch(of: uuid) == nil)
  }

  @Test func stayAndListingToolsProjectTheHouseholdPlanAndVisibilityRules() async throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let newYorkCalendar = calendar
    @Sendable func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
      newYorkCalendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute))!
    }
    let now = date(10, 12)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let databaseURL = directory.appendingPathComponent("store.sqlite")
    let queue = try DatabaseQueue(path: databaseURL.path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(queue)
    let householdID = UUID(), sourceID = UUID(), currentStayID = UUID(), nextStayID = UUID()
    let source = Source(id: sourceID, householdID: householdID, registryID: "invented-venue", name: "Invented Hall",
      type: "venue", priority: "core", area: "North Brooklyn", mode: .manual, method: "fixture",
      listingURL: "https://example.test/hall", registeredHosts: "[\"example.test\"]", cadence: "weekly")
    let pinned = Place(id: UUID(), householdID: householdID, name: "Invented Dinner", latitude: 40.7, longitude: -73.9,
      kind: .food, meals: Meals([.dinner]), standing: .toTry(.normal), createdAt: now, updatedAt: now)
    let undated = Place(id: UUID(), householdID: householdID, name: "Invented Coffee", latitude: 40.71, longitude: -73.9,
      kind: .food, standing: .toTry(.normal), createdAt: now, updatedAt: now)
    let currentStay = Stay(id: currentStayID, householdID: householdID, arrivesOn: date(10), departure: .booked(date(12)))
    let nextStay = Stay(id: nextStayID, householdID: householdID, arrivesOn: date(20), departure: .booked(date(22)))
    let booked = Listing(id: UUID(), sourceID: sourceID, stableKey: "booked-show", title: "Invented Booked Show",
      room: "Main Room", startsAt: date(11, 19, 30), rung: .model, capturedBy: .mac)
    let kept = Listing(id: UUID(), sourceID: sourceID, stableKey: "kept-show", title: "Invented Kept Show",
      onSaleAt: date(11), startsAt: date(12, 20), rung: .model, capturedBy: .mac)
    let untouched = Listing(id: UUID(), sourceID: sourceID, stableKey: "untouched-show", title: "Invented Unreacted Show",
      startsAt: date(12, 21), rung: .model, capturedBy: .mac)
    let passed = Listing(id: UUID(), sourceID: sourceID, stableKey: "passed-show", title: "Invented Passed Show",
      startsAt: date(12, 22), rung: .model, capturedBy: .mac)
    let missing = Listing(id: UUID(), sourceID: sourceID, stableKey: "missing-show", title: "Invented Missing Show",
      startsAt: date(12, 23), status: .missing, rung: .model, capturedBy: .mac)
    let run = Listing(id: UUID(), sourceID: sourceID, stableKey: "invented-run", title: "Invented Run",
      onSaleAt: date(9), startsAt: date(9), closesAt: date(11, 23), rung: .model, capturedBy: .mac)
    let cancelled = Listing(id: UUID(), sourceID: sourceID, stableKey: "cancelled-show", title: "Invented Lost Show",
      startsAt: date(12, 18), status: .cancelled, rung: .model, capturedBy: .mac)
    let bookedRun = Listing(id: UUID(), sourceID: sourceID, stableKey: "booked-run", title: "Invented Booked Play",
      startsAt: date(11), closesAt: date(13), rung: .model, capturedBy: .mac)
    let distant = Listing(id: UUID(), sourceID: sourceID, stableKey: "distant", title: "Invented Festival Set",
      performers: "[\"Ada Example\"]", startsAt: now.addingTimeInterval(70 * 86_400),
      closesAt: now.addingTimeInterval(73 * 86_400), rung: .model, capturedBy: .mac)
    let attendedRun = Listing(id: UUID(), sourceID: sourceID, stableKey: "attended", title: "Invented Selected Run",
      startsAt: date(20), closesAt: date(22), rung: .model, capturedBy: .mac)
    let untimed = Listing(id: UUID(), sourceID: sourceID, stableKey: "untimed", title: "Invented Untimed Show",
      startsAt: date(12), rung: .model, capturedBy: .mac)
    try await queue.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented Household", createdAt: now)) }.execute(db)
      try Household.setApartment(.init(address: "12 Imaginary Lane", latitude: 40.72, longitude: -73.96),
        householdID: householdID, in: db)
      try Source.insert { Source.Draft(source) }.execute(db)
      try Place.insert { Place.Draft(pinned); Place.Draft(undated) }.execute(db)
      try Stay.insert { Stay.Draft(currentStay); Stay.Draft(nextStay) }.execute(db)
      try StayPlanItem.insert { StayPlanItem.Draft(StayPlanItem(id: UUID(), stayID: currentStayID, placeID: pinned.id,
        day: date(11), meal: .dinner, createdAt: now, updatedAt: now))
        StayPlanItem.Draft(StayPlanItem(id: UUID(), stayID: currentStayID, placeID: undated.id, createdAt: now, updatedAt: now)) }.execute(db)
      for listing in [booked, kept, untouched, passed, missing, run, cancelled, bookedRun, untimed, distant, attendedRun] { try Listing.insert { Listing.Draft(listing) }.execute(db) }
      for (listing, kind) in [(booked, ReactionKind.booked), (kept, .kept), (passed, .pass), (missing, .booked),
        (cancelled, .booked), (bookedRun, .booked), (untimed, .booked)] {
        try Reaction.insert { Reaction.Draft(Reaction(id: UUID(), listingID: listing.id, kind: kind, updatedAt: now)) }.execute(db)
      }
      try Reaction.insert { Reaction.Draft(Reaction(id: UUID(), listingID: attendedRun.id, kind: .booked,
        updatedAt: now, attendsAt: date(21, 19, 30))) }.execute(db)
      try Reaction.insert { Reaction.Draft(Reaction(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
        listingID: kept.id, kind: .pass, updatedAt: now))
        Reaction.Draft(Reaction(id: UUID(uuidString: "ffffffff-ffff-ffff-ffff-ffffffffffff")!,
          listingID: kept.id, kind: .kept, updatedAt: now)) }.execute(db)
      try PlaceVisit.insert { PlaceVisit.Draft(PlaceVisit(id: UUID(), placeID: pinned.id, day: date(11), createdAt: now)) }.execute(db)
      for index in 0..<61 {
        let listing = Listing(id: UUID(), sourceID: sourceID, stableKey: "cap-\(index)", title: "Invented Cap \(index)",
          startsAt: date(15).addingTimeInterval(TimeInterval(index * 60)), rung: .model, capturedBy: .mac)
        try Listing.insert { Listing.Draft(listing) }.execute(db)
      }
    }
    let snapshotURL = directory.appendingPathComponent("snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: queue, to: snapshotURL)
    let server = BrightLightsMCPServer.make(databaseURL: snapshotURL, now: { now })

    let performer = try await call("find_listings", arguments: ["title": "ada example"], on: server)
    #expect(performer.contains("Invented Festival Set"))
    let partial = try await call("find_listings", arguments: ["title": "exam"], on: server)
    #expect(!partial.contains("Invented Festival Set"))
    let (wordless, wordlessFailed) = try await callResult("find_listings", arguments: ["title": "!!!"], on: server)
    #expect(wordlessFailed)
    #expect(wordless.contains("at least one word"))
    let nextPlan = try await call("get_stay", arguments: ["stay": "next"], on: server)
    let nextObject = try #require(try JSONSerialization.jsonObject(with: Data(nextPlan.utf8)) as? [String: Any])
    let nextStayObject = try #require(nextObject["stay"] as? [String: Any])
    let nextDays = try #require(nextStayObject["days"] as? [[String: Any]])
    let selectedDay = try #require(nextDays.first { $0["date"] as? String == "2027-03-21" })
    let selectedBookings = try #require(selectedDay["booked"] as? [[String: Any]])
    #expect(selectedBookings.first?["title"] as? String == "Invented Selected Run")
    #expect(selectedBookings.first?["time"] as? String == "19:30")
    let named = try await call("find_listings", arguments: ["title": "invented unreacted"], on: server)
    #expect(named.contains("Invented Unreacted Show"))
    #expect(!named.contains("Invented Booked Show"))

    for (request, expectedArrival) in [("current", "2027-03-10"), ("2027-03-11", "2027-03-10"),
      ("next", "2027-03-20"), ("2027-03-21", "2027-03-20")] {
      let output = try await call("get_stay", arguments: ["stay": request], on: server)
      #expect(output.contains("\"arrives\":\"\(expectedArrival)\""))
    }
    let plan = try await call("get_stay", arguments: [:], on: server)
    #expect(!plan.contains("12 Imaginary Lane"))
    #expect(plan.contains("\"today\":\"2027-03-10 Wednesday\""))
    #expect(plan.contains("Invented Booked Show"))
    #expect(plan.contains("\"venue\":\"Invented Hall\""))
    #expect(plan.contains("\"area\":\"North Brooklyn\""))
    #expect(plan.contains("\"time\":\"19:30\""))
    #expect(plan.contains("Invented Dinner"))
    #expect(plan.contains("Invented Coffee"))
    #expect(plan.contains("\"visited\":true"))
    let planObject = try #require(try JSONSerialization.jsonObject(with: Data(plan.utf8)) as? [String: Any])
    let stayObject = try #require(planObject["stay"] as? [String: Any])
    let days = try #require(stayObject["days"] as? [[String: Any]])
    let bookedDay = try #require(days.first { $0["date"] as? String == "2027-03-11" })
    let bookedRows = days.flatMap { $0["booked"] as? [[String: Any]] ?? [] }
    let untimedBooking = try #require(bookedRows.first { $0["title"] as? String == "Invented Untimed Show" })
    #expect(untimedBooking["time"] == nil)
    #expect((bookedDay["booked"] as? [[String: Any]])?.first?["title"] as? String == "Invented Booked Show")
    #expect((bookedDay["places"] as? [[String: Any]])?.first?["name"] as? String == "Invented Dinner")
    #expect((stayObject["undated"] as? [[String: Any]])?.first?["name"] as? String == "Invented Coffee")

    // A booked run belongs to the stay, not to a midnight on its opening day, and a lost show says so.
    #expect((bookedDay["booked"] as? [[String: Any]])?.count == 1)
    let runs = try #require(stayObject["booked_runs"] as? [[String: Any]])
    #expect(runs.map { $0["title"] as? String } == ["Invented Booked Play"])
    #expect(runs.first?["opens"] as? String == "2027-03-11")
    #expect(runs.first?["runs_through"] as? String == "2027-03-13")
    let lastDay = try #require(days.first { $0["date"] as? String == "2027-03-12" }?["booked"] as? [[String: Any]])
    #expect(lastDay.first { $0["title"] as? String == "Invented Lost Show" }?["warning"] as? String == "Cancelled")
    #expect(lastDay.first { $0["title"] as? String == "Invented Missing Show" }?["warning"] as? String == "No longer listed")
    #expect((bookedDay["booked"] as? [[String: Any]])?.first?["warning"] == nil)

    let betweenStays = BrightLightsMCPServer.make(databaseURL: snapshotURL, now: { date(15) })
    let nextByDefault = try await call("get_stay", arguments: [:], on: betweenStays)
    #expect(nextByDefault.contains("\"arrives\":\"2027-03-20\""))

    let allRows = try await call("find_listings", arguments: ["from": "2027-03-10", "to": "2027-03-13", "everything": true], on: server)
    let listingObject = try #require(try JSONSerialization.jsonObject(with: Data(allRows.utf8)) as? [String: Any])
    let listingRows = try #require(listingObject["listings"] as? [[String: Any]])
    for title in ["Invented Untimed Show", "Invented Run", "Invented Booked Play"] {
      let row = try #require(listingRows.first { $0["title"] as? String == title })
      #expect(row["time"] == nil)
    }
    let stayWindow = try await call("find_listings", arguments: ["everything": true], on: server)
    #expect(stayWindow.contains("Invented Unreacted Show"))
    #expect(!stayWindow.contains("Invented Cap"), "With no dates, the window is the current stay, which ends before day 15.")
    let picked = try await call("find_listings", arguments: [:], on: server)
    #expect(picked.contains("Invented Booked Show"))
    #expect(picked.contains("Invented Kept Show"))
    #expect(!picked.contains("Invented Unreacted Show"))
    #expect(!picked.contains("Invented Passed Show"))
    #expect(!picked.contains("Invented Missing Show"))
    let pickedObject = try #require(try JSONSerialization.jsonObject(with: Data(picked.utf8)) as? [String: Any])
    let pickedRows = try #require(pickedObject["listings"] as? [[String: Any]])
    let keptRow = try #require(pickedRows.first { $0["title"] as? String == "Invented Kept Show" })
    #expect(keptRow["reaction"] as? String == "kept")
    #expect(keptRow["on_sale"] as? String == "2027-03-11")
    let everything = try await call("find_listings", arguments: ["everything": true,
      "from": "2027-03-10", "to": "2027-03-12"], on: server)
    #expect(everything.contains("Invented Unreacted Show"))
    #expect(everything.contains("Invented Run"))
    #expect(everything.contains("\"runs_through\":\"2027-03-11\""))
    let runObject = try #require(try JSONSerialization.jsonObject(with: Data(everything.utf8)) as? [String: Any])
    let runRows = try #require(runObject["listings"] as? [[String: Any]])
    let runRow = try #require(runRows.first { $0["title"] as? String == "Invented Run" })
    #expect(runRow["on_sale"] == nil)
    #expect(!everything.contains("Invented Passed Show"))
    #expect(!everything.contains("Invented Missing Show"))

    let (tooLong, tooLongIsError) = try await callResult("find_listings",
      arguments: ["from": "2027-03-10", "to": "2027-05-11"], on: server)
    #expect(tooLongIsError)
    #expect(tooLong.contains("longer than 62 days"))
    let capped = try await call("find_listings", arguments: ["from": "2027-03-15", "to": "2027-03-15", "everything": true], on: server)
    #expect(capped.contains("\"total\":61"))
    #expect(capped.contains("Showing 60 of 61"))
    let uuid = try Regex("[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}")
    for output in [plan, picked, everything, capped] { #expect(output.firstMatch(of: uuid) == nil) }
  }

  @Test func stagePlacesValidatesLabelsAndReplacesOnlyRecentSameTitle() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let databaseURL = directory.appendingPathComponent("bright-lights.sqlite")
    let inboxURL = directory.appendingPathComponent("MCP/Inbox", isDirectory: true)
    let queue = try DatabaseQueue(path: databaseURL.path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(queue)
    let householdID = UUID(), facetID = UUID(), labelID = UUID()
    let baseDate = Date(timeIntervalSince1970: 1_800_000_000)
    try await queue.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented Household", createdAt: baseDate)) }.execute(db)
      try PlaceFacet.insert { PlaceFacet.Draft(PlaceFacet(id: facetID, householdID: householdID, name: "Cuisine",
        seedKey: .cuisine, position: 0, createdAt: baseDate, updatedAt: baseDate)) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(PlaceLabel(id: labelID, householdID: householdID, facetID: facetID,
        name: "Sichuan", createdAt: baseDate, updatedAt: baseDate)) }.execute(db)
    }
    let snapshotURL = directory.appendingPathComponent("chat-snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: queue, to: snapshotURL)

    func server(at date: Date) -> MCPServer {
      BrightLightsMCPServer.make(databaseURL: snapshotURL, inboxURL: inboxURL, now: { date })
    }
    let firstText = contractText(label: "Sichuan", why: "Invented first reason")
    let (first, firstIsError) = try await callResult("stage_places", arguments: ["text": firstText], on: server(at: baseDate))
    #expect(!firstIsError)
    #expect(first.contains("Invented first reason") == false)
    #expect(first.contains("Sichuan"))
    #expect(first.contains("Szechuan") == false)
    var files = try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil)
    #expect(files.count == 1, "stage result: \(first), inbox: \(inboxURL.path)")
    let firstFile = try #require(files.first)
    #expect(try String(contentsOf: firstFile, encoding: .utf8) == firstText)

    let corrected = contractText(label: "Szechuan", why: "Invented corrected reason")
    let (second, secondIsError) = try await callResult("stage_places", arguments: ["text": corrected], on: server(at: baseDate.addingTimeInterval(30)))
    #expect(!secondIsError)
    #expect(second.contains("Sichuan"))
    #expect(second.contains("did_you_mean"))
    #expect(second.contains("Invented corrected reason") == false)
    files = try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil)
    #expect(files.count == 1)
    let correctedFile = try #require(files.first)
    #expect(try String(contentsOf: correctedFile, encoding: .utf8) == corrected)

    let (_, afterWindowIsError) = try await callResult("stage_places", arguments: ["text": corrected], on: server(at: baseDate.addingTimeInterval(60 * 60 + 31)))
    #expect(!afterWindowIsError)
    files = try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil)
    #expect(files.count == 2)

    let (invalid, invalidIsError) = try await callResult("stage_places",
      arguments: ["text": contractText(label: "Sichuan", why: "", facet: "Invented")], on: server(at: baseDate))
    #expect(invalidIsError)
    #expect(invalid.contains("no why"))
    #expect(try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil).count == 2)

    let missingCoverage = #"""
      BL-PLACES v1
      {"title":"Invented thread","source":{"url":"https://reddit.com/r/food/comments/abc/thread","publisher":"r/food"},"places":[{"name":"Invented Cafe","why":"Invented reason","mentions":2}]}
      """#
    let (coverageError, coverageIsError) = try await callResult("stage_places",
      arguments: ["text": missingCoverage], on: server(at: baseDate))
    #expect(coverageIsError)
    #expect(coverageError == #"source needs coverage: "whole" if you read every comment, else "partial"."#)
    #expect(try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil).count == 2)
  }

  @Test func stagePlaceUpdatesChecksNamesAndStagesTextUnchanged() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let databaseURL = directory.appendingPathComponent("bright-lights.sqlite")
    let inboxURL = directory.appendingPathComponent("MCP/Inbox", isDirectory: true)
    let queue = try DatabaseQueue(path: databaseURL.path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(queue)
    let householdID = UUID(), placeID = UUID(), secondID = UUID()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    try await queue.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented Household", createdAt: now)) }.execute(db)
      let place = Place(id: placeID, householdID: householdID, name: "Café Invented", latitude: 0, longitude: 0,
        createdAt: now, updatedAt: now)
      try Place.insert { Place.Draft(place) }.execute(db)
      let second = Place(id: secondID, householdID: householdID, name: "Second Invented", latitude: 0, longitude: 0, createdAt: now, updatedAt: now)
      try Place.insert { Place.Draft(second) }.execute(db)
    }
    let ref = PlaceRefreshQueue.ref(for: placeID)
    let server = BrightLightsMCPServer.make(databaseURL: databaseURL, inboxURL: inboxURL, now: { now })
    let initial = try await call("places_to_refresh", arguments: [:], on: server)
    let result = try #require(JSONSerialization.jsonObject(with: Data(initial.utf8)) as? [String: Any])
    let candidates = try #require(result["places"] as? [[String: Any]])
    let candidate = try #require(candidates.first { $0["ref"] as? String == ref })
    #expect(candidate["why"] as? String == "never refreshed")
    #expect((candidate["look_for"] as? [String])?.contains("status") == true)
    let (legacy, legacyError) = try await callResult("stage_place_updates", arguments: ["places": [[
      "ref": ref, "name": "Cafe Invented", "nothing_found": true
    ]]], on: server)
    #expect(legacyError)
    #expect(legacy.contains("include a finding, not_found, or a note."))
    let (staged, isError) = try await callResult("stage_place_updates", arguments: ["places": [["ref": ref, "name": "Cafe Invented", "not_found": ["status"]]]], on: server)
    #expect(!isError)
    #expect(staged.contains("1 places · 1 nothing found"))
    #expect(staged.contains("Offer the next batch."))
    let files = try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil)
    #expect(files.count == 1)
    #expect(files.first?.pathExtension == "blrefresh")
    let stagedText = try String(contentsOf: #require(files.first), encoding: .utf8)
    #expect(stagedText.hasPrefix("BL-REFRESH v1\n"))
    let roundTrip = try BLRefreshContract.decode(stagedText)
    let expected = try BLRefreshContract.decode("{\"places\":[{\"ref\":\"\(ref)\",\"name\":\"Cafe Invented\",\"not_found\":[\"status\"]}]}")
    #expect(roundTrip.places.first?.searchedFields == expected.places.first?.searchedFields)

    let (mismatch, mismatchIsError) = try await callResult("stage_place_updates", arguments: ["places": [["ref": ref, "name": "Different Restaurant", "not_found": ["status"]]]], on: server)
    #expect(mismatchIsError)
    #expect(mismatch.contains("Different Restaurant"))
    #expect(mismatch.contains("Café Invented"))

    let (_, invalidIsError) = try await callResult("stage_place_updates", arguments: ["places": [["ref": ref, "name": "Cafe Invented", "hours": ["lines": ["nonsense"], "source": "https://example.test/hours", "quote": "Hours"]]]], on: server)
    #expect(invalidIsError)
    #expect(try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil).count == 1)

    let (again, againError) = try await callResult("stage_place_updates", arguments: ["places": [["ref": ref, "name": "Cafe Invented", "not_found": ["status"], "address": "ignored", "hours": NSNull()]]], on: server)
    #expect(!againError)
    #expect(again.contains("address"))
    #expect(again.contains("replaced"))
    #expect(try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil).count == 1)
    let (nestedIgnored, nestedIgnoredError) = try await callResult("stage_place_updates", arguments: ["places": [[
      "ref": ref, "name": "Cafe Invented", "booking": ["rule": ["kind": "any_time", "future_rule": true], "source": "https://example.test", "quote": "Any time."],
      "ratings": [["site": "Invented", "value": 4, "scale": 5, "count": 10, "url": "https://example.test", "future_rating": "x"]]
    ]]], on: server)
    #expect(!nestedIgnoredError)
    #expect(nestedIgnored.contains("booking.rule.future_rule"))
    #expect(nestedIgnored.contains("ratings.future_rating"))
    let (partial, partialError) = try await callResult("stage_place_updates", arguments: ["places": [[
      "ref": ref, "name": "Cafe Invented", "not_found": ["status"], "note": "Site unavailable."
    ]]], on: server)
    #expect(!partialError)
    #expect(partial.contains("unanswered"))
    #expect(partial.contains("hours"))
    let partialFile = try #require(FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil).first)
    let partialText = try String(contentsOf: partialFile, encoding: .utf8)
    #expect(partialText.contains(#""not_found":["status"]"#))
    #expect(try BLRefreshContract.decode(partialText).places.first?.searchedFields == [.status])
    let (due, _) = try await callResult("places_to_refresh", arguments: [:], on: server)
    #expect(due.contains("\"waiting\":1"))
    #expect(!due.contains(ref))
    let (multiple, multipleError) = try await callResult("stage_place_updates", arguments: ["places": [["ref": "unknown", "name": "Invented", "hours": ["lines": ["nonsense"], "source": "https://example.test", "quote": "Hours"]]]], on: server)
    #expect(multipleError)
    #expect(multiple.contains("hours line"))
    #expect(multiple.contains("Unknown place ref unknown"))
    #expect(try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil).count == 1)
    let secondRef = PlaceRefreshQueue.ref(for: secondID)
    let pair: [[String: Any]] = [["ref": ref, "name": "Cafe Invented", "not_found": ["status"]], ["ref": secondRef, "name": "Second Invented", "not_found": ["status"]]]
    _ = try await callResult("stage_place_updates", arguments: ["places": pair], on: server)
    _ = try await callResult("stage_place_updates", arguments: ["places": [pair[0]]], on: server)
    #expect(try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil).count == 2)
    for file in try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil) { try FileManager.default.removeItem(at: file) }
    let (afterRemoval, _) = try await callResult("places_to_refresh", arguments: [:], on: server)
    #expect(afterRemoval.contains(ref))
  }

  @Test func refreshSchemaMatchesContractFields() throws {
    let server = BrightLightsMCPServer.make(databaseURL: URL(fileURLWithPath: "/unused"))
    let tool = try #require(server.tools.first { $0.name == "stage_place_updates" })
    func properties(_ value: MCPValue) throws -> [String: MCPValue] { try #require(value.objectValue?["properties"]?.objectValue) }
    func labels(_ value: Any) -> Set<String> { Set(Mirror(reflecting: value).children.compactMap(\.label)) }
    let input = try properties(tool.inputSchema)
    let placeSchema = try #require(input["places"]?.objectValue?["items"])
    let fields = try properties(placeSchema)
    let text = #"{"places":[{"ref":"example","name":"Invented","status":{"value":"open","source":"https://example.test","quote":"Open"},"hours":{"lines":["Mo closed"],"source":"https://example.test","quote":"Closed"},"website":{"value":"https://example.test","source":"https://example.test"},"price":{"value":2,"source":"https://example.test","quote":"$$"},"known_for":{"value":"Pasta","source":"https://example.test"},"ratings":[{"site":"Invented","value":4,"scale":5,"count":2,"url":"https://example.test"}],"menu":{"url":"https://example.test"},"booking":{"rule":{"kind":"any_time"},"source":"https://example.test","quote":"Book anytime"}}]}"#
    let place = try #require(BLRefreshContract.decode(text).places.first)
    #expect(Set(fields.keys) == labels(place).subtracting(["nothing_found"]))
    for (key, value) in [("status", place.status! as Any), ("hours", place.hours! as Any), ("website", place.website! as Any), ("price", place.price! as Any), ("known_for", place.known_for! as Any), ("menu", place.menu! as Any), ("booking", place.booking! as Any)] {
      #expect(Set(try properties(#require(fields[key])).keys) == labels(value))
    }
    let ratingSchema = try #require(fields["ratings"]?.objectValue?["items"])
    #expect(Set(try properties(ratingSchema).keys) == labels(place.ratings[0]))
    let booking = try properties(#require(fields["booking"]))
    #expect(Set(try properties(#require(booking["rule"])).keys) == Set(BLRefreshContract.Booking.Rule.Keys.allCases.map(\.rawValue)))
  }

  @Test func schemaMismatchesStopEveryTool() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let extraURL = directory.appendingPathComponent("future.sqlite")
    let extraQueue = try DatabaseQueue(path: extraURL.path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(extraQueue)
    try await extraQueue.write { db in
      try db.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('future migration')")
    }
    let missingURL = directory.appendingPathComponent("older.sqlite")
    let missingQueue = try DatabaseQueue(path: missingURL.path)
    let migrator = BrightLightsDatabaseMigrations.makeMigrator()
    let identifiers = migrator.migrations
    try migrator.migrate(missingQueue, upTo: identifiers[identifiers.count - 2])

    for (sourceURL, expected) in [(extraURL, "newer than its chat helper"),
      (missingURL, "older than its chat helper, or hasn't run since an update")] {
      let url = directory.appendingPathComponent("snapshot-\(sourceURL.lastPathComponent)")
      try BrightLightsChatSnapshot.write(from: DatabaseQueue(path: sourceURL.path), to: url)
      let server = BrightLightsMCPServer.make(databaseURL: url)
      for tool in server.tools {
        let needsText = ["stage_places", "stage_place_updates"].contains(tool.name)
        let arguments: [String: Any] = needsText ? ["text": contractText(label: "Sichuan", why: "Invented reason")] : [:]
        let (message, isError) = try await callResult(tool.name, arguments: arguments, on: server)
        #expect(isError)
        #expect(message.contains(expected))
        #expect(message.contains("scripts/install-bright-lights"))
      }
    }
  }

  @Test func missingSnapshotStopsReadsButDoesNotStopStaging() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let inbox = directory.appendingPathComponent("Inbox", isDirectory: true)
    let server = BrightLightsMCPServer.make(databaseURL: directory.appendingPathComponent("missing.sqlite"), inboxURL: inbox)
    for name in ["get_vocabulary", "find_places", "list_lists"] {
      let (message, isError) = try await callResult(name, arguments: [:], on: server)
      #expect(isError)
      #expect(message.contains("hasn't written its chat snapshot yet"))
    }
    let (staged, isError) = try await callResult("stage_places",
      arguments: ["text": contractText(label: "Sichuan", why: "Invented reason")], on: server)
    #expect(!isError)
    #expect(staged.contains("Labels weren't checked"))
  }

  @Test func filtersStandingsListsAndVocabularyMatchTheBrief() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("bright-lights.sqlite")
    let queue = try DatabaseQueue(path: url.path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(queue)

    let householdID = UUID(), facetID = UUID(), tried = UUID(), toTry = UUID(), shunned = UUID()
    let firstList = UUID(), secondList = UUID(), crowdList = UUID()
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    try await queue.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented Household", createdAt: date)) }.execute(db)
      try PlaceFacet.insert { PlaceFacet.Draft(PlaceFacet(id: facetID, householdID: householdID,
        name: "Cuisine", seedKey: .cuisine, position: 1, createdAt: date, updatedAt: date)) }.execute(db)
      for name in ["Sichuan", "sichuán"] {
        try PlaceLabel.insert { PlaceLabel.Draft(PlaceLabel(id: UUID(), householdID: householdID,
          facetID: facetID, name: name, createdAt: date, updatedAt: date)) }.execute(db)
      }
      for (id, name, standing) in [(tried, "Invented Tried Diner", PlaceStanding.tried(.ourPlace)),
        (toTry, "Invented Someday Bar", .toTry(.someday)), (shunned, "Invented Shunned Cafe", .notForUs)] {
        try Place.insert { Place.Draft(Place(id: id, householdID: householdID, name: name, latitude: 40.7,
          longitude: -73.9, kind: .food, meals: Meals([.lateNight]), standing: standing,
          createdAt: date, updatedAt: date)) }.execute(db)
      }
      for (listID, title, rank) in [(firstList, "Invented Guide One", 3), (secondList, "Invented Guide Two", 7)] {
        try PlaceList.insert { PlaceList.Draft(PlaceList(id: listID, householdID: householdID, title: title,
          publisher: nil, pageURL: "https://example.test/\(rank)", importedAt: date, createdAt: date, updatedAt: date)) }
          .execute(db)
        try PlaceListEntry.insert { PlaceListEntry.Draft(PlaceListEntry(id: PlaceListEntry.id(listID: listID, placeID: tried),
          listID: listID, placeID: tried, rank: rank, nameAsListed: "Invented Tried Diner",
          firstSeenOn: date, createdAt: date, updatedAt: date)) }.execute(db)
      }
      try PlaceList.insert { PlaceList.Draft(PlaceList(id: crowdList, householdID: householdID,
        title: "Invented Crowd Thread", publisher: "r/ExampleFood", pageURL: "https://reddit.com/r/ExampleFood/comments/abc/thread",
        importedAt: date, createdAt: date, updatedAt: date, coverage: .partial)) }.execute(db)
      try PlaceListEntry.insert { PlaceListEntry.Draft(PlaceListEntry(id: PlaceListEntry.id(listID: crowdList, placeID: tried),
        listID: crowdList, placeID: tried, rank: nil, nameAsListed: "Invented Tried Diner",
        detailsAsListed: "Invented dish 4+", firstSeenOn: date, createdAt: date, updatedAt: date, mentions: 6)) }.execute(db)
      try PlaceListEntry.insert { PlaceListEntry.Draft(PlaceListEntry(id: PlaceListEntry.id(listID: secondList, placeID: toTry),
        listID: secondList, placeID: toTry, rank: 8, nameAsListed: "Invented Someday Bar",
        firstSeenOn: date, createdAt: date, updatedAt: date)) }.execute(db)
    }
    let snapshotURL = directory.appendingPathComponent("chat-snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: queue, to: snapshotURL)
    let server = BrightLightsMCPServer.make(databaseURL: snapshotURL)
    var outputs: [String] = []

    let vocabulary = try await call("get_vocabulary", arguments: [:], on: server)
    outputs.append(vocabulary)
    let parsed = try #require(try JSONSerialization.jsonObject(with: Data(vocabulary.utf8)) as? [String: Any])
    let facets = try #require(parsed["facets"] as? [[String: Any]])
    let cuisine = try #require(facets.first { $0["name"] as? String == "Cuisine" })
    #expect((cuisine["labels"] as? [Any])?.count == 1)
    #expect(vocabulary.contains("\"lateNight\""))
    #expect(vocabulary.contains("\"food\""))

    let notForUs = try await call("find_places", arguments: ["standing": "not_for_us"], on: server)
    outputs.append(notForUs)
    #expect(notForUs.contains("Invented Shunned Cafe"))
    #expect(!notForUs.contains("Invented Tried Diner"))
    #expect(!notForUs.contains("Invented Someday Bar"))

    let notYet = try await call("find_places", arguments: ["not_yet": true, "meal": "lateNight", "kind": "food"], on: server)
    outputs.append(notYet)
    #expect(notYet.contains("Invented Someday Bar"))
    #expect(!notYet.contains("Invented Tried Diner"))

    let triedPlaces = try await call("find_places", arguments: ["standing": "tried"], on: server)
    outputs.append(triedPlaces)
    #expect(triedPlaces.contains("tried · our place"))
    #expect(triedPlaces.contains("Invented Guide One"))
    #expect(triedPlaces.contains("Invented Guide Two"))
    #expect(triedPlaces.contains("\"rank\":3"))
    #expect(triedPlaces.contains("\"rank\":7"))
    #expect(triedPlaces.contains("\"of\":2"))
    #expect(triedPlaces.contains("\"mentions\":6"))
    #expect(triedPlaces.contains("Invented dish 4+"))

    let lists = try await call("list_lists", arguments: [:], on: server)
    outputs.append(lists)
    #expect(lists.contains("\"been\":1"))
    #expect(lists.contains("\"of\":2"))
    #expect(lists.contains("\"crowd\":true"))
    #expect(lists.contains("\"coverage\":\"partial\""))

    let uuid = try Regex("[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}")
    for output in outputs { #expect(output.firstMatch(of: uuid) == nil) }
  }

  @Test func twoHouseholdsAreAnErrorNotAGuess() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("bright-lights.sqlite")
    let queue = try DatabaseQueue(path: url.path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(queue)
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    try await queue.write { db in
      for name in ["Invented One", "Invented Two"] {
        try Household.insert { Household.Draft(Household(id: UUID(), name: name, createdAt: date)) }.execute(db)
      }
    }
    let inboxURL = directory.appendingPathComponent("MCP/Inbox", isDirectory: true)
    let snapshotURL = directory.appendingPathComponent("chat-snapshot.sqlite")
    try BrightLightsChatSnapshot.write(from: queue, to: snapshotURL)
    let server = BrightLightsMCPServer.make(databaseURL: snapshotURL, inboxURL: inboxURL)
    for tool in server.tools where !["stage_places", "stage_place_updates"].contains(tool.name) {
      let (message, isError) = try await callResult(tool.name, arguments: [:], on: server)
      #expect(isError)
      #expect(message.contains("still merging households"))
    }
    // Staging never blocks on an unreadable vocabulary: it stages and says the labels weren't checked.
    let (staged, stageIsError) = try await callResult("stage_places",
      arguments: ["text": contractText(label: "Sichuan", why: "Invented reason")], on: server)
    #expect(!stageIsError)
    #expect(staged.contains("Labels weren't checked"))
  }

  private func call(_ name: String, arguments: [String: Any], on server: MCPServer) async throws -> String {
    try await callResult(name, arguments: arguments, on: server).text
  }

  @Test func instructionsExampleDecodes() throws {
    let server = BrightLightsMCPServer.make(databaseURL: URL(fileURLWithPath: "/unused"))
    let lines = (server.instructions ?? "").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    let marker = try #require(lines.firstIndex(of: "BL-PLACES v1"))
    let example = try BLPlacesContract.decode(lines[marker...marker + 1].joined(separator: "\n"))
    #expect(example.warnings.isEmpty)
    #expect(!example.places.isEmpty)
    #expect(server.instructions?.contains("then offer the next batch") == true)
  }

  @Test func stagingWithAnUnreadableStoreSkipsTheLabelCheck() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let inboxURL = directory.appendingPathComponent("MCP/Inbox", isDirectory: true)
    let server = BrightLightsMCPServer.make(databaseURL: directory.appendingPathComponent("missing.sqlite"),
      inboxURL: inboxURL, now: { Date(timeIntervalSince1970: 1_800_000_000) })
    let (result, isError) = try await callResult("stage_places",
      arguments: ["text": contractText(label: "Sichuan", why: "Invented reason")], on: server)
    #expect(!isError)
    #expect(result.contains("Labels weren't checked"))
    #expect(try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil).count == 1)
  }

  private func contractText(label: String, why: String, facet: String = "Cuisine") -> String {
    let escapedLabel = label.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    let escapedWhy = why.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    let escapedFacet = facet.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    return "BL-PLACES v1\n{\"title\":\"Invented Flushing List\",\"places\":[{\"name\":\"Invented Pepper Bowl\",\"why\":\"\(escapedWhy)\",\"labels\":[{\"facet\":\"\(escapedFacet)\",\"label\":\"\(escapedLabel)\"}]}]}"
  }

  private func callResult(_ name: String, arguments: [String: Any], on server: MCPServer) async throws -> (text: String, isError: Bool) {
    let payload: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "tools/call",
      "params": ["name": name, "arguments": arguments]]
    let data = try JSONSerialization.data(withJSONObject: payload)
    let response = await server.handle(line: String(decoding: data, as: UTF8.self))
    let object = try #require(response.flatMap { try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] })
    let result = try #require(object["result"] as? [String: Any])
    let content = try #require(result["content"] as? [[String: Any]])
    return (try #require(content.first?["text"] as? String), result["isError"] as? Bool == true)
  }
}
