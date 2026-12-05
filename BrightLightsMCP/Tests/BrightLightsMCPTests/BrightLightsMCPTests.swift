import BrightLightsMCPServer
import BrightLightsSchema
import Foundation
import MCPServerKit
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
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    try await queue.write { db in
      try Household.insert { Household.Draft(Household(id: householdID, name: "Invented Household", createdAt: date)) }.execute(db)
      try PlaceFacet.insert { PlaceFacet.Draft(PlaceFacet(id: facetID, householdID: householdID,
        name: "Cuisine", seedKey: .cuisine, position: 1, createdAt: date, updatedAt: date)) }.execute(db)
      try PlaceLabel.insert { PlaceLabel.Draft(PlaceLabel(id: labelID, householdID: householdID,
        facetID: facetID, name: "Sichuan", createdAt: date, updatedAt: date)) }.execute(db)
      try Place.insert { Place.Draft(Place(id: placeID, householdID: householdID, name: "Invented Noodle House",
        latitude: 40.7, longitude: -73.9, address: "123 Example Street", kind: .food,
        meals: Meals([.dinner]), standing: .toTry(.someday), createdAt: date, updatedAt: date)) }.execute(db)
      try PlaceLabelAssignment.insert { PlaceLabelAssignment.Draft(PlaceLabelAssignment(
        id: PlaceLabelAssignment.id(placeID: placeID, labelID: labelID), placeID: placeID, labelID: labelID, createdAt: date
      )) }.execute(db)
      try PlaceList.insert { PlaceList.Draft(PlaceList(id: listID, householdID: householdID,
        title: "Invented Neighborhood Guide", publisher: "Example Press", pageURL: "https://example.test/guide",
        importedAt: date, createdAt: date, updatedAt: date)) }.execute(db)
      try PlaceListEntry.insert { PlaceListEntry.Draft(PlaceListEntry(id: PlaceListEntry.id(listID: listID, placeID: placeID),
        listID: listID, placeID: placeID, rank: 2, nameAsListed: "Invented Noodle House",
        firstSeenOn: date, createdAt: date, updatedAt: date)) }.execute(db)
      for index in 1...40 {
        let other = Place(id: UUID(), householdID: householdID, name: "Invented Place \(index)",
          latitude: 40.7, longitude: -73.9, kind: .other, standing: .toTry(.normal), createdAt: date, updatedAt: date)
        try Place.insert { Place.Draft(other) }.execute(db)
      }
      let notForUs = Place(id: UUID(), householdID: householdID, name: "Invented Not For Us",
        latitude: 40.7, longitude: -73.9, kind: .other, standing: .notForUs, createdAt: date, updatedAt: date)
      try Place.insert { Place.Draft(notForUs) }.execute(db)
    }

    let server = BrightLightsMCPServer.make(databaseURL: url)
    let before = try FileManager.default.attributesOfItem(atPath: url.path)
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

    let (unknown, isError) = try await callResult("find_places", arguments: ["labels": [["facet": "Cuisine", "label": "Szechuan"]]], on: server)
    #expect(unknown.contains("Closest match: Sichuan"))
    #expect(isError)

    let lists = try await call("list_lists", arguments: [:], on: server)
    #expect(lists.contains("Invented Neighborhood Guide"))
    #expect(lists.contains("\"been\":0"))
    #expect(lists.contains("\"of\":1"))
    #expect(!lists.contains(listID.uuidString))
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    #expect(attributes[.size] as? NSNumber == before[.size] as? NSNumber)
    #expect(attributes[.modificationDate] as? Date == before[.modificationDate] as? Date)
  }

  @Test func serverDeclaresOnlyReadToolsAndInstructionsNameThem() {
    let server = BrightLightsMCPServer.make(databaseURL: URL(fileURLWithPath: "/unused"))
    #expect(server.tools.map(\.name) == ["get_vocabulary", "find_places", "list_lists"])
    #expect(MCPServer.instructionsHeadStandsAlone(server.instructions ?? ""))
    #expect(server.instructions?.contains("get_vocabulary") == true)
    #expect(server.instructions?.contains("find_places") == true)
    #expect(server.instructions?.contains("list_lists") == true)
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

    for (url, expected) in [(extraURL, "newer than its chat helper"), (missingURL, "has not opened its database")] {
      let server = BrightLightsMCPServer.make(databaseURL: url)
      for tool in server.tools {
        let (message, isError) = try await callResult(tool.name, arguments: [:], on: server)
        #expect(isError)
        #expect(message.contains(expected))
      }
    }
  }

  private func call(_ name: String, arguments: [String: Any], on server: MCPServer) async throws -> String {
    try await callResult(name, arguments: arguments, on: server).text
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
