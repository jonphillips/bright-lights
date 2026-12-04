import BrightLightsSchema
import Foundation
import Observation
import SQLiteData

@MainActor
@Observable
public final class LabelsSettingsModel {
  public enum Destination: Equatable {
    case createFacet
    case renameFacet(UUID)
    case deleteFacet(UUID)
    case createLabel(facetID: UUID?)
    case renameLabel(UUID)
    case mergeLabel(UUID)
    case moveLabel(UUID)
    case deleteLabel(UUID)
    case nameTaken(source: UUID, target: UUID)
  }

  public var destination: Destination?
  public private(set) var errorMessage: String?
  public func clearError() { errorMessage = nil }
  private let database: any DatabaseWriter
  private let householdID: UUID
  private let now: @Sendable () -> Date
  private let makeID: @Sendable () -> UUID

  public init(database: any DatabaseWriter, householdID: UUID, now: @escaping @Sendable () -> Date,
    makeID: @escaping @Sendable () -> UUID) {
    self.database = database; self.householdID = householdID; self.now = now; self.makeID = makeID
  }

  public func createFacet(_ name: String) async { await write { db, now in
    _ = try PlaceLabelOperations.createFacet(name: name, householdID: self.householdID, now: now, id: self.makeID(), in: db)
  } }
  public func renameFacet(_ id: UUID, to name: String) async { await write { db, now in try PlaceLabelOperations.renameFacet(id, to: name, now: now, in: db) } }
  public func deleteFacet(_ id: UUID) async { await write { db, now in try PlaceLabelOperations.deleteFacet(id, now: now, in: db) } }
  public func moveFacets(fromOffsets: IndexSet, toOffset: Int) async { await write { db, now in
    try PlaceLabelOperations.moveFacets(fromOffsets: fromOffsets, toOffset: toOffset, householdID: self.householdID, now: now, in: db)
  } }
  public func createLabel(_ name: String, facetID: UUID?) async { await write { db, now in
    _ = try PlaceLabelOperations.createLabel(name: name, facetID: facetID, householdID: self.householdID, now: now, id: self.makeID, in: db)
  } }
  public func renameLabel(_ id: UUID, to name: String) async { await write(nameTakenSource: id) { db, now in try PlaceLabelOperations.rename(id, to: name, now: now, in: db) } }
  public func mergeLabel(_ id: UUID, into target: UUID) async { await write { db, now in try PlaceLabelOperations.merge(id, into: target, now: now, in: db) } }
  public func moveLabel(_ id: UUID, toFacet facetID: UUID?) async { await write(nameTakenSource: id) { db, now in try PlaceLabelOperations.move(id, toFacet: facetID, now: now, in: db) } }
  public func deleteLabel(_ id: UUID) async { await write { db, _ in try PlaceLabelOperations.delete(label: id, in: db) } }

  private func write(nameTakenSource: UUID? = nil,
    _ operation: @escaping @Sendable (Database, Date) throws -> Void) async {
    do {
      let now = now()
      try await database.write { db in try operation(db, now) }
      errorMessage = nil
    } catch let PlaceLabelError.nameTaken(id) {
      if let nameTakenSource { destination = .nameTaken(source: nameTakenSource, target: id) }
    }
    catch { errorMessage = error.localizedDescription }
  }
}
