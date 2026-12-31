import Foundation
import CloudKit
import SQLiteData

@Table
public struct Household: Identifiable, Equatable, Sendable {
  public let id: UUID
  public var name = "Our Household"
  public var createdAt: Date
  public var checkerDeviceID: UUID?
  public var checkerDeviceName: String?
  public var checkerClaimedAt: Date?
  public var registryVersion: String?
  public var homeAddress: String?
  public var homeLatitude: Double?
  public var homeLongitude: Double?

  public struct Apartment: Sendable, Equatable {
    public var address: String
    public var latitude: Double
    public var longitude: Double

    public init(address: String, latitude: Double, longitude: Double) {
      self.address = address
      self.latitude = latitude
      self.longitude = longitude
    }
  }

  public var apartment: Apartment? {
    guard let homeAddress, !homeAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      let homeLatitude, let homeLongitude else { return nil }
    return Apartment(address: homeAddress, latitude: homeLatitude, longitude: homeLongitude)
  }

  public static func setApartment(_ apartment: Apartment?, householdID: UUID, in db: Database) throws {
    try Household.find(householdID).update {
      $0.homeAddress = #bind(apartment?.address)
      $0.homeLatitude = #bind(apartment?.latitude)
      $0.homeLongitude = #bind(apartment?.longitude)
    }.execute(db)
  }

  public init(id: UUID, name: String = "Our Household", createdAt: Date = .now,
    checkerDeviceID: UUID? = nil, checkerDeviceName: String? = nil, checkerClaimedAt: Date? = nil,
    registryVersion: String? = nil) {
    self.id = id
    self.name = name
    self.createdAt = createdAt
    self.checkerDeviceID = checkerDeviceID
    self.checkerDeviceName = checkerDeviceName
    self.checkerClaimedAt = checkerClaimedAt
    self.registryVersion = registryVersion
  }

  public static func ensureDefault(
    in db: Database, sharing: (Household) -> HouseholdSharing,
    now: Date = .now, ids: () -> UUID = { UUID() }
  ) throws -> Household {
    let households = try Household.fetchAll(db)
    if households.isEmpty {
      let created = Household(id: ids(), createdAt: now)
      try Household.insert { Household.Draft(created) }.execute(db)
      try seedFacets(for: created, sharing: .private, now: now, in: db)
      return created
    }
    let survivor = Household.survivor(in: households, sharing: sharing)
    let losers = households.filter { $0.id != survivor.id }
    if losers.isEmpty {
      try seedFacets(for: survivor, sharing: sharing(survivor), now: now, in: db)
      return survivor
    }

    let survivorSharing = sharing(survivor)
    for loser in losers {
      if survivorSharing == .sharedWithMe || survivorSharing == .sharedByMe {
        // Children of a shared root stay in its CloudKit zone. Re-parenting would
        // move local data across a share boundary and leak it to the other person.
      } else {
        try repoint(loser, to: survivor, now: now, in: db)
      }
      try Household.find(loser.id).delete().execute(db)
    }
    try seedFacets(for: survivor, sharing: survivorSharing, now: now, in: db)
    if survivorSharing == .private {
      try PlaceLabelOperations.converge(householdID: survivor.id, now: now, in: db)
    }
    return survivor
  }

  public static func canonical(
    in db: Database, sharing: (Household) -> HouseholdSharing
  ) throws -> Household? {
    let households = try Household.fetchAll(db)
    guard !households.isEmpty else { return nil }
    return survivor(in: households, sharing: sharing)
  }

  public static func sharingStates(in db: Database) throws -> [UUID: HouseholdSharing] {
    let metadata = try SyncMetadata.where { $0.recordType.eq("households") }.fetchAll(db)
    var states: [UUID: HouseholdSharing] = [:]
    for item in metadata {
      guard let id = UUID(uuidString: item.recordPrimaryKey) else { continue }
      if item.ownerName != CKCurrentUserDefaultName { states[id] = .sharedWithMe }
      else { states[id] = item.isShared ? .sharedByMe : .private }
    }
    return states
  }

  public static func sharingLookup(in db: Database) throws -> (Household) -> HouseholdSharing {
    let states = try sharingStates(in: db)
    return { household in states[household.id, default: .private] }
  }

  public static func syncMetadata(for household: Household, in db: Database) throws -> SyncMetadata? {
    try SyncMetadata.where {
      $0.recordType.eq("households") && $0.recordPrimaryKey.eq(household.id.uuidString.lowercased())
    }.fetchOne(db)
  }

  public static func survivor(
    in households: [Household], sharing: (Household) -> HouseholdSharing
  ) -> Household {
    households.sorted { lhs, rhs in
      let left = sharing(lhs).priority
      let right = sharing(rhs).priority
      if left != right { return left > right }
      if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
      return lhs.id.uuidString < rhs.id.uuidString
    }[0]
  }

  public static func sharingState(of household: Household, metadata: [SyncMetadata]) -> HouseholdSharing {
    guard let item = metadata.first(where: {
      $0.recordType == "households" && UUID(uuidString: $0.recordPrimaryKey) == household.id
    }) else { return .private }
    if item.ownerName != CKCurrentUserDefaultName { return .sharedWithMe }
    return item.isShared ? .sharedByMe : .private
  }

  @discardableResult
  static func repoint(_ loser: Household, to survivor: Household, now: Date, in db: Database) throws -> Set<String> {
    var handled: Set<String> = []
    func move(_ table: String, _ operation: () throws -> Void) rethrows {
      try operation()
      handled.insert(table)
    }
    try move("placeLenses") {
      try PlaceLens.where { $0.householdID.eq(loser.id) }
        .update { $0.householdID = #bind(survivor.id) }.execute(db)
    }

    try move("sources") {
      try Source.where { $0.householdID.eq(loser.id) }
        .update { $0.householdID = #bind(survivor.id) }.execute(db)
    }

    try move("stays") {
      try Stay.where { $0.householdID.eq(loser.id) }
        .update { $0.householdID = #bind(survivor.id) }.execute(db)
    }

    try move("tasteNotes") {
      try TasteNote.where { $0.householdID.eq(loser.id) }
        .update { $0.householdID = #bind(survivor.id) }.execute(db)
    }

    try move("places") {
      try Place.where { $0.householdID.eq(loser.id) }
        .update { $0.householdID = #bind(survivor.id) }.execute(db)
    }

    try move("placeLists") {
      try PlaceList.where { $0.householdID.eq(loser.id) }
        .update { $0.householdID = #bind(survivor.id) }.execute(db)
    }
    try move("tasteRecords") { try repointTasteRecords(loser, to: survivor, in: db) }


    try move("people") { try repointPeople(loser, to: survivor, in: db) }

    handled.formUnion(try repointLabels(from: loser, to: survivor, now: now, in: db))
    return handled
  }

  private static func repointTasteRecords(_ loser: Household, to survivor: Household, in db: Database) throws {
    for record in try TasteRecord.where({ $0.householdID.eq(loser.id) }).fetchAll(db) {
      let id = TasteRecord.id(
        householdID: survivor.id, sourceRegistryID: record.sourceRegistryID, stableKey: record.stableKey
      )
      if let existing = try TasteRecord.find(id).fetchOne(db) {
        if record.updatedAt > existing.updatedAt {
          let replacement = copy(record, id: id, householdID: survivor.id)
          try TasteRecord.upsert { TasteRecord.Draft(replacement) }.execute(db)
        }
        try TasteRecord.find(record.id).delete().execute(db)
      } else {
        let replacement = copy(record, id: id, householdID: survivor.id)
        try TasteRecord.upsert { TasteRecord.Draft(replacement) }.execute(db)
      }
    }
  }

  private static func repointPeople(_ loser: Household, to survivor: Household, in db: Database) throws {
    for person in try Person.where({ $0.householdID.eq(loser.id) }).fetchAll(db) {
      let newID = Person.id(householdID: survivor.id, recordName: person.iCloudUserRecordName)
      if let existing = try Person.find(newID).fetchOne(db) {
        if existing.displayName.isEmpty, !person.displayName.isEmpty {
          var replacement = existing
          replacement.displayName = person.displayName
          try Person.upsert { Person.Draft(replacement) }.execute(db)
        }
        try Reaction.where { $0.authorID.eq(person.id) }
          .update { $0.authorID = #bind(newID) }.execute(db)
        try TasteRecord.where { $0.authorID.eq(person.id) }
          .update { $0.authorID = #bind(newID) }.execute(db)
        try TasteNote.where { $0.authorID.eq(person.id) }
          .update { $0.authorID = #bind(newID) }.execute(db)
        try Person.find(person.id).delete().execute(db)
      } else {
        let replacement = Person(
          id: newID, householdID: survivor.id, iCloudUserRecordName: person.iCloudUserRecordName,
          displayName: person.displayName, createdAt: person.createdAt
        )
        try Person.upsert { Person.Draft(replacement) }.execute(db)
        try Reaction.where { $0.authorID.eq(person.id) }
          .update { $0.authorID = #bind(newID) }.execute(db)
        try TasteRecord.where { $0.authorID.eq(person.id) }
          .update { $0.authorID = #bind(newID) }.execute(db)
        try TasteNote.where { $0.authorID.eq(person.id) }
          .update { $0.authorID = #bind(newID) }.execute(db)
      }
    }
  }

  private static func repointLabels(from loser: Household, to survivor: Household, now: Date, in db: Database) throws -> Set<String> {
    try PlaceFacet.where { $0.householdID.eq(loser.id) }
      .update { $0.householdID = #bind(survivor.id); $0.updatedAt = #bind(now) }.execute(db)
    try PlaceLabel.where { $0.householdID.eq(loser.id) }
      .update { $0.householdID = #bind(survivor.id); $0.updatedAt = #bind(now) }.execute(db)
    return ["placeFacets", "placeLabels"]
  }

  private static func seedFacets(for household: Household, sharing: HouseholdSharing, now: Date, in db: Database) throws {
    guard sharing == .private || sharing == .sharedByMe else { return }
    let existing = try PlaceFacet.where { $0.householdID.eq(household.id) }.fetchAll(db)
    for seed in PlaceFacetSeed.allCases where !existing.contains(where: { $0.seedKey == seed }) {
      let row = PlaceFacet(id: PlaceFacet.seededID(householdID: household.id, seed: seed), householdID: household.id,
        name: seed.title, seedKey: seed,
        position: seed == .neighborhood ? 0 : 1, createdAt: now, updatedAt: now)
      try PlaceFacet.insert { PlaceFacet.Draft(row) }.execute(db)
    }
  }

  private static func copy(_ record: TasteRecord, id: UUID, householdID: UUID) -> TasteRecord {
    TasteRecord(
      id: id, householdID: householdID, sourceRegistryID: record.sourceRegistryID,
      sourceName: record.sourceName, stableKey: record.stableKey, title: record.title,
      performers: record.performers, room: record.room, startsAt: record.startsAt,
      closesAt: record.closesAt, kind: record.kind, suggestion: record.suggestion, note: record.note, authorID: record.authorID,
      firstDecidedAt: record.firstDecidedAt, updatedAt: record.updatedAt
    )
  }
}

public enum HouseholdSharing: Equatable, CaseIterable, Sendable {
  case `private`
  case sharedByMe
  case sharedWithMe

  fileprivate var priority: Int {
    switch self {
    case .private: 0
    case .sharedByMe: 1
    case .sharedWithMe: 2
    }
  }
}
