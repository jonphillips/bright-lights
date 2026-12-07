import ChatAccessKit
import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import LLMHandoffKit
import MCPServerKit
import OpeningHoursKit
import SQLiteData

private struct PlaceLabelInput: Decodable, Sendable {
  var facet: String?
  var label: String
}

private struct FindPlacesInput: Decodable, Sendable {
  var name: String?
  var labels: [PlaceLabelInput]?
  var facet: String?
  var kind: String?
  var meal: String?
  var standing: String?
  var list: String?
  var not_yet: Bool?
  var open_on: String?
}
private struct StagePlacesInput: Decodable, Sendable { var text: String }
private struct StagePlacesResult: Encodable, Sendable {
  var staged: String
  var labels: BLPlacesLabelCheck.Result
  var next: String
  var warning: [String]?
}

private struct VocabularyLabel: Encodable, Sendable { var name: String; var places: Int }
private struct VocabularyFacet: Encodable, Sendable { var name: String; var labels: [VocabularyLabel] }
private struct VocabularyResult: Encodable, Sendable {
  var facets: [VocabularyFacet]
  var loose_labels: [VocabularyLabel]
  var kinds: [String]
  var meals: [String]
}
private struct PlaceLabelOutput: Encodable, Sendable { var facet: String?; var label: String }
private struct PlaceListOutput: Encodable, Sendable { var list: String; var rank: Int?; var of: Int }
private struct PlaceOutput: Encodable, Sendable {
  var name: String
  var address: String?
  var neighborhood: String?
  var kind: String
  var meals: [String]
  var standing: String
  var website: String?
  var labels: [PlaceLabelOutput]
  var lists: [PlaceListOutput]
  var last_visit: String?
  var season: String?
  var hours: [PlaceHoursDayOutput]?
  var hours_source: String?
  var hours_source_url: String?
  var hours_date: String?
}
private struct PlaceHoursDayOutput: Encodable, Sendable { var day: String; var display: String }
private struct PlacesResult: Encodable, Sendable {
  var places: [PlaceOutput]
  var total: Int
  var note: String?
}
private struct ListOutput: Encodable, Sendable {
  var title: String
  var short_name: String
  var publisher: String?
  var entries: Int
  var been: Int
  var of: Int
}

private struct ReadError: LocalizedError {
  var errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

public enum BrightLightsMCPServer {
  private static let instructions = """
  Bright Lights follows Jon and Wendy's NYC places. It identifies places by name and address. Tools: get_vocabulary, find_places, list_lists, stage_places. Call get_vocabulary first. Use its labels; invent no facets. Give each place a reason. Use images only from the place's site or a published page you read; include both image_url and image_page. Never use generated, stock, or search-result images. Call stage_places instead of printing the set.

  Stage one complete BL-PLACES v1 text. Example:
  BL-PLACES v1
  {"title":"Sichuan in Flushing","places":[{"name":"Invented Pepper Bowl","area":"Flushing","address":"12 Example Street, Queens, NY","website":"https://example.test/pepper-bowl","why":"Its hand-pulled noodles and chile oil fit the Sichuan dinner we are looking for.","labels":[{"facet":"Cuisine","label":"Sichuan"}]}]}

  Use an existing label whenever one fits, and send a new label only when none does. Jon reviews staged sets in Bright Lights → Places → From Chat. If a new label means an existing one, stage the corrected set again. find_places includes published opening hours when known. Hours come from the place's website and can be wrong; unknown isn't closed, and say when a day is unknown. Use open_on with today or a weekday name to filter by the day. If a read fails or times out, say so rather than guess. If staging fails or times out, print the complete BL-PLACES text so Jon can paste it into Bright Lights.
  """

  public static func make(
    home: URL = FileManager.default.homeDirectoryForCurrentUser,
    isDevelopment: Bool = false,
    databaseURL: URL? = nil,
    inboxURL: URL? = nil,
    now: @escaping @Sendable () -> Date = { Date() }
  ) -> MCPServer {
    let path = databaseURL?.path ?? storeURL(home: home, isDevelopment: isDevelopment).path
    let read: @Sendable (@Sendable (Database) throws -> MCPToolResult) throws -> MCPToolResult = { operation in
      var configuration = Configuration()
      configuration.readonly = true
      let queue = try DatabaseQueue(path: path, configuration: configuration)
      return try queue.read { db in
        try Self.checkMigrations(in: db)
        return try operation(db)
      }
    }
    return MCPServer(name: "brightlights", version: "0.1.0", instructions: instructions, tools: [
      tool("get_vocabulary", "Call this before suggesting or filtering by labels. Use an existing label whenever one fits.", schema: schema([:], required: [])) { _ in
        try read { db in
          let household = try Self.household(in: db)
          let vocabulary = try PlaceVocabulary.read(householdID: household.id, in: db)
          return .json(VocabularyResult(
            facets: vocabulary.facets.map { facet in
              VocabularyFacet(name: facet.name, labels: facet.labels.map { VocabularyLabel(name: $0.name, places: $0.placeCount) })
            },
            loose_labels: vocabulary.looseLabels.map { VocabularyLabel(name: $0.name, places: $0.placeCount) },
            kinds: PlaceKind.allCases.map(\.rawValue),
            meals: BrightLightsSchema.Meal.allCases.map(\.rawValue)
          ))
        }
      },
      tool("find_places", "Find places using optional filters. Filters combine with AND; labels within one facet are alternatives.", schema: schema([
        "name": .object(["type": .string("string")]),
        "labels": .object(["type": .string("array"), "items": .object(["type": .string("object"), "properties": .object([
          "facet": .object(["type": .string("string")]), "label": .object(["type": .string("string")])
        ]), "required": .array([.string("label")]), "additionalProperties": .bool(false)])]),
        "facet": .object(["type": .string("string")]), "kind": .object(["type": .string("string"), "enum": .array(PlaceKind.allCases.map { .string($0.rawValue) })]),
        "meal": .object(["type": .string("string"), "enum": .array(BrightLightsSchema.Meal.allCases.map { .string($0.rawValue) })]),
        "standing": .object(["type": .string("string"), "enum": .array([.string("to_try"), .string("tried"), .string("not_for_us")])]),
        "list": .object(["type": .string("string")]), "not_yet": .object(["type": .string("boolean")]),
        "open_on": .object(["type": .string("string"), "enum": .array([.string("today")] + Weekday.allCases.map { .string($0.label.lowercased()) })])
      ], required: [])) { input in
        let payload = try Self.decode(FindPlacesInput.self, from: input)
        return try read { db in try Self.findPlaces(payload, in: db, now: now()) }
      },
      tool("list_lists", "List followed place lists with their current score.", schema: schema([:], required: [])) { _ in
        try read { db in
          let household = try Self.household(in: db)
          let lists = try PlaceList.where { $0.householdID.eq(household.id) }.fetchAll(db).sorted(by: PlaceList.order)
          let entries = try PlaceListEntry.fetchAll(db)
          let places = try Place.fetchAll(db)
          let projection = lists.map { list in
            let rows = entries.filter { $0.listID == list.id }
            let score = PlaceListProjection(entries: rows, places: places).score
            return ListOutput(title: list.title, short_name: PlaceListShortName.value(for: list), publisher: list.publisher,
              entries: score.total, been: score.been, of: score.total)
          }
          return .json(projection.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending })
        }
      },
      MCPTool(name: "stage_places", description: "Validate and stage a complete BL-PLACES v1 text for review in Bright Lights. Ask Jon before calling.",
        inputSchema: schema(["text": .object(["type": .string("string")])], required: ["text"]),
        annotations: .init(readOnly: false, destructive: false, openWorld: false)) { input in
          let payload = try Self.decode(StagePlacesInput.self, from: input)
          let contract = try BLPlacesContract.decode(payload.text)
          let vocabulary = try Self.stageVocabulary(path: path)
          let labels = try BLPlacesLabelCheck.check(contract, vocabulary: vocabulary ?? .empty)
          let warnings = contract.warnings + (vocabulary == nil
            ? ["Labels weren't checked: Bright Lights' data couldn't be read on the Mac. Jon will see every label as new."]
            : [])
          let destination: URL
          if let inboxURL {
            destination = inboxURL
          } else {
            let folder = try ChatAccessHelperFolder.existing(containerIdentifier: "iCloud.com.jonphillips.BrightLights",
              isDevelopment: isDevelopment, home: home)
            guard FileManager.default.fileExists(atPath: folder.inboxURL.path) else {
              throw ReadError("The Bright Lights Chat Access inbox is missing. Open Bright Lights on the mini once, then try again.")
            }
            destination = folder.inboxURL
          }
          let inbox = HandoffInbox(root: destination, fileExtension: "blplaces")
          let stagedAt = now()
          let staged = try inbox.stage(payload.text, slug: contract.title, now: stagedAt)
          try Self.removeRecentReplacement(for: contract.title, except: staged.url, in: inbox, now: stagedAt)
          let added = labels.new.isEmpty ? "" : " If a new label means an existing one, stage again with it; the newer set replaces this one."
          return .json(StagePlacesResult(staged: "\(contract.places.count) places · \(contract.title)", labels: labels,
            next: "Jon reviews them in Bright Lights → Places → From Chat.\(added)",
            warning: warnings.isEmpty ? nil : warnings))
        }
    ])
  }

  public static func storeURL(home: URL, isDevelopment: Bool) -> URL {
    BrightLightsStorage.macDatabaseURL(home: home, isDebug: isDevelopment)
  }

  private static func checkMigrations(in db: Database) throws {
    let migrator = BrightLightsDatabaseMigrations.makeMigrator()
    let applied = try migrator.appliedIdentifiers(db)
    let known = Set(migrator.migrations)
    if !applied.isSubset(of: known) {
      throw ReadError("Bright Lights on the Mac is newer than its chat helper. Run install-mcp-helper in the bright-lights checkout on the mini.")
    }
    if !known.isSubset(of: applied) {
      throw ReadError("Bright Lights on the Mac has not opened its database since an update. Open Bright Lights on the mini, then try again.")
    }
  }

  /// The vocabulary for the label check, or nil when it can't be read: an unreadable vocabulary skips the check and
  /// never blocks staging (jon-platform ADR-0007 Amd 2-D2). A helper older than the app still fails, as every tool does.
  private static func stageVocabulary(path: String) throws -> PlaceVocabulary? {
    var configuration = Configuration()
    configuration.readonly = true
    guard let queue = try? DatabaseQueue(path: path, configuration: configuration) else { return nil }
    return try queue.read { db in
      try checkMigrations(in: db)
      guard let household = try? household(in: db) else { return nil }
      return try? PlaceVocabulary.read(householdID: household.id, in: db)
    }
  }

  // M7 S2 pins same-title replacement to one hour; the window lets a chat correct a fresh set without duplicating it.
  private static let replacementWindow: TimeInterval = 60 * 60

  private static func removeRecentReplacement(for title: String, except stagedURL: URL, in inbox: HandoffInbox, now: Date) throws {
    for item in try inbox.list() where item.url.standardizedFileURL != stagedURL.standardizedFileURL {
      guard now.timeIntervalSince(item.stagedAt) >= 0, now.timeIntervalSince(item.stagedAt) <= replacementWindow,
        let previous = try? BLPlacesContract.decode(inbox.read(item)), previous.title == title else { continue }
      try FileManager.default.removeItem(at: item.url)
    }
  }

  private static func household(in db: Database) throws -> Household {
    let households = try Household.fetchAll(db)
    guard let household = households.first else {
      throw ReadError("Bright Lights has not synced a household on the Mac yet.")
    }
    // The app converges duplicate households at launch, choosing by sharing state from CloudKit metadata the helper
    // doesn't read. More than one row means it hasn't yet, so say so rather than guess which one it keeps.
    guard households.count == 1 else {
      throw ReadError("Bright Lights on the Mac is still merging households. Open Bright Lights on the mini, then try again.")
    }
    return household
  }

  private static func findPlaces(_ input: FindPlacesInput, in db: Database, now: Date) throws -> MCPToolResult {
    let household = try household(in: db)
    let places = try Place.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let assignments = try PlaceLabelAssignment.fetchAll(db)
    let vocabulary = try PlaceVocabulary.read(householdID: household.id, in: db)
    let allLists = try PlaceList.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let entries = try PlaceListEntry.fetchAll(db)
    let memberships = PlaceListMembershipProjection.make(lists: allLists, entries: entries)
    var labelIDs: [UUID: Set<UUID>] = [:]
    for assignment in assignments { labelIDs[assignment.placeID, default: []].insert(assignment.labelID) }

    var selectedIDs = Set<UUID>()
    for request in input.labels ?? [] {
      let facet = try resolveFacet(request.facet, vocabulary: vocabulary)
      let candidates = facet.map { $0.labels } ?? (vocabulary.facets.flatMap(\.labels) + vocabulary.looseLabels)
      guard let label = candidates.first(where: { PlaceLabel.normalized($0.name) == PlaceLabel.normalized(request.label) }) else {
        let closest = LabelSuggestions.closestLabelID(to: request.label, in: candidates)
          .flatMap { id in candidates.first(where: { $0.id == id })?.name }
        throw ReadError("Unknown label \(request.label)\(closest.map { ". Closest match: \($0)." } ?? ".")")
      }
      selectedIDs.insert(label.id)
    }
    let selectedFacet: PlaceVocabulary.Facet?
    if let name = input.facet {
      guard let match = vocabulary.facets.first(where: { PlaceLabel.normalized($0.name) == PlaceLabel.normalized(name) }) else {
        throw ReadError("Unknown facet \(name). Call get_vocabulary to see the facets Bright Lights uses.")
      }
      selectedFacet = match
    } else { selectedFacet = nil }
    let choice: PlaceFilter.Standing
    switch input.standing {
    case "to_try": choice = .toTry
    case "tried": choice = .tried
    case "not_for_us": choice = .everything
    case nil: choice = .everything
    default: throw ReadError("Unknown standing. Use to_try, tried, or not_for_us.")
    }
    let kind: PlaceFilter.Kind
    if let raw = input.kind {
      guard let parsed = PlaceFilter.Kind(rawValue: raw) else { throw ReadError("Unknown kind \(raw).") }
      kind = parsed
    } else { kind = .all }
    let meal: PlaceFilter.MealChoice
    if let raw = input.meal {
      guard let parsed = PlaceFilter.MealChoice(rawValue: raw) else { throw ReadError("Unknown meal \(raw).") }
      meal = parsed
    } else { meal = .any }
    let openDay: PlaceFilter.OpenDay?
    if let raw = input.open_on {
      guard let parsed = PlaceFilter.OpenDay(storedValue: raw) else {
        throw ReadError("Unknown open_on day. Use today or a weekday name.")
      }
      openDay = parsed
    } else { openDay = nil }
    let list = input.list.flatMap { query in
      allLists.first { PlaceLabel.normalized($0.title) == PlaceLabel.normalized(query)
        || PlaceLabel.normalized(PlaceListShortName.value(for: $0)) == PlaceLabel.normalized(query) }
    }
    if input.list != nil, list == nil { throw ReadError("Unknown list \(input.list!). Call list_lists to see followed lists.") }
    let filter = PlaceFilter(kind: kind, meal: meal, standing: choice,
      includesNotForUs: input.standing == "not_for_us", listChoice: list.map { .list($0.id) } ?? .anyPlace,
      memberships: memberships, today: now, labels: PlaceLabelFilter(selectedIDs: selectedIDs),
      labelIDs: labelIDs, vocabulary: vocabulary, open: openDay)
    let filtered = places.filter { place in
      guard filter.includes(place) else { return false }
      if input.standing == "not_for_us", place.standing != .notForUs { return false }
      if input.not_yet == true { guard case .toTry = place.standing else { return false } }
      if let name = input.name, !PlaceLabel.normalized(place.name).contains(PlaceLabel.normalized(name)) { return false }
      if let facet = selectedFacet {
        let facetIDs = Set(facet.labels.map(\.id))
        let assigned = Set(labelIDs[place.id, default: []].compactMap { vocabulary.survivorIDs[$0] })
        if assigned.isDisjoint(with: facetIDs) { return false }
      }
      return true
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    let lastVisits = try PlaceVisit.fetchAll(db).reduce(into: [UUID: Date]()) { latest, visit in
      latest[visit.placeID] = max(latest[visit.placeID] ?? visit.day, visit.day)
    }
    let countByList = Dictionary(grouping: entries.filter { $0.leftOn == nil }, by: \.listID).mapValues(\.count)
    let neighborhoodFacet = vocabulary.facets.first(where: { $0.seedKey == .neighborhood })?.name
    let outputs = filtered.prefix(40).map { place -> PlaceOutput in
      let assigned = Set(labelIDs[place.id, default: []].compactMap { vocabulary.survivorIDs[$0] })
      let placeLabels = vocabulary.facets.flatMap { facet in
        facet.labels.filter { assigned.contains($0.id) }.map { PlaceLabelOutput(facet: facet.name, label: $0.name) }
      } + vocabulary.looseLabels.filter { assigned.contains($0.id) }.map { PlaceLabelOutput(facet: nil, label: $0.name) }
      let neighborhood = placeLabels.first { $0.facet != nil && $0.facet == neighborhoodFacet }?.label
      let placeMemberships = memberships[place.id, default: []]
      let standing = Self.standingWords(place.standing)
      let lastVisit = lastVisits[place.id].map(Self.dateOnly)
      return PlaceOutput(name: place.name, address: place.address, neighborhood: neighborhood,
        kind: place.kind.rawValue,
        meals: BrightLightsSchema.Meal.allCases.filter(place.meals.values.contains).map(\.rawValue), standing: standing, website: place.websiteURL,
        labels: placeLabels, lists: placeMemberships.map { PlaceListOutput(list: $0.list.title, rank: $0.rank, of: countByList[$0.list.id, default: 0]) },
        last_visit: lastVisit, season: Self.season(place.when),
        hours: place.hours.map { hours in
          Weekday.allCases.map { weekday in PlaceHoursDayOutput(day: weekday.label, display: hours.hours[weekday].display) }
        },
        hours_source: place.hours?.source.rawValue,
        hours_source_url: place.hours?.sourceURL,
        hours_date: place.hours.map { Self.dateOnly($0.readAt) })
    }
    let note = filtered.count > outputs.count ? "Showing the first 40 of \(filtered.count) matches. Narrow the filter to see more." : nil
    return .json(PlacesResult(places: outputs, total: filtered.count, note: note))
  }

  private static func resolveFacet(_ name: String?, vocabulary: PlaceVocabulary) throws -> PlaceVocabulary.Facet? {
    guard let name else { return nil }
    guard let facet = vocabulary.facets.first(where: { PlaceLabel.normalized($0.name) == PlaceLabel.normalized(name) }) else {
      throw ReadError("Unknown facet \(name). Call get_vocabulary to see the facets Bright Lights uses.")
    }
    return facet
  }

  /// The check sheet's words, grouped: "to try", "to try · someday", "tried · our place", "not for us".
  static func standingWords(_ standing: PlaceStanding) -> String {
    switch standing {
    case .toTry(.normal): "to try"
    case .toTry: "to try · \(PlaceCardWords.standing(standing).lowercased())"
    case .tried(nil): "tried"
    case .tried: "tried · \(PlaceCardWords.standing(standing).lowercased())"
    case .notForUs: "not for us"
    }
  }

  private static func season(_ when: PlaceWhen) -> String? {
    switch when {
    case .always: nil
    case let .yearly(from, to): "\(from.month)/\(from.day)–\(to.month)/\(to.day)"
    case let .once(from, to): "\(dateOnly(from))–\(dateOnly(to))"
    }
  }
  private static func dateOnly(_ date: Date) -> String {
    let formatter = DateFormatter(); formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = TimeZone(identifier: "America/New_York"); formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
  }
  private static func decode<T: Decodable>(_ type: T.Type, from input: MCPValue) throws -> T {
    let data = try JSONEncoder().encode(input)
    return try JSONDecoder().decode(type, from: data)
  }
  private static func schema(_ properties: [String: MCPValue], required: [String]) -> MCPValue {
    .object(["type": .string("object"), "properties": .object(properties), "required": .array(required.map(MCPValue.string)), "additionalProperties": .bool(false)])
  }
  private static func tool(_ name: String, _ description: String, schema: MCPValue,
    handler: @escaping @Sendable (MCPValue) async throws -> MCPToolResult) -> MCPTool {
    MCPTool(name: name, description: description, inputSchema: schema,
      annotations: .init(readOnly: true, destructive: false, openWorld: false), handler: handler)
  }
}
