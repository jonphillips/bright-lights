import BrightLightsSchema
import Dependencies
import Foundation
import Observation
import SQLiteData

@MainActor @Observable
public final class PlaceKindRepairModel {
  public struct Row: Identifiable, Equatable, Sendable {
    public var place: Place
    public var kind: PlaceKind
    public var selected: Bool
    public var id: UUID { place.id }
    public var wasEdited: Bool { place.createdAt != place.updatedAt }
  }

  public private(set) var rows: [Row] = []
  public private(set) var completed = 0
  public private(set) var total = 0
  private var otherIDs: Set<UUID> = []
  public private(set) var failures: [Place] = []
  public private(set) var isLookingUp = false
  public private(set) var isApplying = false
  public private(set) var changedCount: Int?
  public var errorMessage: String?
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.placeCategoryClient) private var client
  @ObservationIgnored @Dependency(\.continuousClock) private var clock
  @ObservationIgnored @Dependency(\.date.now) private var now

  public init() {}

  public var otherCount: Int { otherIDs.count }
  public var selectedCount: Int { rows.filter(\.selected).count }

  public func select(_ selected: Bool, id: UUID) {
    guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
    rows[index].selected = selected
  }

  /// Looks up the places that have no answer yet: all of them at first, only the failures on Try again, and the rest
  /// when the screen comes back after a tab switch stopped it.
  public func load() async {
    guard !isLookingUp, changedCount == nil else { return }
    let answered = otherIDs.union(rows.map(\.id))
    do {
      let places = try await database.read { db in
        try Place.where { $0.kind.eq(PlaceKind.other) }.fetchAll(db)
          .filter { $0.mapItemIdentifier != nil && !answered.contains($0.id) }
          .sorted { NameOrder.areInIncreasingOrder($0.name, $1.name) }
      }
      await lookup(places)
    } catch is CancellationError {
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  private func lookup(_ places: [Place]) async {
    isLookingUp = true
    total = places.count
    completed = 0
    failures = []
    defer { isLookingUp = false }
    do {
      for (index, place) in places.enumerated() {
        if index > 0 { try await clock.sleep(for: ListMatching.searchInterval) }
        try Task.checkCancellation()
        guard let identifier = place.mapItemIdentifier else { continue }
        do {
          let category: String?
          do {
            category = try await client.category(identifier)
          } catch {
            guard ListMatching.isThrottled(error) else { throw error }
            try await clock.sleep(for: ListMatching.throttleDelay)
            category = try await client.category(identifier)
          }
          try Task.checkCancellation()
          let kind = PlaceKind(pointOfInterestCategory: category)
          if kind == .other {
            otherIDs.insert(place.id)
          } else {
            rows.append(Row(place: place, kind: kind, selected: place.createdAt == place.updatedAt))
          }
        } catch is CancellationError {
          throw CancellationError()
        } catch {
          try Task.checkCancellation()
          failures.append(place)
        }
        completed = index + 1
      }
    } catch {
      // Leaving the screen cancels the task.
    }
  }

  public func apply() async {
    guard !isLookingUp, !isApplying, changedCount == nil else { return }
    isApplying = true
    defer { isApplying = false }
    let selected = rows.filter(\.selected)
    let now = now
    do {
      let count = try await database.write { db in
        var count = 0
        for row in selected {
          guard let current = try Place.find(row.id).fetchOne(db), current.kind == .other else { continue }
          try Place.find(row.id).update {
            $0.kind = #bind(row.kind)
            $0.updatedAt = #bind(now)
          }.execute(db)
          count += 1
        }
        return count
      }
      changedCount = count
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}
