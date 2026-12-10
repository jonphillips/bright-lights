import CryptoKit
import Foundation
import SQLiteData

public enum PlaceFacetSeed: String, CaseIterable, QueryBindable, Sendable {
  case neighborhood
  case cuisine

  public var title: String { rawValue.capitalized }
}

@Table
public struct PlaceFacet: Identifiable, Equatable, Sendable {
  public let id: UUID
  public var householdID: Household.ID
  public var name: String
  public var seedKey: PlaceFacetSeed?
  public var position: Int
  public var createdAt: Date
  public var updatedAt: Date

  public init(id: UUID, householdID: UUID, name: String, seedKey: PlaceFacetSeed? = nil,
    position: Int, createdAt: Date, updatedAt: Date) {
    self.id = id; self.householdID = householdID; self.name = name; self.seedKey = seedKey
    self.position = position; self.createdAt = createdAt; self.updatedAt = updatedAt
  }

  public static func seededID(householdID: UUID, seed: PlaceFacetSeed) -> UUID {
    derivedID("facet|\(householdID.uuidString.lowercased())|\(seed.rawValue)")
  }
}

@Table
public struct PlaceLabel: Identifiable, Equatable, Sendable {
  public let id: UUID
  public var householdID: Household.ID
  public var facetID: UUID?
  public var name: String
  public var createdAt: Date
  public var updatedAt: Date

  public init(id: UUID, householdID: UUID, facetID: UUID? = nil, name: String,
    createdAt: Date, updatedAt: Date) {
    self.id = id; self.householdID = householdID; self.facetID = facetID; self.name = name
    self.createdAt = createdAt; self.updatedAt = updatedAt
  }

  public static func normalized(_ value: String) -> String {
    let folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    let words = folded.unicodeScalars.map { CharacterSet.punctuationCharacters.contains($0) ? "" : String($0) }.joined()
    return words.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
  }

  public static func id(householdID: UUID, facetID: UUID?, normalizedName: String) -> UUID {
    derivedID("label|\(householdID.uuidString.lowercased())|\(facetID?.uuidString.lowercased() ?? "none")|\(normalizedName)")
  }
}

@Table
public struct PlaceLabelAssignment: Identifiable, Equatable, Sendable {
  public let id: UUID
  public var placeID: Place.ID
  public var labelID: UUID
  public var authorID: UUID?
  public var createdAt: Date

  public init(id: UUID, placeID: UUID, labelID: UUID, authorID: UUID? = nil, createdAt: Date) {
    self.id = id; self.placeID = placeID; self.labelID = labelID; self.authorID = authorID; self.createdAt = createdAt
  }

  public static func id(placeID: UUID, labelID: UUID) -> UUID {
    derivedID("assignment|\(placeID.uuidString.lowercased())|\(labelID.uuidString.lowercased())")
  }
}

private func derivedID(_ input: String) -> UUID {
  var bytes = Array(SHA256.hash(data: Data(input.utf8)).prefix(16))
  bytes[6] = (bytes[6] & 0x0f) | 0x80
  bytes[8] = (bytes[8] & 0x3f) | 0x80
  return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
    bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
}

public enum PlaceLabelError: Error, Equatable, Sendable, LocalizedError {
  case emptyName
  case nameTaken(UUID)
  case seededFacet
  case sameLabel
  case missingLabel

  public var errorDescription: String? {
    switch self {
    case .emptyName: "Enter a name."
    case .nameTaken: "A label or facet with that name already exists."
    case .seededFacet: "Default facets can’t be deleted."
    case .sameLabel: "Choose a different label."
    case .missingLabel: "This label no longer exists."
    }
  }
}

public enum PlaceLabelOperations {
  public static func applyBulk(_ labeling: PlaceListLabeling, to places: [Place], householdID: UUID,
    neighborhoodName: @Sendable (Double, Double) -> String?, authorID: UUID?, now: Date, ids: () -> UUID,
    in db: Database) throws -> PlaceListLabeling.Summary {
    let assignments = try PlaceLabelAssignment.fetchAll(db)
    let labels = try PlaceLabel.where { $0.householdID.eq(householdID) }.fetchAll(db)
    let facets = try PlaceFacet.where { $0.householdID.eq(householdID) }.fetchAll(db)
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: facets, labels: labels, assignments: assignments)
    let preview = PlaceListLabeling.preview(places: places, assignments: assignments, vocabulary: vocabulary,
      addNeighborhoods: labeling.addNeighborhoods, labelIDs: labeling.labelIDs, neighborhoodName: neighborhoodName)
    let neighborhoodFacet = vocabulary.facets.first(where: { $0.seedKey == .neighborhood })
    var created: [String: UUID] = [:]
    for (place, name) in preview.neighborhoods {
      guard let facetID = neighborhoodFacet?.id else { continue }
      let key = PlaceLabel.normalized(name)
      let labelID: UUID
      if let existing = neighborhoodFacet?.labels.first(where: { PlaceLabel.normalized($0.name) == key }) {
        labelID = existing.id
      } else if let existing = created[key] {
        labelID = existing
      } else {
        let label = try createLabel(name: name, facetID: facetID, householdID: householdID,
          now: now, id: ids, in: db)
        labelID = label.id
        created[key] = labelID
      }
      try assign(labelID: labelID, to: place.id, authorID: authorID, now: now, in: db)
    }
    let labelByID = Dictionary(uniqueKeysWithValues: labels.map { ($0.id, $0) })
    for place in places {
      let hasNeighborhood = preview.alreadyLabeledPlaceIDs.contains(place.id) || preview.neighborhoods.contains { $0.0.id == place.id }
      for requestedID in labeling.labelIDs {
        let labelID = vocabulary.survivorIDs[requestedID] ?? requestedID
        guard let label = labelByID[requestedID] ?? labelByID[labelID] else { continue }
        if label.facetID == neighborhoodFacet?.id, hasNeighborhood { continue }
        try assign(labelID: labelID, to: place.id, authorID: authorID, now: now, in: db)
      }
    }
    return preview.summary
  }

  public static func createLabel(name: String, facetID: UUID?, householdID: UUID, now: Date,
    id: () -> UUID, in db: Database) throws -> PlaceLabel {
    let normalized = PlaceLabel.normalized(name)
    guard !normalized.isEmpty else { throw PlaceLabelError.emptyName }
    let existing = try PlaceLabel.where { $0.householdID.eq(householdID) && $0.facetID.eq(facetID) }.fetchAll(db)
      .first { PlaceLabel.normalized($0.name) == normalized }
    if let existing { return existing }
    let derived = PlaceLabel.id(householdID: householdID, facetID: facetID, normalizedName: normalized)
    let finalID = try PlaceLabel.find(derived).fetchOne(db) == nil ? derived : id()
    let row = PlaceLabel(id: finalID, householdID: householdID, facetID: facetID, name: name.trimmingCharacters(in: .whitespacesAndNewlines), createdAt: now, updatedAt: now)
    try PlaceLabel.insert { PlaceLabel.Draft(row) }.execute(db)
    return row
  }

  public static func assign(labelID: UUID, to placeID: UUID, authorID: UUID?, now: Date, in db: Database) throws {
    let id = PlaceLabelAssignment.id(placeID: placeID, labelID: labelID)
    guard try PlaceLabelAssignment.find(id).fetchOne(db) == nil else { return }
    let row = PlaceLabelAssignment(id: id, placeID: placeID, labelID: labelID, authorID: authorID, createdAt: now)
    try PlaceLabelAssignment.insert { PlaceLabelAssignment.Draft(row) }.execute(db)
  }

  public static func assign(labelID: UUID, to placeID: UUID, replacingFacet facetID: UUID,
    authorID: UUID?, now: Date, in db: Database) throws {
    let facetIDs = try equivalentFacetIDs(facetID, in: db)
    let labels = try PlaceLabel.fetchAll(db).filter { label in
      guard let labelFacetID = label.facetID else { return false }
      return facetIDs.contains(labelFacetID)
    }
    let labelIDs = labels.map(\.id).filter { $0 != labelID }
    if !labelIDs.isEmpty {
      try PlaceLabelAssignment.where { $0.placeID.eq(placeID) && $0.labelID.in(labelIDs) }.delete().execute(db)
    }
    try assign(labelID: labelID, to: placeID, authorID: authorID, now: now, in: db)
  }

  public static func unassign(labelID: UUID, from placeID: UUID, in db: Database) throws {
    guard let label = try PlaceLabel.find(labelID).fetchOne(db) else { return }
    let labelIDs = try equivalentLabelIDs(label, in: db)
    try PlaceLabelAssignment.where { $0.placeID.eq(placeID) && $0.labelID.in(labelIDs) }.delete().execute(db)
  }

  public static func rename(_ id: UUID, to name: String, now: Date, in db: Database) throws {
    guard let current = try PlaceLabel.find(id).fetchOne(db) else { throw PlaceLabelError.missingLabel }
    let normalized = PlaceLabel.normalized(name)
    guard !normalized.isEmpty else { throw PlaceLabelError.emptyName }
    if let other = try PlaceLabel.where({ $0.householdID.eq(current.householdID) && $0.facetID.eq(current.facetID) }).fetchAll(db)
      .first(where: { $0.id != id && PlaceLabel.normalized($0.name) == normalized }) { throw PlaceLabelError.nameTaken(other.id) }
    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    try PlaceLabel.where { $0.id.eq(id) }.update { $0.name = #bind(trimmedName); $0.updatedAt = #bind(now) }.execute(db)
  }

  public static func merge(_ sourceID: UUID, into targetID: UUID, now: Date, in db: Database) throws {
    guard sourceID != targetID else { throw PlaceLabelError.sameLabel }
    guard let source = try PlaceLabel.find(sourceID).fetchOne(db), let target = try PlaceLabel.find(targetID).fetchOne(db) else { throw PlaceLabelError.missingLabel }
    let targetPlaces = Set(try PlaceLabelAssignment.where { $0.labelID.eq(targetID) }.fetchAll(db).map(\.placeID))
    var didMoveAssignment = false
    for assignment in try PlaceLabelAssignment.where({ $0.labelID.eq(sourceID) }).fetchAll(db) {
      if !targetPlaces.contains(assignment.placeID) {
        let moved = PlaceLabelAssignment(id: PlaceLabelAssignment.id(placeID: assignment.placeID, labelID: targetID), placeID: assignment.placeID,
          labelID: targetID, authorID: assignment.authorID, createdAt: assignment.createdAt)
        try PlaceLabelAssignment.upsert { PlaceLabelAssignment.Draft(moved) }.execute(db)
        didMoveAssignment = true
      }
    }
    try PlaceLabelAssignment.where { $0.labelID.eq(sourceID) }.delete().execute(db)
    try PlaceLensOperations.repoint(householdID: source.householdID, labelID: sourceID, to: targetID, now: now, in: db)
    try PlaceLabel.find(source.id).delete().execute(db)
    if didMoveAssignment {
      try PlaceLabel.where { $0.id.eq(target.id) }.update { $0.updatedAt = #bind(now) }.execute(db)
    }
  }

  public static func move(_ id: UUID, toFacet facetID: UUID?, now: Date, in db: Database) throws {
    guard let label = try PlaceLabel.find(id).fetchOne(db) else { throw PlaceLabelError.missingLabel }
    if let other = try PlaceLabel.where({ $0.householdID.eq(label.householdID) && $0.facetID.eq(facetID) }).fetchAll(db)
      .first(where: { $0.id != id && PlaceLabel.normalized($0.name) == PlaceLabel.normalized(label.name) }) { throw PlaceLabelError.nameTaken(other.id) }
    try PlaceLabel.where { $0.id.eq(id) }.update { $0.facetID = #bind(facetID); $0.updatedAt = #bind(now) }.execute(db)
  }

  public static func delete(label id: UUID, in db: Database) throws {
    try PlaceLabelAssignment.where { $0.labelID.eq(id) }.delete().execute(db)
    try PlaceLabel.find(id).delete().execute(db)
  }

  public static func createFacet(name: String, householdID: UUID, now: Date, id: UUID, in db: Database) throws -> PlaceFacet {
    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalized = PlaceLabel.normalized(trimmedName)
    guard !normalized.isEmpty else { throw PlaceLabelError.emptyName }
    let facets = try PlaceFacet.where { $0.householdID.eq(householdID) }.fetchAll(db)
    if let existing = facets.first(where: { PlaceLabel.normalized($0.name) == normalized }) { return existing }
    let row = PlaceFacet(id: id, householdID: householdID, name: trimmedName, position: facets.map(\.position).max().map { $0 + 1 } ?? 0, createdAt: now, updatedAt: now)
    try PlaceFacet.insert { PlaceFacet.Draft(row) }.execute(db)
    return row
  }

  public static func renameFacet(_ id: UUID, to name: String, now: Date, in db: Database) throws {
    guard let current = try PlaceFacet.find(id).fetchOne(db) else { return }
    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalized = PlaceLabel.normalized(trimmedName)
    guard !normalized.isEmpty else { throw PlaceLabelError.emptyName }
    let facets = try PlaceFacet.where { $0.householdID.eq(current.householdID) }.fetchAll(db)
    if let other = facets.first(where: { $0.id != id && PlaceLabel.normalized($0.name) == normalized }) {
      throw PlaceLabelError.nameTaken(other.id)
    }
    try PlaceFacet.where { $0.id.eq(id) }.update { $0.name = #bind(trimmedName); $0.updatedAt = #bind(now) }.execute(db)
  }

  public static func moveFacets(fromOffsets: IndexSet, toOffset: Int, householdID: UUID, now: Date, in db: Database) throws {
    var facets = try PlaceFacet.where { $0.householdID.eq(householdID) }.fetchAll(db).sorted { $0.position < $1.position }
    let moving = fromOffsets.sorted().map { facets[$0] }
    for index in fromOffsets.sorted(by: >) { facets.remove(at: index) }
    let offset = max(0, min(facets.count, toOffset - fromOffsets.filter { $0 < toOffset }.count))
    facets.insert(contentsOf: moving, at: offset)
    for (position, facet) in facets.enumerated() where facet.position != position {
      try PlaceFacet.where { $0.id.eq(facet.id) }.update { $0.position = #bind(position); $0.updatedAt = #bind(now) }.execute(db)
    }
  }

  public static func deleteFacet(_ id: UUID, now: Date, in db: Database) throws {
    guard let selectedFacet = try PlaceFacet.find(id).fetchOne(db) else { return }
    guard selectedFacet.seedKey == nil else { throw PlaceLabelError.seededFacet }
    try converge(householdID: selectedFacet.householdID, now: now, in: db)
    let facets = try PlaceFacet.where { $0.householdID.eq(selectedFacet.householdID) }.fetchAll(db)
    guard let facet = facets.first(where: { $0.id == id })
      ?? facets.first(where: { $0.seedKey == nil && PlaceLabel.normalized($0.name) == PlaceLabel.normalized(selectedFacet.name) })
    else { return }
    let labels = try PlaceLabel.where { $0.facetID.eq(facet.id) }.fetchAll(db)
    let householdLabels: [PlaceLabel] = try PlaceLabel.where { $0.householdID.eq(facet.householdID) }.fetchAll(db)
    let looseLabels = householdLabels.filter { $0.facetID == nil }
    let allLabels = looseLabels.sorted { left, right in
      if left.createdAt != right.createdAt { return left.createdAt < right.createdAt }
      return left.id.uuidString < right.id.uuidString
    }
    for label in labels {
      if let loose = allLabels.first(where: { $0.facetID == nil && PlaceLabel.normalized($0.name) == PlaceLabel.normalized(label.name) }) {
        try merge(label.id, into: loose.id, now: now, in: db)
      } else { try move(label.id, toFacet: nil, now: now, in: db) }
    }
    try PlaceFacet.find(facet.id).delete().execute(db)
    try converge(householdID: facet.householdID, now: now, in: db)
  }

  public static func converge(householdID: UUID, now: Date, in db: Database) throws {
    let facets = try PlaceFacet.where { $0.householdID.eq(householdID) }.fetchAll(db)
    let facetGroups = Dictionary(grouping: facets) { $0.seedKey.map { "seed|\($0.rawValue)" } ?? "name|\(PlaceLabel.normalized($0.name))" }
    for group in facetGroups.values where group.count > 1 {
      let ordered = group.sorted {
        if $0.seedKey != nil && $0.id == PlaceFacet.seededID(householdID: householdID, seed: $0.seedKey!) { return true }
        if $1.seedKey != nil && $1.id == PlaceFacet.seededID(householdID: householdID, seed: $1.seedKey!) { return false }
        if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
        return $0.id.uuidString < $1.id.uuidString
      }
      for loser in ordered.dropFirst() {
        try PlaceLabel.where { $0.facetID.eq(loser.id) }.update { $0.facetID = #bind(ordered[0].id); $0.updatedAt = #bind(now) }.execute(db)
        try PlaceFacet.find(loser.id).delete().execute(db)
      }
    }
    let labels = try PlaceLabel.where { $0.householdID.eq(householdID) }.fetchAll(db)
    let groups = Dictionary(grouping: labels) { "\($0.facetID?.uuidString ?? "none")|\(PlaceLabel.normalized($0.name))" }
    for group in groups.values where group.count > 1 {
      let ordered = group.sorted { $0.createdAt == $1.createdAt ? $0.id.uuidString < $1.id.uuidString : $0.createdAt < $1.createdAt }
      for loser in ordered.dropFirst() { try merge(loser.id, into: ordered[0].id, now: now, in: db) }
    }
  }

  private static func equivalentFacetIDs(_ facetID: UUID, in db: Database) throws -> Set<UUID> {
    guard let selected = try PlaceFacet.find(facetID).fetchOne(db) else { return [facetID] }
    let facets = try PlaceFacet.where { $0.householdID.eq(selected.householdID) }.fetchAll(db)
    return Set(facets.filter { candidate in
      if let seed = selected.seedKey { return candidate.seedKey == seed }
      return candidate.seedKey == nil && PlaceLabel.normalized(candidate.name) == PlaceLabel.normalized(selected.name)
    }.map(\.id))
  }

  private static func equivalentLabelIDs(_ label: PlaceLabel, in db: Database) throws -> Set<UUID> {
    let facetIDs: Set<UUID>
    if let facetID = label.facetID { facetIDs = try equivalentFacetIDs(facetID, in: db) } else { facetIDs = [] }
    let labels = try PlaceLabel.where { $0.householdID.eq(label.householdID) }.fetchAll(db)
    return Set(labels.filter { candidate in
      guard PlaceLabel.normalized(candidate.name) == PlaceLabel.normalized(label.name) else { return false }
      if label.facetID == nil { return candidate.facetID == nil }
      return candidate.facetID.map(facetIDs.contains) ?? false
    }.map(\.id))
  }
}

public struct PlaceVocabulary: Equatable, Sendable {
  public struct Label: Equatable, Sendable, Identifiable {
    public var id: UUID; public var name: String; public var placeCount: Int
  }
  public struct Facet: Equatable, Sendable, Identifiable {
    public var id: UUID; public var name: String; public var seedKey: PlaceFacetSeed?; public var labels: [Label]
  }
  public var facets: [Facet]
  public var looseLabels: [Label]
  public var survivorIDs: [UUID: UUID]

  public init(facets: [Facet], looseLabels: [Label], survivorIDs: [UUID: UUID]) {
    self.facets = facets; self.looseLabels = looseLabels; self.survivorIDs = survivorIDs
  }

  public static let empty = Self(facets: [], looseLabels: [], survivorIDs: [:])

  public static func read(householdID: UUID, in db: Database) throws -> Self {
    try make(householdID: householdID,
      facets: PlaceFacet.fetchAll(db), labels: PlaceLabel.fetchAll(db), assignments: PlaceLabelAssignment.fetchAll(db))
  }

  public static func make(householdID: UUID, facets allFacets: [PlaceFacet], labels allLabels: [PlaceLabel],
    assignments: [PlaceLabelAssignment]) -> Self {
    let (facets, facetSurvivors) = canonicalFacets(householdID: householdID, facets: allFacets)
    let labels = allLabels.filter { $0.householdID == householdID }.map { source -> PlaceLabel in
      var label = source
      if let facetID = label.facetID { label.facetID = facetSurvivors[facetID] ?? facetID }
      return label
    }
    let placesByLabel = Dictionary(grouping: assignments, by: \.labelID).mapValues { Set($0.map(\.placeID)) }
    func labelOrder(_ a: PlaceLabel, _ b: PlaceLabel) -> Bool {
      let left = PlaceLabel.normalized(a.name), right = PlaceLabel.normalized(b.name)
      return left == right ? a.id.uuidString < b.id.uuidString : left < right
    }
    let canonicalGroups = canonicalLabelGroups(labels)
    var survivors = facetSurvivors
    let canonicalLabels = canonicalGroups.compactMap { group -> PlaceLabel? in
      guard let first = group.first else { return nil }
      group.forEach { survivors[$0.id] = first.id }
      return first
    }
    var placesByCanonicalLabel: [UUID: Set<UUID>] = [:]
    for group in canonicalGroups {
      guard let first = group.first else { continue }
      placesByCanonicalLabel[first.id] = Set(group.flatMap { placesByLabel[$0.id] ?? [] })
    }
    func makeLabel(_ row: PlaceLabel) -> Label {
      let count = placesByCanonicalLabel[row.id, default: []].count
      return Label(id: row.id, name: row.name, placeCount: count)
    }
    let resultFacets = facets.map { facet in
      let rows = canonicalLabels.filter { $0.facetID == facet.id }.sorted(by: labelOrder).map(makeLabel)
      return Facet(id: facet.id, name: facet.name, seedKey: facet.seedKey, labels: rows)
    }
    let loose = canonicalLabels.filter { $0.facetID == nil }.sorted(by: labelOrder).map(makeLabel)
    return Self(facets: resultFacets, looseLabels: loose, survivorIDs: survivors)
  }

  private static func canonicalFacets(householdID: UUID, facets: [PlaceFacet]) -> ([PlaceFacet], [UUID: UUID]) {
    let householdFacets = facets.filter { $0.householdID == householdID }
    let groups = Dictionary(grouping: householdFacets) { facet in
      facet.seedKey.map { "seed|\($0.rawValue)" } ?? "name|\(PlaceLabel.normalized(facet.name))"
    }
    var survivorIDs: [UUID: UUID] = [:]
    var winners: [PlaceFacet] = []
    for group in groups.values {
      let ordered = group.sorted { left, right in
        let leftSeeded = left.seedKey.map { left.id == PlaceFacet.seededID(householdID: householdID, seed: $0) } ?? false
        let rightSeeded = right.seedKey.map { right.id == PlaceFacet.seededID(householdID: householdID, seed: $0) } ?? false
        if leftSeeded != rightSeeded { return leftSeeded }
        if left.createdAt != right.createdAt { return left.createdAt < right.createdAt }
        return left.id.uuidString < right.id.uuidString
      }
      guard let winner = ordered.first else { continue }
      winners.append(winner)
      for facet in ordered { survivorIDs[facet.id] = winner.id }
    }
    winners.sort {
      if $0.position != $1.position { return $0.position < $1.position }
      return $0.id.uuidString < $1.id.uuidString
    }
    return (winners, survivorIDs)
  }

  private static func canonicalLabelGroups(_ labels: [PlaceLabel]) -> [[PlaceLabel]] {
    let groups = Dictionary(grouping: labels) { "\($0.facetID?.uuidString ?? "none")|\(PlaceLabel.normalized($0.name))" }
    return groups.values.map { group in
      group.sorted { left, right in
        if left.createdAt != right.createdAt { return left.createdAt < right.createdAt }
        return left.id.uuidString < right.id.uuidString
      }
    }
  }
}
