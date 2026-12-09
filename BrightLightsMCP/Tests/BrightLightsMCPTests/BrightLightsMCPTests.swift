import BrightLightsMCPServer
import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import MCPServerKit
import MapPlacesKit
import OpeningHoursKit
import SQLiteData
import Testing

@Suite struct BrightLightsMCPTests {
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
      try PlaceFacet.insert { PlaceFacet.Draft(PlaceFacet(id: facetID, householdID: householdID,
        name: "Cuisine", seedKey: .cuisine, position: 1, createdAt: date, updatedAt: date)) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(PlaceLabel(id: labelID, householdID: householdID,
        facetID: facetID, name: "Sichuan", createdAt: date, updatedAt: date)) }.execute(db)
      try Place.insert { Place.Draft(Place(id: placeID, householdID: householdID, name: "Invented Noodle House",
        latitude: 40.7, longitude: -73.9, address: "123 Example Street", kind: .food,
        meals: Meals([.dinner]), standing: .toTry(.someday), createdAt: date, updatedAt: date,
        hours: PlaceHours(hours: WeeklyHours(days: [
          .closed, .open([ServicePeriod(meal: .dinner)]), .unknown, .unknown, .unknown, .unknown, .unknown
        ]), source: .website, sourceURL: "https://example.test/hours", asPrinted: "Tue dinner", readAt: date))) }.execute(db)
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
    #expect(places.contains("Invented Noodle House"))
    #expect(places.contains("to try · someday"))
    #expect(!places.contains(placeID.uuidString))

    let byStanding = try await call("find_places", arguments: ["standing": "to_try", "not_yet": true], on: server)
    #expect(byStanding.contains("Invented Noodle House"))
    #expect(byStanding.contains("\"total\":41"))
    #expect(byStanding.contains("first 40 of 41"))
    #expect(!byStanding.contains("Invented Not For Us"))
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
    #expect(openTuesday.contains("Invented Noodle House"))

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
    #expect(server.instructions?.contains("stage_places") == true)
    #expect(server.instructions?.contains("places_to_refresh") == true)
    #expect(server.instructions?.contains("stage_place_updates") == true)
    #expect(server.instructions?.contains("get_stay") == true)
    #expect(server.instructions?.contains("find_listings") == true)
    let head = String((server.instructions ?? "").prefix(512))
    for tool in server.tools { #expect(head.contains(tool.name), "\(tool.name) is past the first 512 characters") }
    #expect(server.instructions?.contains("image_page") == true)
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
  }

  @Test func stagePlaceUpdatesChecksNamesAndStagesTextUnchanged() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let databaseURL = directory.appendingPathComponent("bright-lights.sqlite")
    let inboxURL = directory.appendingPathComponent("MCP/Inbox", isDirectory: true)
    let queue = try DatabaseQueue(path: databaseURL.path)
    try BrightLightsDatabaseMigrations.makeMigrator().migrate(queue)
    let householdID = UUID(), placeID = UUID()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    try await queue.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented Household", createdAt: now)) }.execute(db)
      let place = Place(id: placeID, householdID: householdID, name: "Café Invented", latitude: 0, longitude: 0,
        createdAt: now, updatedAt: now)
      try Place.insert { Place.Draft(place) }.execute(db)
    }
    let ref = PlaceRefreshQueue.ref(for: placeID)
    let text = """
    BL-REFRESH v1
    {"places":[{"ref":"\(ref)","name":"Cafe Invented","nothing_found":true}]}
    """
    let server = BrightLightsMCPServer.make(databaseURL: databaseURL, inboxURL: inboxURL, now: { now })
    let (staged, isError) = try await callResult("stage_place_updates", arguments: ["text": text], on: server)
    #expect(!isError)
    #expect(staged.contains("1 places · 1 nothing found"))
    #expect(staged.contains("Offer the next batch."))
    let files = try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil)
    #expect(files.count == 1)
    #expect(files.first?.pathExtension == "blrefresh")
    #expect(try String(contentsOf: #require(files.first), encoding: .utf8) == text)

    let wrongName = "BL-REFRESH v1\n{\"places\":[{\"ref\":\"\(ref)\",\"name\":\"Different Restaurant\",\"nothing_found\":true}]}"
    let (mismatch, mismatchIsError) = try await callResult("stage_place_updates", arguments: ["text": wrongName], on: server)
    #expect(mismatchIsError)
    #expect(mismatch.contains("Different Restaurant"))
    #expect(mismatch.contains("Café Invented"))

    let wrongHours = "BL-REFRESH v1\n{\"places\":[{\"ref\":\"\(ref)\",\"name\":\"Cafe Invented\",\"hours\":{\"lines\":[\"nonsense\"],\"source\":\"https://example.test/hours\",\"quote\":\"Hours\"}}]}"
    let (_, invalidIsError) = try await callResult("stage_place_updates", arguments: ["text": wrongHours], on: server)
    #expect(invalidIsError)
    #expect(try FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil).count == 1)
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
      (missingURL, "hasn't written a snapshot since an update")] {
      let url = directory.appendingPathComponent("snapshot-\(sourceURL.lastPathComponent)")
      try BrightLightsChatSnapshot.write(from: DatabaseQueue(path: sourceURL.path), to: url)
      let server = BrightLightsMCPServer.make(databaseURL: url)
      for tool in server.tools {
        let needsText = ["stage_places", "stage_place_updates"].contains(tool.name)
        let arguments: [String: Any] = needsText ? ["text": contractText(label: "Sichuan", why: "Invented reason")] : [:]
        let (message, isError) = try await callResult(tool.name, arguments: arguments, on: server)
        #expect(isError)
        #expect(message.contains(expected))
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
    let firstList = UUID(), secondList = UUID()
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

    let lists = try await call("list_lists", arguments: [:], on: server)
    outputs.append(lists)
    #expect(lists.contains("\"been\":1"))
    #expect(lists.contains("\"of\":2"))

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
    let refreshMarker = try #require(lines.firstIndex(of: "BL-REFRESH v1"))
    let refresh = try BLRefreshContract.decode(lines[refreshMarker...refreshMarker + 1].joined(separator: "\n"))
    #expect(refresh.warnings.isEmpty)
    #expect(refresh.places.first?.name == "Invented Pepper Bowl")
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
