import ChatAccessKit
import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import MapKit
import LLMHandoffKit
import MapPlacesKit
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
  var several_lists: Bool?
  var open_on: String?
  var near: String?
  var within: Int?
}
private struct StayInput: Decodable, Sendable { var stay: String? }
private struct ListingsInput: Decodable, Sendable { var title: String?; var from: String?; var to: String?; var everything: Bool? }
private struct StayPlaceOutput: Encodable, Sendable {
  var name: String; var address: String?; var neighborhood: String?; var meal: String?; var visited: Bool
}
private struct StayBookingOutput: Encodable, Sendable {
  var title: String; var venue: String; var area: String; var room: String?; var time: String?
  /// "Cancelled" or "No longer listed", as the trip shows it.
  var warning: String?
}
private struct StayRunOutput: Encodable, Sendable {
  var title: String; var venue: String; var area: String; var room: String?; var opens: String; var runs_through: String?
  var warning: String?
}
private struct StayDayOutput: Encodable, Sendable {
  var date: String; var weekday: String; var booked: [StayBookingOutput]; var places: [StayPlaceOutput]
}
private struct StayOutput: Encodable, Sendable {
  var today: String; var stay: StayDetailsOutput?
  private enum CodingKeys: String, CodingKey { case today, stay }
  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(today, forKey: .today)
    if let stay { try container.encode(stay, forKey: .stay) } else { try container.encodeNil(forKey: .stay) }
  }
}
private struct StayDetailsOutput: Encodable, Sendable {
  var arrives: String; var departs: String?; var departure: String; var days: [StayDayOutput]
  var booked_runs: [StayRunOutput]; var undated: [StayPlaceOutput]
}
private struct ListingOutput: Encodable, Sendable {
  var title: String; var venue: String; var area: String; var room: String?; var date: String; var time: String?
  var runs_through: String?; var reaction: String?; var sold_out: Bool; var on_sale: String?; var ticket_url: String?
}
private struct ListingsResult: Encodable, Sendable { var listings: [ListingOutput]; var total: Int; var note: String? }
private struct WalkingTarget: Sendable { var id: UUID; var latitude: Double; var longitude: Double; var metres: Double }
private struct WalkingTimeResult: Sendable { var minutes: Int? }
private struct NearEcho: Encodable, Sendable {
  var kind: String; var name: String; var address: String?
  private enum CodingKeys: String, CodingKey { case kind = "as", name, address }
}
private struct NearbyPlacesResult: Encodable, Sendable {
  var near: NearEcho; var places: [PlaceOutput]; var total: Int; var note: String?
}
private struct MapSearchFailure: LocalizedError {
  var errorDescription: String?
  init(_ message: String) { errorDescription = message }
}
private struct PlaceOutputContext: Sendable {
  var vocabulary: PlaceVocabulary
  var labelIDs: [UUID: Set<UUID>]
  var memberships: [UUID: [PlaceListMembership]]
  var severalLists: [UUID: Int]
  var countByList: [UUID: Int]
  var lastVisits: [UUID: Date]
  var neighborhoodFacet: String?
}
private struct FindPlacesSelection: Sendable {
  var places: [Place]
  var allPlaces: [Place]
  var sources: [Source]
  var context: PlaceOutputContext
}
private struct ResolvedNear: Sendable {
  var latitude: Double
  var longitude: Double
  var kind: String
  var name: String
  var address: String?
}
private struct StagePlacesInput: Decodable, Sendable { var text: String }
private struct RefreshPlacesInput: Decodable, Sendable {
  var area: String?
  var list: String?
  var kind: String?
  var stay: String?
  var limit: Int?
}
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
private struct PlaceListOutput: Encodable, Sendable { var list: String; var rank: Int?; var of: Int; var mentions: Int?; var dishes: String? }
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
  var several_lists: Int?
  var last_visit: String?
  var season: String?
  var hours: [PlaceHoursDayOutput]?
  var hours_source: String?
  var hours_source_url: String?
  var hours_date: String?
  var status: String?
  var status_source: String?
  var status_date: String?
  var price: Int?
  var price_source: String?
  var price_date: String?
  var known_for: String?
  var known_for_source: String?
  var known_for_date: String?
  var ratings: [RefreshRatingOutput]
  var booking: String?
  var booking_url: String?
  var walk_minutes: Int?
  var walk_estimated: Bool?
}
private struct RefreshRatingOutput: Encodable, Sendable { var site: String; var value: Double; var scale: Double; var count: Int; var url: String; var date: String }
private struct PlaceHoursDayOutput: Encodable, Sendable { var day: String; var display: String }
private struct PlacesResult: Encodable, Sendable {
  var places: [PlaceOutput]
  var total: Int
  var note: String?
}
private struct RefreshCandidateOutput: Codable, Sendable {
  var ref: String
  var name: String
  var address: String?
  var website: String?
  var kind: String
  var stay: String?
  var stay_day: String?
  var known_now: [String]
  var declined: [DeclinedOutput]
  var why: String
  var look_for: [RefreshField]
}
private struct DeclinedOutput: Codable, Sendable { var field: String; var value: String }
private struct RefreshCandidatesResult: Codable, Sendable { var places: [RefreshCandidateOutput]; var total: Int; var waiting: Int }
private actor RefreshRequests {
  private var fields: [String: [RefreshField]] = [:]
  func record(_ places: [RefreshCandidateOutput]) {
    for place in places { fields[place.ref] = place.look_for }
  }
  func requested(_ refs: [String]) -> [String: [RefreshField]] {
    fields.filter { refs.contains($0.key) }
  }
}
private struct StageRefreshResult: Encodable, Sendable {
  var staged: String
  var next: String
  var ignored: [String]
  var replaced: Int
  var unanswered: [String]
}
private struct ListOutput: Encodable, Sendable {
  var title: String
  var short_name: String
  var publisher: String?
  var entries: Int
  var been: Int
  var of: Int
  var crowd: Bool
  var coverage: String?
}

private struct ReadError: LocalizedError {
  var errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

public enum BrightLightsMCPServer {
  private static let instructions = """
  Bright Lights follows Jon and Wendy's NYC places and shows, naming places by name and address. Tools: get_vocabulary, find_places, list_lists, stage_places, places_to_refresh, stage_place_updates, get_stay, find_listings.

  Call get_vocabulary first for labels. For a refresh, call places_to_refresh, look each place up, call stage_place_updates without asking, then offer the next batch. If staging fails, print BL-REFRESH v1 on a line followed by the same JSON. Use existing labels; invent no facets. Give each suggested place a reason. Never use generated, stock, or search-result images. Call stage_places instead of printing the set.

  For a named show, use find_listings with title; never guess its month. Calendar events are absent from get_stay. For festival shows use the room for find_places near. Call get_stay first for anything about a stay or a day. Use find_places with near for walking times; never guess them, and say when a time is estimated. For a given day, pass open_on; unknown hours are not closed, so say to check whether a place is open. Answers are text. Nothing is pinned from chat; Jon pins in the app. For places on several of our lists, call find_places with several_lists: true, adding not_yet: true for untried ones; they come back most lists first.

  Stage one complete BL-PLACES v1 text. Example:
  BL-PLACES v1
  {"title":"Sichuan in Flushing","places":[{"name":"Invented Pepper Bowl","area":"Flushing","address":"12 Example Street, Queens, NY","website":"https://example.test/pepper-bowl","why":"Its hand-pulled noodles and chile oil fit the Sichuan dinner we are looking for.","labels":[{"facet":"Cuisine","label":"Sichuan"}]}]}

  Use images only from the place's site or a published page you read; include both image_url and image_page. Use an existing label whenever one fits, and send a new label only when none does. Jon reviews staged sets in Bright Lights → Places → From Chat. If a new label means an existing one, stage the corrected set again. find_places includes published opening hours when known. Hours come from the place's website and can be wrong; unknown isn't closed, and say when a day is unknown. Use open_on with today or a weekday name to filter by the day. If a read fails or times out, say so rather than guess. If staging fails or times out, print the complete BL-PLACES text so Jon can paste it into Bright Lights.

  To stage a discussion, such as a Reddit thread, as a crowd list, add `source` with `url`: the thread's own URL (…/comments/…, not a share link, even if you read an archived copy), `publisher`: where it was posted, such as r/FoodNYC, and `coverage`: "whole" if you read every comment, else "partial". On each place, `mentions` is how many different commenters you saw recommend it, counting everything you've read, never estimating what you haven't. Add up to 3 `quotes` in commenters' words (200 characters or fewer), each with its permalink only if you have it, and up to 8 `dishes` people say to order there, each with its own `mentions` only if you counted. Leave out jokes and places named only to be dismissed. Don't rank. Give each place its neighborhood as `area`, such as "Williamsburg" or "East Village", when the thread or you know it; the app searches Maps with it. A big thread can go in parts: each set with the same `source` adds to the same list, and staging it again only raises counts. If you can't read the thread, ask Jon to paste its text.
  """

  public static func make(
    home: URL = FileManager.default.homeDirectoryForCurrentUser,
    isDevelopment: Bool = false,
    databaseURL: URL? = nil,
    inboxURL: URL? = nil,
    now: @escaping @Sendable () -> Date = { Date() },
    placeSearch: MapPlaceSearchClient = .liveValue,
    walkingTimes: WalkingTimeClient = .live
  ) -> MCPServer {
    let refreshRequests = RefreshRequests()
    let path = databaseURL?.path ?? storeURL(home: home, isDevelopment: isDevelopment).path
    let read: @Sendable (@Sendable (Database) throws -> MCPToolResult) throws -> MCPToolResult = { operation in
      guard FileManager.default.fileExists(atPath: path) else {
        throw ReadError("Bright Lights on the mini hasn't written its chat snapshot yet. Open Bright Lights on the mini, then try again.")
      }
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
      tool("find_places", "Find places using optional filters. Filters combine with AND; labels within one facet are alternatives. `several_lists` is the place's position among places on two or more of our lists, most lists first. Filtering with `several_lists: true` keeps only those places, in that order.", schema: schema([
        "name": .object(["type": .string("string")]),
        "labels": .object(["type": .string("array"), "items": .object(["type": .string("object"), "properties": .object([
          "facet": .object(["type": .string("string")]), "label": .object(["type": .string("string")])
        ]), "required": .array([.string("label")]), "additionalProperties": .bool(false)])]),
        "facet": .object(["type": .string("string")]), "kind": .object(["type": .string("string"), "enum": .array(PlaceKind.allCases.map { .string($0.rawValue) })]),
        "meal": .object(["type": .string("string"), "enum": .array(BrightLightsSchema.Meal.allCases.map { .string($0.rawValue) })]),
        "standing": .object(["type": .string("string"), "enum": .array([.string("to_try"), .string("tried"), .string("not_for_us")])]),
        "list": .object(["type": .string("string")]), "not_yet": .object(["type": .string("boolean")]),
        "several_lists": .object(["type": .string("boolean"), "description": .string(
          "Only places on two or more of our lists, most lists first.")]),
        "open_on": .object(["type": .string("string"), "enum": .array([.string("today")] + Weekday.allCases.map { .string($0.label.lowercased()) })]),
        "near": .object(["type": .string("string"), "description": .string(
          "A place we have, a neighborhood, a venue (a booked listing's venue from get_stay), or a New York address. Adds walk_minutes and sorts by them.")]),
        "within": .object(["type": .string("integer"), "minimum": .integer(1), "maximum": .integer(30),
          "description": .string("Walking minutes from near; 15 by default.")])
      ], required: [])) { input in
        let payload = try Self.decode(FindPlacesInput.self, from: input)
        guard payload.within.map({ (1...30).contains($0) }) ?? true else {
          throw ReadError("within must be from 1 to 30 walking minutes.")
        }
        let selection = try Self.readValue(path: path) { db in try Self.selectPlaces(payload, in: db, now: now()) }
        if let near = payload.near {
          return await Self.nearbyPlacesResult(selection, near: near, within: payload.within ?? 15,
            placeSearch: placeSearch, walkingTimes: walkingTimes)
        }
        let outputs = selection.places.prefix(40).map { Self.placeOutput($0, context: selection.context) }
        let note = selection.places.count > outputs.count
          ? "Showing the first 40 of \(selection.places.count) matches. Narrow the filter to see more." : nil
        return .json(PlacesResult(places: outputs, total: selection.places.count, note: note))
      },
      tool("get_stay", "Get the current or next stay, its booked shows and runs, and pinned places. A missing time means the show has no stated time. A warning means a booked show was cancelled or is no longer listed. Call first for stay or day questions. Calendar events are not included, so a missing show may still be on your calendar. For a festival show, pass its room to find_places’s near; otherwise pass the venue.",
        schema: schema(["stay": .object(["type": .string("string"),
          "description": .string("current, next, or a date (yyyy-MM-dd) within a stay. Default: the current stay, else the next.")])], required: [])) { input in
        let payload = try Self.decode(StayInput.self, from: input)
        return try read { db in try Self.getStay(payload, in: db, now: now()) }
      },
      tool("find_listings", "Find listings by date or title. To find a show by name, search by title and never guess its month. Title searches include all upcoming listings unless dates are given. Without title, find reacted listings; everything adds the rest of What's on. A missing time means no time was stated. Default window: the current stay, else the next, else two weeks from today.", schema: schema([
        "title": .object(["type": .string("string"), "description": .string("Words in the title or performers. Search without dates to find any upcoming show.")]),
        "from": .object(["type": .string("string"), "description": .string("First day, yyyy-MM-dd.")]),
        "to": .object(["type": .string("string"), "description": .string("Last day, yyyy-MM-dd, inclusive. At most 62 days without a title.")]),
        "everything": .object(["type": .string("boolean"), "description": .string("Include listings with no reaction.")])
      ], required: [])) { input in
        let payload = try Self.decode(ListingsInput.self, from: input)
        return try read { db in try Self.findListings(payload, in: db, now: now()) }
      },
      tool("list_lists", "List followed place lists with their current score.", schema: schema([:], required: [])) { _ in
        try read { db in
          let household = try Self.household(in: db)
          let allLists = try PlaceList.where { $0.householdID.eq(household.id) }.fetchAll(db)
          let lists = PlaceListSurvivors.uniqueLists(allLists)
          let entries = try PlaceListEntry.fetchAll(db)
          let entriesByList = PlaceListSurvivors.entriesBySurvivor(lists: allLists, entries: entries)
          let places = try Place.fetchAll(db)
          let projection = lists.map { list in
            let rows = entriesByList[list.id, default: []]
            let score = PlaceListProjection(entries: rows, places: places).score
            return ListOutput(title: list.title, short_name: PlaceListShortName.value(for: list), publisher: list.publisher,
              entries: score.total, been: score.been, of: score.total,
              crowd: rows.contains { $0.mentions != nil }, coverage: list.coverage?.rawValue)
          }
          return .json(projection.sorted { NameOrder.areInIncreasingOrder($0.title, $1.title) })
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
        },
      tool("places_to_refresh", "Read places due for a refresh. Optional filters: area, list, kind, stay (next or a stay date), and limit (up to 25).", schema: schema([
        "area": .object(["type": .string("string")]), "list": .object(["type": .string("string")]),
        "kind": .object(["type": .string("string"), "enum": .array(PlaceKind.allCases.map { .string($0.rawValue) })]),
        "stay": .object(["type": .string("string")]), "limit": .object(["type": .string("integer"), "minimum": .integer(1), "maximum": .integer(25)])
      ], required: [])) { input in
        let payload = try Self.decode(RefreshPlacesInput.self, from: input)
        let destination = inboxURL ?? (try? ChatAccessHelperFolder.existing(containerIdentifier: "iCloud.com.jonphillips.BrightLights", isDevelopment: isDevelopment, home: home).inboxURL)
        let waiting = destination.map(Self.waitingRefs(in:)) ?? []
        let result = try read { db in try Self.placesToRefresh(payload, in: db, now: now(), waiting: waiting) }
        let response = try JSONDecoder().decode(RefreshCandidatesResult.self, from: Data(result.content[0].text.utf8))
        await refreshRequests.record(response.places)
        return result
      },
      MCPTool(name: "stage_place_updates", description: "Stage what you found for places from places_to_refresh. Jon reviews it in the app, so call it without asking first. Leave out a field to change nothing; nothing can be cleared.",
        inputSchema: refreshSchema(),
        annotations: .init(readOnly: false, destructive: false, openWorld: false)) { input in
          _ = try read { _ in .json(true) }
          let rawRows: MCPValue
          if case let .array(rows) = input.objectValue?["places"] {
            rawRows = .array(rows.map { row in
              guard var object = row.objectValue else { return row }
              object.removeValue(forKey: "nothing_found")
              return .object(object)
            })
          } else { rawRows = .null }
          let fileInput = MCPValue.object(["places": rawRows])
          let data = try JSONEncoder().encode(fileInput)
          let json = String(decoding: data, as: UTF8.self)
          let inspected = BLRefreshContract.inspectJSON(json)
          var problems = inspected.problems
          let rawPlaces = input.objectValue?["places"]
          if case let .array(rows) = rawPlaces {
            let result = try read { db in
              var resolutionProblems: [String] = []
              let household = try Self.household(in: db)
              let places = try Place.where { $0.householdID.eq(household.id) }.fetchAll(db)
              for row in rows {
                guard let object = row.objectValue, let ref = object["ref"]?.stringValue else { continue }
                do {
                  let place = try PlaceRefreshQueue.resolve(ref, in: places)
                  if let name = object["name"]?.stringValue, !BLRefreshContract.validateName(name, matches: place.name) {
                    resolutionProblems.append("place \(ref): name '\(name)' does not match '\(place.name)'.")
                  }
                } catch { resolutionProblems.append(error.localizedDescription) }
              }
              return .json(resolutionProblems)
            }
            problems += try JSONDecoder().decode([String].self, from: Data(result.content[0].text.utf8))
          }
          guard problems.isEmpty, let contract = inspected.contract else {
            throw BLRefreshContract.ContractError(problems.joined(separator: "\n"))
          }
          let refs = contract.places.map(\.ref)
          let requested = await refreshRequests.requested(refs)
          let dueResult = try read { db in
            let household = try Self.household(in: db)
            let candidates = try Self.refreshCandidates(household: household, in: db, now: now())
            var fields: [String: [RefreshField]] = [:]
            for candidate in candidates where refs.contains(candidate.ref) {
              fields[candidate.ref] = PlaceRefreshQueue.lookFor(candidate, now: now())
            }
            return .json(fields)
          }
          let fallback = try JSONDecoder().decode([String: [RefreshField]].self, from: Data(dueResult.content[0].text.utf8))
          let dueFields = fallback.merging(requested) { _, requested in requested }
          let unanswered = contract.places.compactMap { place -> String? in
            let missing = (dueFields[place.ref] ?? []).filter { !place.searchedFields.contains($0) }
            return missing.isEmpty ? nil : "\(place.ref): \(missing.map(\.rawValue).joined(separator: ", "))"
          }
          var fileObject = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
          if var rows = fileObject["places"] as? [[String: Any]] {
            for index in rows.indices where contract.places[index].foundFields.isEmpty {
              rows[index]["nothing_found"] = true
            }
            fileObject["places"] = rows
          }
          let fileData = try JSONSerialization.data(withJSONObject: fileObject, options: [.sortedKeys])
          let fileJSON = String(decoding: fileData, as: UTF8.self)
          let destination: URL
          if let inboxURL { destination = inboxURL }
          else {
            let folder = try ChatAccessHelperFolder.existing(containerIdentifier: "iCloud.com.jonphillips.BrightLights",
              isDevelopment: isDevelopment, home: home)
            guard FileManager.default.fileExists(atPath: folder.inboxURL.path) else {
              throw ReadError("The Bright Lights Chat Access inbox is missing. Open Bright Lights on the mini once, then try again.")
            }
            destination = folder.inboxURL
          }
          let stagedAt = now()
          let inbox = HandoffInbox(root: destination, fileExtension: "blrefresh")
          let staged = try inbox.stage("BL-REFRESH v1\n" + fileJSON, slug: "Refresh \(Self.dateOnly(stagedAt)) \(contract.places.count)", now: stagedAt)
          let replaced = Self.removeRefreshReplacements(for: Set(contract.places.map(\.ref)), except: staged.url, in: inbox, now: stagedAt)
          let emptyCount = contract.places.filter { $0.foundFields.isEmpty }.count
          return .json(StageRefreshResult(staged: "\(contract.places.count) places · \(emptyCount) nothing found",
            next: "Jon reviews them in Bright Lights → Places → From Chat. Offer the next batch.",
            ignored: Self.ignoredRefreshKeys(input), replaced: replaced, unanswered: unanswered))
        }
    ])
  }

  public static func storeURL(home: URL, isDevelopment: Bool) -> URL {
    BrightLightsStorage.chatSnapshotURL(home: home, isDebug: isDevelopment)
  }

  private static func checkMigrations(in db: Database) throws {
    let migrator = BrightLightsDatabaseMigrations.makeMigrator()
    let applied = try migrator.appliedIdentifiers(db)
    let known = Set(migrator.migrations)
    if !applied.isSubset(of: known) {
      throw ReadError("Bright Lights on the mini is newer than its chat helper. Run scripts/install-bright-lights in the bright-lights checkout on the mini.")
    }
    if !known.isSubset(of: applied) {
      throw ReadError("Bright Lights on the mini is older than its chat helper, or hasn't run since an update. Run scripts/install-bright-lights in the bright-lights checkout on the mini; it installs the app and reopens it.")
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

  private static func waitingRefs(in root: URL) -> Set<String> {
    let inbox = HandoffInbox(root: root, fileExtension: "blrefresh")
    return Set(((try? inbox.list()) ?? []).flatMap { item in
      ((try? inbox.read(item)).flatMap { try? BLRefreshContract.decode($0) })?.places.map(\.ref) ?? []
    })
  }

  /// The new set is already staged, so a file that can't be removed stays for Jon rather than failing the call.
  private static func removeRefreshReplacements(for refs: Set<String>, except stagedURL: URL, in inbox: HandoffInbox, now: Date) -> Int {
    var count = 0
    for item in (try? inbox.list()) ?? [] where item.url.standardizedFileURL != stagedURL.standardizedFileURL {
      guard (0...replacementWindow).contains(now.timeIntervalSince(item.stagedAt)),
        let previous = (try? inbox.read(item)).flatMap({ try? BLRefreshContract.decode($0) }),
        Set(previous.places.map(\.ref)).isSubset(of: refs),
        (try? FileManager.default.removeItem(at: item.url)) != nil else { continue }
      count += 1
    }
    return count
  }

  private static func ignoredRefreshKeys(_ input: MCPValue) -> [String] {
    guard case let .array(rows) = input.objectValue?["places"] else { return [] }
    let schema = refreshSchema()
    var ignored: [String] = (input.objectValue?.keys.filter { $0 != "places" }.sorted() ?? []).map { "set: \($0)" }
    func inspect(_ value: MCPValue, schema: MCPValue, ref: String, path: String) {
      if case let .array(items) = value {
        guard let itemSchema = schema.objectValue?["items"] else { return }
        for item in items { inspect(item, schema: itemSchema, ref: ref, path: path) }
        return
      }
      guard let object = value.objectValue,
        let properties = schema.objectValue?["properties"]?.objectValue else { return }
      for key in object.keys.sorted() {
        let childPath = path.isEmpty ? key : "\(path).\(key)"
        guard let childSchema = properties[key] else { ignored.append("\(ref): \(childPath)"); continue }
        if let child = object[key] { inspect(child, schema: childSchema, ref: ref, path: childPath) }
      }
    }
    guard let placeArraySchema = schema.objectValue?["properties"]?.objectValue?["places"],
      let placeSchema = placeArraySchema.objectValue?["items"] else { return ignored }
    for row in rows { inspect(row, schema: placeSchema, ref: row.objectValue?["ref"]?.stringValue ?? "?", path: "") }
    return ignored
  }

  private static func refreshSchema() -> MCPValue {
    func field(_ type: String, _ description: String, _ extra: [String: MCPValue] = [:]) -> MCPValue {
      .object(extra.merging(["type": .string(type), "description": .string(description)]) { _, new in new })
    }
    func object(_ description: String, _ properties: [String: MCPValue], _ required: [String]) -> MCPValue {
      .object(["type": .string("object"), "description": .string(description), "properties": .object(properties),
        "required": .array(required.map(MCPValue.string))])
    }
    let source = field("string", "HTTPS page. Prefer the place's own site or booking page; use an aggregator only if those say nothing.")
    func quote(_ max: Int) -> MCPValue { field("string", "Required words from the page.", ["minLength": .integer(1), "maxLength": .integer(max)]) }
    func finding(_ value: MCPValue, _ description: String, quoteRequired: Bool) -> MCPValue {
      object(description, ["value": value, "source": source, "quote": quote(300)], quoteRequired ? ["value", "source", "quote"] : ["value", "source"])
    }
    let rule = object("A flat booking rule; never infer a rule from a calendar.", [
      "kind": field("string", "Rule kind.", ["enum": .array(["days_ahead", "same_day_months_ahead", "monthly", "fixed", "any_time", "no_reservations"].map(MCPValue.string))]),
      "days": field("integer", "Required for days_ahead.", ["minimum": .integer(0), "maximum": .integer(365)]),
      "months": field("integer", "Required for same_day_months_ahead.", ["minimum": .integer(1), "maximum": .integer(12)]),
      "day_of_month": field("integer", "Required for monthly.", ["minimum": .integer(1), "maximum": .integer(31)]),
      "months_ahead": field("integer", "Required for monthly.", ["minimum": .integer(0), "maximum": .integer(12)]),
      "time": field("string", "Optional local release time HH:mm for days_ahead, same_day_months_ahead, or monthly."),
      "at": field("string", "Required for fixed: local YYYY-MM-DDTHH:mm.")], ["kind"])
    let rating = object("Rating and count as printed on its page.", ["site": field("string", "Rating site."), "value": field("number", "Rating value, from zero through scale.", ["minimum": .integer(0)]), "scale": field("number", "Positive rating scale.", ["exclusiveMinimum": .integer(0)]), "count": field("integer", "Number of ratings.", ["minimum": .integer(0)]), "url": source], ["site", "value", "scale", "count", "url"])
    let place = object("A place returned by places_to_refresh.", [
      "ref": field("string", "Reference returned by places_to_refresh.", ["minLength": .integer(1)]), "name": field("string", "Matching place name.", ["minLength": .integer(1)]),
      "status": finding(field("string", "Closed means closed for good.", ["enum": .array(["open", "temporarily_closed", "closed"].map(MCPValue.string))]), "Status from a page; don't guess.", quoteRequired: true),
      "hours": object("Published hours; never guess.", ["lines": field("array", "Days, then 24-hour ranges or closed: Tu-Th 17:30-22:00; Fr 12:00-15:00, 17:30-23:00; Mo closed; Sa 18:00-02:00 past midnight. A day can appear on more than one line. Leave out a day the page doesn't give.", ["items": field("string", "One hours line."), "minItems": .integer(1)]), "source": source, "quote": field("string", "Copy every hours line the page prints, not only the first.", ["minLength": .integer(1), "maxLength": .integer(600)])], ["lines", "source", "quote"]),
      "website": finding(field("string", "HTTPS website URL."), "Official website.", quoteRequired: false),
      "price": finding(field("integer", "Price level 1–4.", ["minimum": .integer(1), "maximum": .integer(4)]), "Price level.", quoteRequired: true),
      "known_for": object("In your own words, at most two sentences.", ["value": field("string", "What the place is known for.", ["maxLength": .integer(300)]), "dishes": field("array", "At most five dishes named by the menu or reviews.", ["items": field("string", "Dish name."), "maxItems": .integer(5)]), "source": source], ["value", "source"]),
      "ratings": field("array", "Ratings as printed with counts.", ["items": rating, "maxItems": .integer(6)]),
      "menu": object("Menu link.", ["url": source], ["url"]),
      "booking": object("Booking rule from an explicit statement.", ["rule": rule, "url": field("string", "Optional HTTPS booking link."), "source": source, "quote": quote(300)], ["rule", "source", "quote"]),
      "not_found": field("array", "Fields you looked for and could not establish. Omit fields you did not look for.",
        ["items": field("string", "A field without a reliable finding.",
          ["enum": .array(RefreshField.allCases.map { .string($0.rawValue) })])]),
      "note": field("string", "A note for Jon about disagreements or other context.", ["maxLength": .integer(300)])], ["ref", "name"])
    return object("Places to stage.", ["places": field("array", "1–25 places.", ["items": place, "minItems": .integer(1), "maxItems": .integer(25)])], ["places"])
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

  private static func selectPlaces(_ input: FindPlacesInput, in db: Database, now: Date) throws -> FindPlacesSelection {
    let household = try household(in: db)
    let places = try Place.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let sources = try Source.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let assignments = try PlaceLabelAssignment.fetchAll(db)
    let vocabulary = try PlaceVocabulary.read(householdID: household.id, in: db)
    let allLists = try PlaceList.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let uniqueLists = PlaceListSurvivors.uniqueLists(allLists)
    let entries = try PlaceListEntry.fetchAll(db)
    let memberships = PlaceListMembershipProjection.make(lists: allLists, entries: entries)
    let severalLists = Dictionary(uniqueKeysWithValues:
      PlaceListTally.make(lists: allLists, entries: entries, places: places).enumerated().map { ($0.element.id, $0.offset + 1) })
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
      uniqueLists.first { PlaceLabel.normalized($0.title) == PlaceLabel.normalized(query)
        || PlaceLabel.normalized(PlaceListShortName.value(for: $0)) == PlaceLabel.normalized(query) }
    }
    if input.list != nil, list == nil { throw ReadError("Unknown list \(input.list!). Call list_lists to see followed lists.") }
    let queryStandings: Set<PlaceQueryStanding>
    let screenStanding: PlaceFilter.Standing
    switch input.standing {
    case "to_try": queryStandings = [.toTry]; screenStanding = .toTry
    case "tried": queryStandings = [.tried]; screenStanding = .tried
    case "not_for_us": queryStandings = [.notForUs]; screenStanding = .everything
    case nil: queryStandings = [.toTry, .tried]; screenStanding = .everything
    default: throw ReadError("Unknown standing. Use to_try, tried, or not_for_us.")
    }
    let query = PlaceQuery(labelIDs: selectedIDs, kinds: kind.placeKind.map { [$0] } ?? [],
      meals: kind == .food ? (meal.meal.map { [$0] } ?? []) : [], standings: queryStandings,
      listIDs: list.map { [$0.id] } ?? [], text: input.name)
    let queryContext = PlaceQueryContext(vocabulary: vocabulary, labelIDs: labelIDs, memberships: memberships,
      lists: uniqueLists)
    let resolvedQuery: ResolvedPlaceQuery
    guard case let .resolved(resolved) = query.resolve(in: queryContext) else {
      throw ReadError("A selected label or list no longer exists.")
    }
    resolvedQuery = resolved
    let filter = PlaceFilter(kind: kind, meal: meal, standing: screenStanding,
      memberships: memberships, lists: uniqueLists, today: now, open: openDay)
    let filtered = places.filter { place in
      guard filter.passesScreenChoices(place), resolvedQuery.includes(place, context: queryContext) else { return false }
      if input.not_yet == true { guard case .toTry = place.standing else { return false } }
      if input.several_lists == true, severalLists[place.id] == nil { return false }
      if let facet = selectedFacet {
        let facetIDs = Set(facet.labels.map(\.id))
        let assigned = Set(labelIDs[place.id, default: []].compactMap { vocabulary.survivorIDs[$0] })
        if assigned.isDisjoint(with: facetIDs) { return false }
      }
      return true
    }.sorted { lhs, rhs in
      if input.several_lists == true { return severalLists[lhs.id, default: .max] < severalLists[rhs.id, default: .max] }
      return NameOrder.areInIncreasingOrder(lhs.name, rhs.name)
    }
    let lastVisits = try PlaceVisit.fetchAll(db).reduce(into: [UUID: Date]()) { latest, visit in
      latest[visit.placeID] = max(latest[visit.placeID] ?? visit.day, visit.day)
    }
    let entriesByList = PlaceListSurvivors.entriesBySurvivor(lists: allLists, entries: entries)
    let countByList = entriesByList.mapValues { $0.filter { $0.leftOn == nil }.count }
    let neighborhoodFacet = vocabulary.facets.first(where: { $0.seedKey == .neighborhood })?.name
    return FindPlacesSelection(places: filtered, allPlaces: places, sources: sources, context: PlaceOutputContext(
      vocabulary: vocabulary, labelIDs: labelIDs, memberships: memberships, severalLists: severalLists, countByList: countByList,
      lastVisits: lastVisits, neighborhoodFacet: neighborhoodFacet))
  }

  private static func placeOutput(_ place: Place, context: PlaceOutputContext, walking: (Int, Bool)? = nil) -> PlaceOutput {
    let vocabulary = context.vocabulary
    let assigned = Set(context.labelIDs[place.id, default: []].compactMap { vocabulary.survivorIDs[$0] })
    let placeLabels = vocabulary.facets.flatMap { facet in
      facet.labels.filter { assigned.contains($0.id) }.map { PlaceLabelOutput(facet: facet.name, label: $0.name) }
    } + vocabulary.looseLabels.filter { assigned.contains($0.id) }.map { PlaceLabelOutput(facet: nil, label: $0.name) }
    let neighborhood = placeLabels.first { $0.facet != nil && $0.facet == context.neighborhoodFacet }?.label
    let placeMemberships = context.memberships[place.id, default: []]
    return PlaceOutput(name: place.name, address: place.address, neighborhood: neighborhood, kind: place.kind.rawValue,
      meals: BrightLightsSchema.Meal.allCases.filter(place.meals.values.contains).map(\.rawValue),
      standing: standingWords(place.standing), website: place.websiteURL, labels: placeLabels,
      lists: placeMemberships.map { PlaceListOutput(list: $0.list.title, rank: $0.rank, of: context.countByList[$0.list.id, default: 0],
        mentions: $0.mentions, dishes: $0.dishes) },
      several_lists: context.severalLists[place.id],
      last_visit: context.lastVisits[place.id].map(dateOnly), season: season(place.when),
      hours: place.hours.map { hours in Weekday.allCases.map { PlaceHoursDayOutput(day: $0.label, display: hours.hours[$0].display) } },
      hours_source: place.hours?.source.rawValue, hours_source_url: place.hours?.sourceURL,
      hours_date: place.hours.map { dateOnly($0.readAt) }, status: place.facts.businessStatus.map(statusWord),
      status_source: place.facts.dossier.sources.businessStatus.map { sourceHost($0.url) },
      status_date: place.facts.dossier.sources.businessStatus.map { dateOnly($0.at) }, price: place.facts.priceLevel,
      price_source: place.facts.dossier.sources.priceLevel.map { sourceHost($0.url) },
      price_date: place.facts.dossier.sources.priceLevel.map { dateOnly($0.at) }, known_for: place.facts.dossier.knownFor?.value,
      known_for_source: place.facts.dossier.knownFor.map { sourceHost($0.source.url) },
      known_for_date: place.facts.dossier.knownFor.map { dateOnly($0.source.at) },
      ratings: place.facts.dossier.ratings.map { RefreshRatingOutput(site: $0.site, value: $0.value, scale: $0.scale,
        count: $0.count, url: $0.url, date: dateOnly($0.seenAt)) },
      booking: place.facts.bookingWindow?.rule.summary, booking_url: place.facts.bookingURL,
      walk_minutes: walking?.0, walk_estimated: walking?.1)
  }

  private static func getStay(_ input: StayInput, in db: Database, now: Date) throws -> MCPToolResult {
    let household = try household(in: db)
    let calendar = newYorkCalendar()
    let stays = try Stay.where { $0.householdID.eq(household.id) }.fetchAll(db).sorted { $0.arrivesOn < $1.arrivesOn }
    let today = calendar.startOfDay(for: now)
    let current = WhatsOnProjection.currentStay(in: stays, now: now, calendar: calendar)
    let next = stays.first { calendar.startOfDay(for: $0.arrivesOn) > today }
    let selected: Stay?
    if let requested = input.stay {
      switch requested.lowercased() {
      case "current": selected = current
      case "next": selected = next
      default:
        guard let date = parseDate(requested) else { throw ReadError("Use current, next, or a date (yyyy-MM-dd) within a stay.") }
        selected = stays.first { $0.dayRange(calendar: calendar).contains(calendar.startOfDay(for: date)) }
      }
    } else { selected = current ?? next }
    let todayText = "\(dateOnly(today)) \(weekday(today, calendar: calendar))"
    guard let selected else { return .json(StayOutput(today: todayText, stay: nil)) }
    let places = try Place.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let planItems = try StayPlanItem.fetchAll(db)
    let visits = try PlaceVisit.fetchAll(db)
    let listings = try Listing.fetchAll(db)
    let sources = try Source.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let reactions = try Reaction.fetchAll(db)
    let projection = StayPlanProjection(stay: selected, stays: stays, places: places, planItems: planItems, visits: visits,
      listings: listings, sources: sources, reactions: reactions, now: now, calendar: calendar)
    let sourceByID = Dictionary(sources.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    func placeOutput(_ item: StayPlanPlace) -> StayPlaceOutput {
      let neighborhood = item.place.latitude.isFinite && item.place.longitude.isFinite
        ? NYCNeighborhoods.name(at: item.place.latitude, longitude: item.place.longitude) : nil
      return StayPlaceOutput(name: item.place.name, address: item.place.address, neighborhood: neighborhood,
        meal: item.item.meal?.rawValue, visited: item.visit != nil)
    }
    func bookingOutput(_ item: WhatsOnItem) -> StayBookingOutput {
      StayBookingOutput(title: item.listing.title, venue: item.sourceName, area: sourceByID[item.listing.sourceID]?.area ?? "", room: item.listing.room,
        time: listingTime(item.listing), warning: item.badge)
    }
    let bookedRuns = projection.running.filter { $0.reaction?.kind == .booked }.map { item in
      StayRunOutput(title: item.listing.title, venue: item.sourceName, area: sourceByID[item.listing.sourceID]?.area ?? "",
        room: item.listing.room, opens: dateOnly(item.listing.startsAt), runs_through: item.listing.closesAt.map(dateOnly),
        warning: item.listing.status == .soldOut ? nil : item.badge)
    }
    let days = projection.days.map { day in StayDayOutput(date: dateOnly(day.date), weekday: weekday(day.date, calendar: calendar),
      booked: day.bookings.map(bookingOutput), places: day.places.map(placeOutput)) }
    let departureDate: Date?
    if case let .booked(date) = selected.departure { departureDate = date }
    else if case let .tentative(date) = selected.departure { departureDate = date }
    else { departureDate = nil }
    return .json(StayOutput(today: todayText, stay: StayDetailsOutput(arrives: dateOnly(selected.arrivesOn),
      departs: departureDate.map(dateOnly), departure: selected.departureKind.rawValue, days: days,
      booked_runs: bookedRuns, undated: projection.thisStay.map(placeOutput))))
  }

  private static func findListings(_ input: ListingsInput, in db: Database, now: Date) throws -> MCPToolResult {
    let household = try household(in: db)
    let calendar = newYorkCalendar()
    let today = calendar.startOfDay(for: now)
    let stays = try Stay.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let current = WhatsOnProjection.currentStay(in: stays, now: now, calendar: calendar)
    let next = stays.filter { calendar.startOfDay(for: $0.arrivesOn) > today }.min { $0.arrivesOn < $1.arrivesOn }
    let defaultStart = current?.arrivesOn ?? next?.arrivesOn ?? today
    let defaultEnd: Date = {
      if let current { return StayRules.departureDate(current.departure, arrival: current.arrivesOn, calendar: calendar) }
      if let next { return StayRules.departureDate(next.departure, arrival: next.arrivesOn, calendar: calendar) }
      return calendar.date(byAdding: .day, value: 13, to: today)!
    }()
    let title = input.title?.trimmingCharacters(in: .whitespacesAndNewlines)
    let hasTitle = title?.isEmpty == false
    let from = try input.from.map { value -> Date in
      guard let date = parseDate(value) else { throw ReadError("from must be a date in yyyy-MM-dd format.") }; return calendar.startOfDay(for: date)
    } ?? (hasTitle ? today : calendar.startOfDay(for: defaultStart))
    let to = try input.to.map { value -> Date in
      guard let date = parseDate(value) else { throw ReadError("to must be a date in yyyy-MM-dd format.") }; return calendar.startOfDay(for: date)
    } ?? (hasTitle ? Date.distantFuture : calendar.startOfDay(for: defaultEnd))
    guard to >= from else { throw ReadError("to must be on or after from.") }
    guard hasTitle || (calendar.dateComponents([.day], from: from, to: to).day ?? 0) < 62 else { throw ReadError("The listing window can't be longer than 62 days.") }
    let sources = try Source.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let sourceByID = Dictionary(sources.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let reactions = try Reaction.fetchAll(db)
    // What's on's own rule for a listing's reaction: the latest, ties broken by ID.
    let latest = Dictionary(grouping: reactions, by: \.listingID).compactMapValues(WhatsOnProjection.latestReaction(in:))
    func words(_ text: String) -> [String] {
      text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }
    let query = words(title ?? "")
    guard !hasTitle || !query.isEmpty else { throw ReadError("title needs at least one word.") }
    let listings = try Listing.canonical.fetchAll(db).map { $0.asAttending(latest[$0.id]) }.filter { listing in
      if hasTitle {
        let performers = (try? JSONDecoder().decode([String].self, from: Data(listing.performers.utf8))) ?? []
        let searchable = words(([listing.title] + performers).joined(separator: " "))
        guard query.allSatisfy({ searchable.contains($0) }) else { return false }
      }
      let starts = calendar.startOfDay(for: listing.startsAt)
      // A run that opened before the window and is still on inside it crosses, as it does in What's on.
      let overlaps = starts <= to && (starts >= from || listing.closesAt.map { calendar.startOfDay(for: $0) >= from } ?? false)
      return overlaps
        && (listing.status == .listed || listing.status == .soldOut)
        && WhatsOnProjection.isVisibleInWhatsOn(listing, reaction: latest[listing.id], now: now, calendar: calendar)
        && (hasTitle || input.everything == true || latest[listing.id]?.kind.isPicked == true)
    }.sorted { $0.startsAt < $1.startsAt }
    let allCount = listings.count
    let result = listings.prefix(60).map { listing -> ListingOutput in
      let source = sourceByID[listing.sourceID]
      return ListingOutput(title: listing.title, venue: source?.name ?? "Unknown venue", area: source?.area ?? "",
        room: listing.room, date: dateOnly(listing.startsAt), time: listingTime(listing),
        runs_through: listing.closesAt.map(dateOnly), reaction: latest[listing.id]?.kind.rawValue,
        sold_out: listing.status == .soldOut, on_sale: listing.onSaleAt.flatMap { $0 > now ? dateOnly($0) : nil }, ticket_url: listing.ticketURL)
    }
    return .json(ListingsResult(listings: result, total: allCount,
      note: allCount > result.count ? "Showing 60 of \(allCount). Narrow the date window." : nil))
  }

  private static func listingTime(_ listing: Listing) -> String? {
    guard case .performance = listing.time else { return nil }
    return timeOnly(listing.startsAt)
  }

  private static func nearbyPlacesResult(
    _ selection: FindPlacesSelection, near query: String, within: Int,
    placeSearch: MapPlaceSearchClient, walkingTimes: WalkingTimeClient
  ) async -> MCPToolResult {
    let origin: ResolvedNear
    do {
      origin = try await resolveNear(query, places: selection.allPlaces, sources: selection.sources,
        vocabulary: selection.context.vocabulary, placeSearch: placeSearch)
    } catch let error as MapSearchFailure {
      return .error("Apple Maps couldn't search New York: \(error.localizedDescription)")
    } catch {
      return .error(error.localizedDescription)
    }

    let originLocation = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
    let placesByID = Dictionary(uniqueKeysWithValues: selection.places.map { ($0.id, $0) })
    let inRadius = selection.places.compactMap { place -> WalkingTarget? in
      let metres = originLocation.distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude))
      guard metres <= Double(within * 90) else { return nil }
      return WalkingTarget(id: place.id, latitude: place.latitude, longitude: place.longitude, metres: metres)
    }.sorted { lhs, rhs in
      if lhs.metres != rhs.metres { return lhs.metres < rhs.metres }
      let lhsPlace = placesByID[lhs.id]
      let rhsPlace = placesByID[rhs.id]
      let order = NameOrder.compare(lhsPlace?.name ?? "", rhsPlace?.name ?? "")
      return order == .orderedSame ? lhs.id.uuidString < rhs.id.uuidString : order == .orderedAscending
    }
    let selected = Array(inRadius.prefix(25))
    let measured = await measure(selected, from: origin, client: walkingTimes)
    var estimatedAny = false
    let survived = selected.compactMap { target -> (Place, Int, Bool)? in
      guard let place = placesByID[target.id] else { return nil }
      let minutes: Int
      let estimated: Bool
      if let value = measured[target.id]?.minutes {
        minutes = value; estimated = false
      } else {
        minutes = Int(ceil(target.metres * 1.3 / 80)); estimated = true; estimatedAny = true
      }
      guard minutes <= within else { return nil }
      return (place, minutes, estimated)
    }.sorted { lhs, rhs in
      if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
      let order = NameOrder.compare(lhs.0.name, rhs.0.name)
      return order == .orderedSame ? lhs.0.id.uuidString < rhs.0.id.uuidString : order == .orderedAscending
    }
    let capped = Array(survived.prefix(40))
    var notes: [String] = []
    if inRadius.count > 25 { notes.append("Timed the 25 nearest of \(inRadius.count). Narrow the filter to see others.") }
    if estimatedAny { notes.append("Some walking times are estimates: Apple Maps didn't answer.") }
    let result = NearbyPlacesResult(near: NearEcho(kind: origin.kind, name: origin.name, address: origin.address),
      places: capped.map { placeOutput($0.0, context: selection.context, walking: ($0.1, $0.2)) },
      total: survived.count, note: notes.isEmpty ? nil : notes.joined(separator: " "))
    return .json(result)
  }

  private static func resolveNear(
    _ query: String, places: [Place], sources: [Source], vocabulary: PlaceVocabulary,
    placeSearch: MapPlaceSearchClient
  ) async throws -> ResolvedNear {
    let normalized = PlaceLabel.normalized(query)
    let exact = places.filter { PlaceLabel.normalized($0.name) == normalized }
    let contains = places.filter { PlaceLabel.normalized($0.name).contains(normalized) }
    if let place = exact.first ?? (contains.count == 1 ? contains.first : nil) {
      return ResolvedNear(latitude: place.latitude, longitude: place.longitude, kind: "place", name: place.name, address: place.address)
    }
    if contains.count > 1 {
      throw ReadError("Several places match \(query): \(contains.prefix(5).map(\.name).joined(separator: ", ")). Choose one.")
    }
    let neighborhoodLabels = vocabulary.facets.first { $0.seedKey == .neighborhood }?.labels ?? []
    let neighborhood = neighborhoodLabels.first { PlaceLabel.normalized($0.name) == normalized }?.name ?? query
    if let center = NYCNeighborhoods.center(named: neighborhood) {
      return ResolvedNear(latitude: center.latitude, longitude: center.longitude, kind: "neighborhood", name: center.name, address: nil)
    }
    let mapPlace: MapPlace?
    let kind: String
    if let source = sources.first(where: {
      ["venue", "presenter", "festival"].contains($0.type.lowercased())
        && PlaceLabel.normalized($0.name) == normalized
    }) {
      kind = "venue"
      do { mapPlace = try await placeSearch.searchPointsOfInterest("\(source.name) \(source.area)", .regions([PlaceSearchRegions.newYork])).first }
      catch { throw MapSearchFailure(error.localizedDescription) }
    } else {
      kind = "address"
      do { mapPlace = try await placeSearch.search(query, .regions([PlaceSearchRegions.newYork])).first }
      catch { throw MapSearchFailure(error.localizedDescription) }
    }
    guard let mapPlace else { throw ReadError("Couldn't place '\(query)' in New York. Give a street address or a place we have.") }
    return ResolvedNear(latitude: mapPlace.latitude, longitude: mapPlace.longitude, kind: kind,
      name: mapPlace.name, address: mapPlace.address)
  }

  private static func measure(_ targets: [WalkingTarget], from origin: ResolvedNear,
    client: WalkingTimeClient) async -> [UUID: WalkingTimeResult] {
    await withTaskGroup(of: (UUID, Int?).self, returning: [UUID: WalkingTimeResult].self) { group in
      var iterator = targets.makeIterator()
      for _ in 0..<min(4, targets.count) {
        if let target = iterator.next() {
          group.addTask { (target.id, await client.minutes(origin.latitude, origin.longitude, target.latitude, target.longitude)) }
        }
      }
      var results: [UUID: WalkingTimeResult] = [:]
      while let result = await group.next() {
        results[result.0] = WalkingTimeResult(minutes: result.1)
        if let target = iterator.next() {
          group.addTask { (target.id, await client.minutes(origin.latitude, origin.longitude, target.latitude, target.longitude)) }
        }
      }
      return results
    }
  }

  private static func readValue<Value: Sendable>(path: String,
    operation: @Sendable (Database) throws -> Value) throws -> Value {
    guard FileManager.default.fileExists(atPath: path) else {
      throw ReadError("Bright Lights on the mini hasn't written its chat snapshot yet. Open Bright Lights on the mini, then try again.")
    }
    var configuration = Configuration(); configuration.readonly = true
    let queue = try DatabaseQueue(path: path, configuration: configuration)
    return try queue.read { db in
      try checkMigrations(in: db)
      return try operation(db)
    }
  }

  private static func resolveFacet(_ name: String?, vocabulary: PlaceVocabulary) throws -> PlaceVocabulary.Facet? {
    guard let name else { return nil }
    guard let facet = vocabulary.facets.first(where: { PlaceLabel.normalized($0.name) == PlaceLabel.normalized(name) }) else {
      throw ReadError("Unknown facet \(name). Call get_vocabulary to see the facets Bright Lights uses.")
    }
    return facet
  }

  private static func refreshCandidates(household: Household, in db: Database, now: Date) throws -> [PlaceRefreshQueue.Candidate] {
    let places = try Place.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let stays = try Stay.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let stayByID = Dictionary(uniqueKeysWithValues: stays.map { ($0.id, $0) })
    let plan = try StayPlanItem.fetchAll(db).compactMap { item in
      stayByID[item.stayID].map { PlaceRefreshQueue.Plan(item: item, stay: $0) }
    }
    return PlaceRefreshQueue.due(places: places, plan: plan, now: now)
  }

  private static func placesToRefresh(_ input: RefreshPlacesInput, in db: Database, now: Date, waiting: Set<String>) throws -> MCPToolResult {
    let household = try household(in: db)
    let places = try Place.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let stays = try Stay.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let stayByID = Dictionary(uniqueKeysWithValues: stays.map { ($0.id, $0) })
    let plan = try StayPlanItem.fetchAll(db).compactMap { item in
      stayByID[item.stayID].map { PlaceRefreshQueue.Plan(item: item, stay: $0) }
    }
    let allLists = try PlaceList.where { $0.householdID.eq(household.id) }.fetchAll(db)
    let uniqueLists = PlaceListSurvivors.uniqueLists(allLists)
    let entries = try PlaceListEntry.fetchAll(db).filter { $0.leftOn == nil }
    let memberships = PlaceListMembershipProjection.make(lists: allLists, entries: entries)
    let assignments = try PlaceLabelAssignment.fetchAll(db)
    let vocabulary = try PlaceVocabulary.read(householdID: household.id, in: db)
    let neighborhoodFacet = vocabulary.facets.first(where: { $0.seedKey == .neighborhood })
    let neighborhoodIDs = Set(neighborhoodFacet?.labels.map(\.id) ?? [])
    let neighborhoodNames = Dictionary(uniqueKeysWithValues: (neighborhoodFacet?.labels ?? []).map { ($0.id, $0.name) })
    let placeNeighborhoods = Dictionary(grouping: assignments.filter { neighborhoodIDs.contains($0.labelID) }, by: \.placeID)
    let list: PlaceList?
    if let requested = input.list {
      guard let found = uniqueLists.first(where: {
        PlaceLabel.normalized($0.title) == PlaceLabel.normalized(requested)
          || PlaceLabel.normalized(PlaceListShortName.value(for: $0)) == PlaceLabel.normalized(requested)
      }) else { throw ReadError("Unknown list \(requested). Call list_lists to see followed lists.") }
      list = found
    } else { list = nil }
    let stayID: UUID?
    if let requested = input.stay {
      let calendar = newYorkCalendar()
      let today = calendar.startOfDay(for: now)
      if requested.lowercased() == "next" {
        stayID = stays.filter { $0.dayRange(calendar: calendar).upperBound >= today }
          .min { $0.arrivesOn < $1.arrivesOn }?.id
      } else if let date = Self.parseDate(requested) {
        stayID = stays.first(where: { $0.dayRange(calendar: calendar).contains(calendar.startOfDay(for: date)) })?.id
      } else { throw ReadError("Unknown stay \(requested). Use next or a date within a stay.") }
      guard stayID != nil else { return .json(RefreshCandidatesResult(places: [], total: 0, waiting: waiting.count)) }
    } else { stayID = nil }
    if let kind = input.kind, PlaceKind(rawValue: kind) == nil { throw ReadError("Unknown kind \(kind).") }
    let limit = min(max(input.limit ?? PlaceRefreshQueue.defaultLimit, 1), PlaceRefreshQueue.maximumLimit)
    let filteredPlaces = places.filter { place in
      if let kind = input.kind, place.kind.rawValue != kind { return false }
      if let list, !memberships[place.id, default: []].contains(where: { $0.list.id == list.id }) { return false }
      if let area = input.area {
        let normalized = PlaceLabel.normalized(area)
        let neighborhood = placeNeighborhoods[place.id, default: []].compactMap { neighborhoodNames[$0.labelID] }
        if !([place.address, place.name, place.websiteURL].compactMap { $0 }
          .contains(where: { PlaceLabel.normalized($0).contains(normalized) })
          || neighborhood.contains(where: { PlaceLabel.normalized($0).contains(normalized) })) { return false }
      }
      return true
    }
    let candidates = PlaceRefreshQueue.due(places: filteredPlaces, plan: plan, now: now,
      filter: stayID.map(PlaceRefreshQueue.Filter.stay), waitingRefs: waiting)
    let outputs = candidates.prefix(limit).map { candidate -> RefreshCandidateOutput in
      let place = candidate.place
      let facts = place.facts
      var known: [String] = []
      if let hours = place.hours {
        let source = hours.source == .hand ? "hand" : sourceHost(hours.sourceURL ?? place.websiteURL ?? "")
        known.append("hours: \(Weekday.allCases.map { "\($0.label) \(hours.hours[$0].display)" }.joined(separator: "; ")) · \(source), \(dateOnly(hours.readAt))")
      }
      if let status = facts.businessStatus, let source = facts.dossier.sources.businessStatus {
        known.append("status: \(Self.statusWord(status)) · \(sourceHost(source.url)), \(dateOnly(source.at))")
      }
      if let price = facts.priceLevel, let source = facts.dossier.sources.priceLevel { known.append("price: \(String(repeating: "$", count: price)) · \(sourceHost(source.url)), \(dateOnly(source.at))") }
      if let item = facts.dossier.knownFor { known.append("known for: \(item.value) · \(sourceHost(item.source.url)), \(dateOnly(item.source.at))") }
      for dish in facts.dossier.dishes { known.append("dish: \(dish.value) · \(sourceHost(dish.source.url)), \(dateOnly(dish.source.at))") }
      for rating in facts.dossier.ratings { known.append("rating: \(rating.site) \(rating.value) of \(rating.scale), \(rating.count) · \(sourceHost(rating.url)), \(dateOnly(rating.seenAt))") }
      if let menu = facts.dossier.menuURL { known.append("menu: \(menu.value) · \(sourceHost(menu.source.url)), \(dateOnly(menu.source.at))") }
      if let url = facts.bookingURL, let source = facts.dossier.sources.bookingURL { known.append("booking link: \(url) · \(sourceHost(source.url)), \(dateOnly(source.at))") }
      if let window = facts.bookingWindow { known.append("booking rule: \(window.rule.summary) · \(window.sourceURL.map(sourceHost) ?? "hand"), \(dateOnly(window.foundAt))") }
      else if facts.dossier.walkInOnly { known.append("booking: Walk-in only") }
      let declined = facts.dossier.declined.map { DeclinedOutput(field: $0.field, value: $0.valueKey) }
      let why: String = switch candidate.reason {
      case let .pinned(stay): "pinned to \(stay), no booking rule"
      case .trying: "trying for a table"
      case .never: "never refreshed"
      case let .last(date): "last looked up \(dateOnly(date))"
      }
      return RefreshCandidateOutput(ref: PlaceRefreshQueue.ref(for: place.id), name: place.name, address: place.address,
        website: place.websiteURL, kind: place.kind.rawValue, stay: candidate.stay.map { stay in
          let calendar = newYorkCalendar()
          return "\(dateOnly(stay.arrivesOn))–\(dateOnly(StayRules.departureDate(stay.departure, arrival: stay.arrivesOn, calendar: calendar)))"
        },
        stay_day: candidate.planItem?.day.map(dateOnly), known_now: known, declined: declined,
        why: why, look_for: PlaceRefreshQueue.lookFor(candidate, now: now))
    }
    return .json(RefreshCandidatesResult(places: outputs, total: candidates.count, waiting: waiting.count))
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
    formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(identifier: "America/New_York"); formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
  }
  private static func timeOnly(_ date: Date) -> String {
    let formatter = DateFormatter(); formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(identifier: "America/New_York"); formatter.dateFormat = "HH:mm"
    return formatter.string(from: date)
  }
  private static func weekday(_ date: Date, calendar: Calendar) -> String {
    let formatter = DateFormatter(); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "EEEE"; return formatter.string(from: date)
  }
  /// BL-REFRESH's spelling, so what a chat reads is what it sends back.
  private static func statusWord(_ status: PlaceBusinessStatus) -> String {
    status == .temporarilyClosed ? "temporarily_closed" : status.rawValue
  }
  private static func sourceHost(_ raw: String) -> String {
    guard let host = URL(string: raw)?.host else { return "unknown source" }
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
  }
  private static func parseDate(_ value: String) -> Date? {
    let formatter = DateFormatter(); formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(identifier: "America/New_York"); formatter.dateFormat = "yyyy-MM-dd"; formatter.isLenient = false
    return formatter.date(from: value)
  }
  private static func newYorkCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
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
