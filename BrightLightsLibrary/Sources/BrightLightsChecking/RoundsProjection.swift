import BrightLightsSchema
import Foundation

public struct RoundsProjection: Sendable, Equatable {
  public enum NextStep: Sendable, Equatable { case review, done, next }
  public enum Group: Sendable, Equatable {
    case due([Source])
    case notReadingAutomatically([Source])
    case upToDate([Source])
  }

  public var due: [Source]
  public var notReadingAutomatically: [Source]
  public var upToDate: [Source]
  public var miniReads: [Source]
  public var lastMiniRead: Date?
  public var badgeCount: Int { due.count + notReadingAutomatically.count }

  public func next(after currentSourceID: Source.ID?) -> Source? {
    (due + notReadingAutomatically).first { $0.id != currentSourceID }
  }

  public static func nextStep(isReading: Bool, unscreenedCount: Int, sourceIsChecked: Bool) -> NextStep? {
    guard !isReading else { return nil }
    if unscreenedCount > 0 { return .review }
    return sourceIsChecked ? .next : .done
  }

  public init(sources: [Source], stays: [Stay], now: Date) {
    let active = sources.filter { $0.retiredAt == nil }
    due = active.filter { source in
      guard source.mode == .manual else { return false }
      guard let checkedAt = source.lastCheckedAt else { return true }
      return now.timeIntervalSince(checkedAt) > SourceCadence.interval(for: source, at: now, stays: stays)
    }.sorted {
      switch ($0.lastCheckedAt, $1.lastCheckedAt) {
      case (nil, nil): NameOrder.areInIncreasingOrder($0.name, $1.name)
      case (nil, _): true
      case (_, nil): false
      case let (lhs?, rhs?): lhs == rhs
        ? NameOrder.areInIncreasingOrder($0.name, $1.name) : lhs < rhs
      }
    }
    notReadingAutomatically = active.filter { $0.mode == .automated && $0.needsManualLook }
      .sorted {
        $0.consecutiveFailures == $1.consecutiveFailures
          ? NameOrder.areInIncreasingOrder($0.name, $1.name)
          : $0.consecutiveFailures > $1.consecutiveFailures
      }
    let dueIDs = Set(due.map(\.id))
    upToDate = active.filter { $0.mode == .manual && !dueIDs.contains($0.id) }
      .sorted { NameOrder.areInIncreasingOrder($0.name, $1.name) }
    let automated = active.filter { $0.mode == .automated }
    miniReads = automated.filter { !$0.needsManualLook }
      .sorted { NameOrder.areInIncreasingOrder($0.name, $1.name) }
    lastMiniRead = automated.compactMap(\.lastCheckedAt).max()
  }

  public func miniHeader(now: Date) -> SourceStatus.Line {
    let count = miniReads.count
    guard let lastMiniRead else {
      return .init(text: "The mini hasn't read anything yet", tone: .warning)
    }
    let time = SourceDisplayDate.format(lastMiniRead, pattern: now.timeIntervalSince(lastMiniRead) < 86_400 ? "h:mm a" : "EEE h:mm a")
    if now.timeIntervalSince(lastMiniRead) > 48 * 60 * 60 {
      return .init(text: "Nothing read since \(time). Is the mini running?", tone: .warning)
    }
    return .init(text: "The mini reads these · \(count) · last read \(time)", tone: .normal)
  }
}
