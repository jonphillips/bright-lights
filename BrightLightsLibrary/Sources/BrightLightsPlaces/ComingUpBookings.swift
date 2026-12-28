import CalendarKit
import Foundation

/// The rows to show in Coming up. Stay plans and calendar reconciliation use the original openings.
public struct ComingUpBookings: Equatable, Sendable {
  public enum Waiting: Equatable, Identifiable, Sendable {
    case pin(BookingOpening)
    case table(TableTry, opensAt: Date)

    public var id: String {
      switch self {
      case let .pin(pin): "pin:" + pin.id
      case let .table(table, _): "table:" + table.id
      }
    }

    public var opensAt: Date {
      switch self {
      case let .pin(pin): pin.opensAt
      case let .table(_, date): date
      }
    }

    public var arrival: Date {
      switch self {
      case let .pin(pin): pin.stay.arrivesOn
      case let .table(table, _): table.stay.arrivesOn
      }
    }

    public var placeID: UUID {
      switch self {
      case let .pin(pin): pin.place.id
      case let .table(table, _): table.place.id
      }
    }

    public var event: AppEvent? {
      switch self {
      case let .pin(pin): BookingCalendarPlan.event(for: pin)
      case let .table(table, date): BookingCalendarPlan.event(for: table, opensAt: date)
      }
    }
  }

  public let waiting: [Waiting]
  public let openPins: [BookingOpening]
  public let openTables: [TableTry]

  public init(_ openings: StayOpenings, now: Date) {
    let candidates = openings.pinned.filter { !$0.hasPassed }.map(Waiting.pin)
      + openings.tries.compactMap { table in
        table.nextOpening(now: now).map { Waiting.table(table, opensAt: $0.opensAt) }
      }
    let ordered = candidates.sorted {
      if $0.opensAt != $1.opensAt { return $0.opensAt < $1.opensAt }
      if $0.arrival != $1.arrival { return $0.arrival < $1.arrival }
      return $0.id < $1.id
    }
    var seen = Set<UUID>()
    let selected = ordered.filter { seen.insert($0.placeID).inserted }
    waiting = selected
    openPins = openings.pinned.filter { $0.hasPassed && $0.isShownInComingUp(now: now) }
    let selectedIDs = Set(selected.map(\.id))
    openTables = openings.tries.filter {
      $0.nextOpening(now: now) == nil
        || (!selectedIDs.contains("table:" + $0.id) && !$0.openDays(now: now).isEmpty)
    }
  }

  /// An event must have the app marker and the exact title and start of the proposed event.
  public static func isOnCalendar(_ event: AppEvent, among observed: [CalendarObservedEvent]) -> Bool {
    observed.contains {
      $0.title == event.title && $0.startDate == event.start
        && ($0.notes.map(BookingCalendarPlan.markerIsPresent) ?? false)
    }
  }
}
