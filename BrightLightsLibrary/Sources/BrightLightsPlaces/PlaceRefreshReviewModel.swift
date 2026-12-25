import BrightLightsSchema
import ChatAccessKit
import Dependencies
import Foundation
import Observation

@MainActor
@Observable
public final class PlaceRefreshReviewModel {
  public enum Section: String, CaseIterable, Sendable {
    case flags = "Flags"
    case changes = "Changes"
    case additions = "New facts"
  }

  public struct Summary: Equatable, Sendable {
    public var places: Int
    public var additions: Int
    public var changes: Int
    public var flags: Int
    public var confirmed: Int
    public var nothingFound: Int

    public init(places: Int, additions: Int, changes: Int, flags: Int, confirmed: Int, nothingFound: Int = 0) {
      self.places = places; self.additions = additions; self.changes = changes
      self.flags = flags; self.confirmed = confirmed
      self.nothingFound = nothingFound
    }
  }

  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var dateNow
  @ObservationIgnored @Dependency(\.placeTimeZoneClient) private var timeZoneClient
  @ObservationIgnored @Dependency(\.brightLightsPlacesChatAccessContainer) private var chatContainer
  @ObservationIgnored @Dependency(\.chatInboxFiles) private var chatFiles
  @ObservationIgnored @Dependency(\.chatInboxRefreshFiles) private var refreshFiles
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  public private(set) var contract: BLRefreshContract?
  public private(set) var fileURL: URL?
  public private(set) var sourceText: String?
  public private(set) var diff = RefreshDiff(places: [])
  public var enabled = Set<String>()
  public private(set) var isApplying = false
  public private(set) var errorMessage: String?
  public private(set) var undoSnapshot: PlaceRefreshOperations.UndoSnapshot?
  public private(set) var undoResult: PlaceRefreshOperations.UndoResult?

  public init() {}

  public func prepare(_ contract: BLRefreshContract, fileURL: URL? = nil, sourceText: String? = nil) async {
    var resolvedSourceText = sourceText
    if let fileURL, resolvedSourceText == nil {
      do {
        resolvedSourceText = try await chatFiles.read(fileURL)
      } catch {
        self.contract = nil
        self.fileURL = fileURL
        self.sourceText = nil
        errorMessage = error.localizedDescription
        return
      }
    }
    self.contract = contract
    self.fileURL = fileURL
    self.sourceText = resolvedSourceText
    do {
      let places = try await database.read { db in try Place.fetchAll(db) }
      diff = RefreshDiff.make(contract, current: places, now: dateNow)
      enabled = Set(activeLines.filter(\.startsOn).map(\.id))
      errorMessage = nil
    } catch { errorMessage = error.localizedDescription }
  }

  public var summary: Summary {
    let lines = activeLines
    return Summary(places: diff.places.count,
      additions: lines.filter { $0.kind == .addition }.count,
      changes: lines.filter { $0.kind == .change }.count,
      flags: lines.filter { if case .flag = $0.kind { true } else { false } }.count,
      confirmed: diff.places.filter { $0.outcome == .confirmed }.count,
      nothingFound: diff.places.filter { $0.outcome == .nothingFound }.count)
  }

  public var activeLines: [RefreshDiff.Line] { diff.places.flatMap(\.lines).filter { $0.kind != .declinedBefore } }
  public var declinedPlaces: [RefreshDiff.PlaceDiff] { diff.places.filter { $0.lines.contains { $0.kind == .declinedBefore } } }
  public var confirmedPlaces: [RefreshDiff.PlaceDiff] { diff.places.filter { $0.outcome == .confirmed } }
  public var nothingFoundPlaces: [RefreshDiff.PlaceDiff] { diff.places.filter { $0.outcome == .nothingFound } }
  public var notes: [RefreshDiff.PlaceDiff] { diff.places.filter { $0.lines.isEmpty && $0.note != nil } }
  /// Includes a Declined before line that's been turned back on, which accepting writes.
  public var enabledCount: Int { diff.places.flatMap(\.lines).filter { enabled.contains($0.id) }.count }
  public var actionTitle: String {
    enabledCount == 0 ? "Mark \(summary.places) looked up" : "Accept \(enabledCount)"
  }

  public func places(in section: Section) -> [RefreshDiff.PlaceDiff] {
    diff.places.filter { firstSection(for: $0) == section }
  }

  public func setEnabled(_ isEnabled: Bool, for line: RefreshDiff.Line) {
    if isEnabled { enabled.insert(line.id) } else { enabled.remove(line.id) }
  }

  public func isEnabled(_ line: RefreshDiff.Line) -> Bool { enabled.contains(line.id) }

  public func setEnabled(_ isEnabled: Bool, for lines: [RefreshDiff.Line]) {
    for line in lines { setEnabled(isEnabled, for: line) }
  }

  public func isEnabled(_ lines: [RefreshDiff.Line]) -> Bool { lines.allSatisfy(isEnabled) }

  public func setEnabled(_ isEnabled: Bool, for place: RefreshDiff.PlaceDiff, includingDeclined: Bool = false) {
    for line in place.lines where includingDeclined || line.kind != .declinedBefore { setEnabled(isEnabled, for: line) }
  }

  public func isEnabled(_ place: RefreshDiff.PlaceDiff, includingDeclined: Bool = false) -> Bool {
    let lines = place.lines.filter { includingDeclined || $0.kind != .declinedBefore }
    return lines.allSatisfy { enabled.contains($0.id) }
  }

  public func accept(onClaim: ((URL) -> Void)? = nil) async -> Bool {
    guard let contract else { errorMessage = "This refresh is not ready to accept."; return false }
    isApplying = true
    defer { isApplying = false }
    let now = dateNow
    do {
      let places = try await database.read { db in try Place.fetchAll(db) }
      if undoSnapshot == nil {
        let current = RefreshDiff.make(contract, current: places, now: now)
        // Nothing is left out without the review having said so.
        if current.leftOut != diff.leftOut {
          let shown = Set(diff.places.flatMap(\.lines).map(\.id))
          diff = current
          // A place that matches again brings lines nobody has seen; they start on or off as in `prepare`.
          enabled.formUnion(activeLines.filter { $0.startsOn && !shown.contains($0.id) }.map(\.id))
          errorMessage = "Places changed while this was open. Check the review, then accept again."
          return false
        }
      }
      var timeZones: [UUID: String] = [:]
      for incoming in contract.places where incoming.booking?.rule.windowRule != nil {
        guard let place = try? PlaceRefreshQueue.resolve(incoming.ref, in: places),
          diff.places.first(where: { $0.place.id == place.id })?.lines.contains(where: {
            $0.field == .booking && enabled.contains($0.id)
          }) == true,
          let zone = await timeZoneClient.timeZoneID(place.latitude, place.longitude) else { continue }
        timeZones[place.id] = zone
      }
      let resolvedTimeZones = timeZones
      let selectedLines = enabled
      if undoSnapshot == nil {
        undoSnapshot = try await database.write { db in
          try PlaceRefreshOperations.apply(contract, enabled: selectedLines, now: now, timeZoneIDs: resolvedTimeZones, in: db)
        }
      }
      if let undoSnapshot {
        if let fileURL {
          do {
            try await refreshFiles.saveReceipt(undoSnapshot, fileURL)
            onClaim?(fileURL)
          } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            guard let sourceText else { throw error }
            let folder = try await chatContainer.resolveAndCreateInbox()
            _ = try await refreshFiles.savePaste(sourceText, undoSnapshot, folder, uuid())
          }
        } else if let sourceText {
          let folder = try await chatContainer.resolveAndCreateInbox()
          _ = try await refreshFiles.savePaste(sourceText, undoSnapshot, folder, uuid())
        }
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

  public func undo(_ receipt: RefreshReceipt, at fileURL: URL) async -> Bool {
    guard let text = try? await chatFiles.read(fileURL), let savedReceipt = RefreshReceipt.decode(text),
      !receipt.isUndone, !savedReceipt.isUndone, savedReceipt.snapshot == receipt.snapshot else {
      errorMessage = "This refresh has already been undone or has no undo receipt."
      return false
    }
    guard await undo(receipt.snapshot) else { return false }
    do {
      try await refreshFiles.markUndone(fileURL)
      return true
    } catch {
      errorMessage = error.localizedDescription
      return false
    }
  }

  private func firstSection(for place: RefreshDiff.PlaceDiff) -> Section? {
    if place.lines.contains(where: { if case .flag = $0.kind { true } else { false } }) { return .flags }
    if place.lines.contains(where: { $0.kind == .change }) { return .changes }
    if place.lines.contains(where: { $0.kind == .addition }) { return .additions }
    return nil
  }
}
