import BrightLightsSchema
import Foundation

/// Intentionally lossy presentation of a source's checking state. Listing facts are projected separately.
public enum SourceStatus: Equatable, Sendable {
  case due(lastCapturedAt: Date?)
  case upToDate(lastCapturedAt: Date, nextDueAt: Date)
  case failing(failures: Int, note: String?)
  case behind(lastReadAt: Date?)
  case retrying(failures: Int, note: String?)
  case empty(lastReadAt: Date)
  case reading(lastReadAt: Date)

  public var isReading: Bool {
    if case .reading = self { return true }
    return false
  }

  /// Whether `statusLine` itself says when the source was last read or captured.
  var saysLastRead: Bool {
    switch self {
    case .due, .behind, .empty: true
    case .upToDate, .failing, .retrying, .reading: false
    }
  }

  public enum Tone: Equatable, Sendable { case normal, warning }

  public struct Line: Equatable, Sendable {
    public var text: String
    public var tone: Tone

    public init(text: String, tone: Tone) {
      self.text = text
      self.tone = tone
    }
  }

  public init(source: Source, stays: [Stay], now: Date) {
    let interval = SourceCadence.interval(for: source, at: now, stays: stays)
    if source.mode == .manual {
      if let checked = source.lastCheckedAt, now.timeIntervalSince(checked) <= interval {
        self = .upToDate(lastCapturedAt: checked, nextDueAt: checked.addingTimeInterval(interval))
      } else {
        self = .due(lastCapturedAt: source.lastCheckedAt)
      }
    } else if source.needsManualLook {
      self = .failing(failures: source.consecutiveFailures, note: source.lastCheckNote)
    } else if source.lastCheckedAt.map({ now.timeIntervalSince($0) <= 2 * interval }) != true {
      self = .behind(lastReadAt: source.lastCheckedAt)
    } else if source.consecutiveFailures > 0 {
      self = .retrying(failures: source.consecutiveFailures, note: source.lastCheckNote)
    } else if let checked = source.lastCheckedAt {
      self = source.lastCheckOutcome == .succeeded && source.lastListingCount == 0
        ? .empty(lastReadAt: checked) : .reading(lastReadAt: checked)
    } else {
      self = .behind(lastReadAt: nil)
    }
  }

  public func statusLine(source: Source, stays: [Stay], now: Date) -> Line {
    let cadence = SourceCadence.interval(for: source, at: now, stays: stays) == SourceCadence.nightlyInterval
      ? "nightly" : "weekly"
    func relative(_ date: Date) -> String { SourceDisplayDate.relative(date, to: now) }
    switch self {
    case let .due(last):
      return .init(text: "Due · " + (last.map { "last captured \(relative($0))" } ?? "never captured"), tone: .warning)
    case let .upToDate(_, next):
      let pattern = next.timeIntervalSince(now) < 7 * 86_400 ? "EEE" : "MMM d"
      return .init(text: "Up to date · next due \(SourceDisplayDate.format(next, pattern: pattern))", tone: .normal)
    case let .failing(failures, note):
      let times = failures == 1 ? "time" : "times"
      let detail = note.map { $0.isEmpty ? "" : "\n\($0)" } ?? ""
      return .init(text: "The mini can't read this · failed \(failures) \(times)\(detail)", tone: .warning)
    case let .behind(last):
      let text = last.map {
        let elapsed = relative($0)
        let duration = elapsed.hasSuffix(" ago") ? "in " + elapsed.dropLast(4) : "since " + elapsed
        return "Not read \(duration) · it checks \(cadence)"
      } ?? "Not read yet"
      return .init(text: text, tone: .warning)
    case .retrying:
      return .init(text: "Last read failed · trying again", tone: .normal)
    case let .empty(last):
      return .init(text: "Read \(relative(last)), but no shows were on the page", tone: .warning)
    case .reading:
      return .init(text: "✓ The mini reads this · \(cadence)", tone: .normal)
    }
  }
}

enum SourceDisplayDate {
  static var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  static func relative(_ date: Date, to now: Date, abbreviated: Bool = false) -> String {
    now.formatted(Date.AnchoredRelativeFormatStyle(
      anchor: date, presentation: .named, unitsStyle: abbreviated ? .narrow : .wide,
      locale: Locale(identifier: "en_US"), calendar: calendar
    ))
  }

  static func format(_ date: Date, pattern: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = pattern
    return formatter.string(from: date)
  }
}
