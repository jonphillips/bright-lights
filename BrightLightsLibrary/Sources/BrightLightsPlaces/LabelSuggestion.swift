import BrightLightsSchema
import Dependencies
import Foundation
import LLMClientKit
import SQLiteData

public struct LabelSuggestion: Equatable, Sendable, Identifiable {
  public enum Value: Equatable, Sendable {
    case existing(UUID)
    case new(name: String, closest: UUID?)
  }
  public enum Source: String, Equatable, Sendable { case map, list, model }
  public var facetID: UUID?
  public var value: Value
  public var source: Source
  public var id: String {
    switch value {
    case let .existing(id): "label|\(id.uuidString)"
    case let .new(name, _): "\(facetID?.uuidString ?? "loose")|\(PlaceLabel.normalized(name))"
    }
  }
  public init(facetID: UUID?, value: Value, source: Source) {
    self.facetID = facetID; self.value = value; self.source = source
  }
}

public enum LabelSuggestions {
  public static func closestLabelID(to name: String, in labels: [PlaceVocabulary.Label]) -> UUID? {
    let normalized = PlaceLabel.normalized(name)
    return labels.map { ($0, editDistance(normalized, PlaceLabel.normalized($0.name))) }
      .filter { $0.1 <= max(1, (max(normalized.count, PlaceLabel.normalized($0.0.name).count) + 3) / 4) }
      .min { $0.1 < $1.1 }?.0.id
  }

  public static func matchListWords(_ entries: [PlaceListEntry], vocabulary: PlaceVocabulary) -> [LabelSuggestion] {
    let labels = vocabulary.facets.filter { $0.seedKey == .cuisine || $0.seedKey == .neighborhood }
      .flatMap { facet in facet.labels.map { (facet.id, $0) } }
    var seen = Set<String>()
    return entries.filter { $0.mentions == nil }.flatMap { ($0.detailsAsListed ?? "").split { $0 == "·" || $0 == "," } }
      .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
      .compactMap { word in
        guard let (facetID, label) = labels.first(where: { PlaceLabel.normalized($0.1.name) == PlaceLabel.normalized(word) }) else { return nil }
        let key = "\(facetID)|\(label.id)"
        guard seen.insert(key).inserted else { return nil }
        return LabelSuggestion(facetID: facetID, value: .existing(label.id), source: .list)
      }
  }

  public static func combine(map: [LabelSuggestion], list: [LabelSuggestion], model: [LabelSuggestion],
    assigned: Set<UUID>, vocabulary: PlaceVocabulary) -> [LabelSuggestion] {
    let orderedLabels = vocabulary.facets.flatMap { facet in facet.labels.map { (facet.id, $0) } }
      + vocabulary.looseLabels.map { (Optional<UUID>.none, $0) }
    var seenNames = Set<String>()
    var neighborhoodSeen = false
    return (map + list + model).filter { suggestion in
      if case let .existing(id) = suggestion.value, assigned.contains(id) { return false }
      if suggestion.facetID.flatMap({ id in vocabulary.facets.first(where: { $0.id == id })?.seedKey }) == .neighborhood {
        guard !neighborhoodSeen else { return false }; neighborhoodSeen = true
      }
      let name: String
      switch suggestion.value {
      case let .existing(id): name = orderedLabels.first(where: { $0.1.id == id })?.1.name ?? id.uuidString
      case let .new(value, _): name = value
      }
      let key = "\(suggestion.facetID?.uuidString ?? "loose")|\(PlaceLabel.normalized(name))"
      guard seenNames.insert(key).inserted else { return false }
      return true
    }
  }
}

public struct LabelSuggester: Sendable {
  public struct Input: Sendable {
    public var place: Place
    public var entries: [PlaceListEntry]
    public var neighborhood: String?
    public var vocabulary: PlaceVocabulary
    public init(place: Place, entries: [PlaceListEntry], neighborhood: String?, vocabulary: PlaceVocabulary) {
      self.place = place; self.entries = entries; self.neighborhood = neighborhood; self.vocabulary = vocabulary
    }
  }
  public typealias Operation = @Sendable (Input) async -> [LabelSuggestion]
  private let operation: Operation
  public init(operation: @escaping Operation) { self.operation = operation }
  public func callAsFunction(_ input: Input) async -> [LabelSuggestion] { await operation(input) }
}

extension LabelSuggester: DependencyKey {
  public static let liveValue = LabelSuggester { input in
    @Dependency(\.modelClient) var modelClient
    let facets = input.vocabulary.facets.map { "\($0.name): \($0.labels.map(\.name).joined(separator: ", "))" }.joined(separator: "\n")
    let loose = input.vocabulary.looseLabels.map(\.name).joined(separator: ", ")
    let listLines = input.entries.map { entry in
      "details: \(entry.detailsAsListed ?? "")\nblurb: \(String((entry.blurb ?? "").prefix(600)))"
    }.joined(separator: "\n")
    let payload: [String: Any] = ["name": input.place.name, "kind": input.place.kind.rawValue,
      "meals": input.place.meals.rawValue, "address": input.place.address ?? "", "note": input.place.note ?? "",
      "neighborhood": input.neighborhood ?? "", "lists": listLines, "facets": facets, "loose": loose]
    guard let data = try? JSONSerialization.data(withJSONObject: payload),
      let prompt = String(data: data, encoding: .utf8) else { return [] }
    let request = ModelRequest(tier: .frontierPreferred,
      system: "Suggest at most six useful place labels. Use an existing label whenever one fits. A facet must be one of those given, or empty for a loose label. Do not suggest Neighborhood when one is given. Do not suggest price, hours, or quality.",
      prompt: prompt, maxTokens: 700,
      responseFormat: .jsonSchema(name: "place_labels", schema: ["type": "object", "properties": ["labels": ["type": "array", "items": ["type": "object", "properties": ["facet": ["type": "string"], "name": ["type": "string"]], "required": ["facet", "name"], "additionalProperties": .bool(false)]]], "required": ["labels"], "additionalProperties": .bool(false)]))
    guard let response = try? await modelClient.complete(request),
      let data = response.text.data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let rows = object["labels"] as? [[String: String]] else { return [] }
    return rows.compactMap { row in
      guard let name = row["name"]?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
        let rawFacet = row["facet"] else { return nil }
      let facet = input.vocabulary.facets.first { PlaceLabel.normalized($0.name) == PlaceLabel.normalized(rawFacet) }
      guard rawFacet.isEmpty || facet != nil else { return nil }
      let existing = (facet?.labels ?? input.vocabulary.looseLabels)
        .first { PlaceLabel.normalized($0.name) == PlaceLabel.normalized(name) }
      if let existing { return LabelSuggestion(facetID: facet?.id, value: .existing(existing.id), source: .model) }
      let closest = LabelSuggestions.closestLabelID(to: name, in: facet?.labels ?? input.vocabulary.looseLabels)
      return LabelSuggestion(facetID: facet?.id, value: .new(name: name, closest: closest), source: .model)
    }.prefix(6).map { $0 }
  }
  public static let testValue = LabelSuggester { _ in [] }
}

private func editDistance(_ lhs: String, _ rhs: String) -> Int {
  let a = Array(lhs), b = Array(rhs)
  var row = Array(0...b.count)
  for (i, left) in a.enumerated() {
    var next = [i + 1] + Array(repeating: 0, count: b.count)
    for (j, right) in b.enumerated() { next[j + 1] = min(row[j + 1] + 1, next[j] + 1, row[j] + (left == right ? 0 : 1)) }
    row = next
  }
  return row[b.count]
}

public extension DependencyValues {
  var labelSuggester: LabelSuggester {
    get { self[LabelSuggester.self] }
    set { self[LabelSuggester.self] = newValue }
  }
}

public struct PlaceLabelSuggestionContext: Sendable {
  public var input: LabelSuggester.Input
  public var assigned: Set<UUID>
  public init(input: LabelSuggester.Input, assigned: Set<UUID>) { self.input = input; self.assigned = assigned }
}

public struct LabelSuggestionGatherer: Sendable {
  @Dependency(\.labelSuggester) private var suggester
  @Dependency(\.apiKeyStore) private var apiKeyStore
  public init() {}

  @MainActor
  public func gather(_ context: PlaceLabelSuggestionContext,
    onLocalSuggestions: @MainActor ([LabelSuggestion]) -> Void = { _ in },
    onModelRequest: @MainActor () -> Void = {}) async -> [LabelSuggestion] {
    let input = context.input
    let neighborhoodAssigned = context.assigned.contains { id in
      input.vocabulary.facets.first(where: { $0.seedKey == .neighborhood })?.labels.contains(where: { $0.id == id }) == true
    }
    let map = neighborhoodAssigned ? [] : (LabelSuggestions.neighborhood(name: input.neighborhood, vocabulary: input.vocabulary).map { [$0] } ?? [])
    let list = LabelSuggestions.matchListWords(input.entries, vocabulary: input.vocabulary)
    let local = LabelSuggestions.combine(map: map, list: list, model: [], assigned: context.assigned,
      vocabulary: input.vocabulary)
    onLocalSuggestions(local)
    let hasFrontier = FrontierResolver().resolve(isConfigured: { apiKeyStore.key($0) != nil }) != nil
    guard context.assigned.isEmpty, hasFrontier else { return local }
    onModelRequest()
    let model = await suggester(input)
    return LabelSuggestions.combine(map: map, list: list, model: model, assigned: context.assigned,
      vocabulary: input.vocabulary)
  }
}

extension LabelSuggestionGatherer: DependencyKey {
  public static let liveValue = Self()
  public static let testValue = Self()
}

public extension DependencyValues {
  var labelSuggestionGatherer: LabelSuggestionGatherer {
    get { self[LabelSuggestionGatherer.self] }
    set { self[LabelSuggestionGatherer.self] = newValue }
  }
}

public enum PlaceLabelSuggestionOperations {
  public static func context(placeID: UUID, in db: Database) throws -> PlaceLabelSuggestionContext? {
    guard let place = try Place.find(placeID).fetchOne(db) else { return nil }
    let vocabulary = try PlaceVocabulary.read(householdID: place.householdID, in: db)
    let assignments = try PlaceLabelAssignment.where { $0.placeID.eq(placeID) }.fetchAll(db)
    let assigned = Set(assignments.map { vocabulary.survivorIDs[$0.labelID] ?? $0.labelID })
    let entries = try PlaceListEntry.where { $0.placeID.eq(placeID) && $0.leftOn.is(nil) }.fetchAll(db)
    let neighborhood = NYCNeighborhoods.name(at: place.latitude, longitude: place.longitude)
    return PlaceLabelSuggestionContext(input: .init(place: place, entries: entries,
      neighborhood: neighborhood, vocabulary: vocabulary), assigned: assigned)
  }

  public static func unlabeledPlaces(_ places: [Place], assignments: [PlaceLabelAssignment], householdID: UUID) -> [Place] {
    let assignedPlaceIDs = Set(assignments.map(\.placeID))
    return places.filter { $0.householdID == householdID && $0.standing != .notForUs && !assignedPlaceIDs.contains($0.id) }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  public static func accept(_ suggestion: LabelSuggestion, placeID: UUID, authorID: UUID?, now: Date,
    id: () -> UUID, in db: Database) throws {
    guard let place = try Place.find(placeID).fetchOne(db) else { return }
    let labelID: UUID
    switch suggestion.value {
    case let .existing(existingID): labelID = existingID
    case let .new(name, _):
      labelID = try PlaceLabelOperations.createLabel(name: name, facetID: suggestion.facetID,
        householdID: place.householdID, now: now, id: id, in: db).id
    }
    if let facetID = suggestion.facetID, try PlaceFacet.find(facetID).fetchOne(db)?.seedKey == .neighborhood {
      try PlaceLabelOperations.assign(labelID: labelID, to: placeID, replacingFacet: facetID,
        authorID: authorID, now: now, in: db)
    } else {
      try PlaceLabelOperations.assign(labelID: labelID, to: placeID, authorID: authorID, now: now, in: db)
    }
  }
}
