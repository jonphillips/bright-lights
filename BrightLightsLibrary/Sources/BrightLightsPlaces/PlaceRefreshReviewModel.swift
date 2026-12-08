import BrightLightsSchema
import Dependencies
import Foundation
import Observation

@MainActor
@Observable
public final class PlaceRefreshReviewModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.placeTimeZoneClient) private var timeZoneClient
  public private(set) var isApplying = false
  public private(set) var errorMessage: String?
  public private(set) var undoSnapshot: PlaceRefreshOperations.UndoSnapshot?
  public private(set) var undoResult: PlaceRefreshOperations.UndoResult?

  public init() {}

  public func accept(_ contract: BLRefreshContract, enabled: Set<String>) async -> Bool {
    isApplying = true
    defer { isApplying = false }
    let now = dateNow
    do {
      let places = try await database.read { db in try Place.fetchAll(db) }
      var timeZones: [UUID: String] = [:]
      let diff = RefreshDiff.make(contract, current: places, now: now)
      for incoming in contract.places where incoming.booking?.rule.windowRule != nil {
        guard let place = try? PlaceRefreshQueue.resolve(incoming.ref, in: places),
          diff.places.first(where: { $0.place.id == place.id })?.lines.contains(where: {
            $0.field == .booking && enabled.contains($0.id)
          }) == true,
          let zone = await timeZoneClient.timeZoneID(place.latitude, place.longitude) else { continue }
        timeZones[place.id] = zone
      }
      let resolvedTimeZones = timeZones
      undoSnapshot = try await database.write { db in
        try PlaceRefreshOperations.apply(contract, enabled: enabled, now: now, timeZoneIDs: resolvedTimeZones, in: db)
      }
      errorMessage = nil
      return true
    } catch {
      errorMessage = error.localizedDescription
      return false
    }
  }

  public func clearError() { errorMessage = nil }

  public func undo(_ snapshot: PlaceRefreshOperations.UndoSnapshot) async -> Bool {
    isApplying = true
    defer { isApplying = false }
    let now = dateNow
    do {
      undoResult = try await database.write { db in try PlaceRefreshOperations.undo(snapshot, now: now, in: db) }
      errorMessage = nil
      return true
    } catch {
      errorMessage = error.localizedDescription
      return false
    }
  }
}
