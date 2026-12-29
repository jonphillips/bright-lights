import CalendarKit
import CalendarKitEventKit
import Foundation

/// The shared calendar takes precedence when both calendars contain the same event.
public struct PairedCalendarRead: Equatable, Sendable {
  public var shared: CalendarRead
  public var newYork: CalendarRead
  public var sharedColor: String?
  public var newYorkColor: String?

  public init(shared: CalendarRead, newYork: CalendarRead, sharedColor: String? = nil, newYorkColor: String? = nil) {
    self.shared = shared
    self.newYork = newYork
    self.sharedColor = sharedColor
    self.newYorkColor = newYorkColor
  }

  private func events(_ read: CalendarRead) -> [CalendarObservedEvent] {
    if case let .events(events) = read { events } else { [] }
  }

  public var sharedEvents: [CalendarObservedEvent] { events(shared) }
  public var newYorkOnly: [CalendarObservedEvent] {
    let keys = Set(sharedEvents.map(StayCalendarProjection.dismissalKey))
    var seen = keys
    return events(newYork).filter { seen.insert(StayCalendarProjection.dismissalKey(for: $0)).inserted }
  }

  public var all: CalendarRead {
    if case .events = shared { return .events(sharedEvents + newYorkOnly) }
    if case .events = newYork { return .events(newYorkOnly) }
    if case .unavailable(.noCalendarChosen) = shared { return newYork }
    return shared
  }

  public func color(for event: CalendarObservedEvent) -> String? {
    let key = StayCalendarProjection.dismissalKey(for: event)
    return sharedEvents.contains { StayCalendarProjection.dismissalKey(for: $0) == key } ? sharedColor : newYorkColor
  }

  public var problems: [String] {
    [("Read from", shared), ("My New York calendar", newYork)].compactMap { name, read in
      guard case let .unavailable(reason) = read, reason != .noCalendarChosen else { return nil }
      return "\(name): \(StayCalendarProjection.unavailableMessage(for: reason))"
    }
  }
}
