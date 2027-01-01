import BrightLightsSchema
import Foundation

/// Possible Bookings in three groups by what to do (ADR-0008 Amendment 6 D9), each row led by the date that
/// matters.
public struct PossibleBookings: Sendable {
  public enum OpenNow: Identifiable, Sendable {
    case pin(BookingOpening)
    /// A table that can be tried now.
    case table(TableTry)

    public var id: String {
      switch self {
      case let .pin(pin): "now-pin:" + pin.id
      // A try can be here and in Opening at once, so the two ids differ.
      case let .table(table): "now-table:" + table.id
      }
    }
  }

  public enum Opening: Identifiable, Sendable {
    case pin(BookingOpening)
    case table(TableTry, opensAt: Date)
    case sale(WhatsOnItem, onSaleAt: Date)

    public var id: String {
      switch self {
      case let .pin(pin): "pin:" + pin.id
      case let .table(table, _): "table:" + table.id
      case let .sale(item, _): "sale:\(item.id)"
      }
    }

    public var date: Date {
      switch self {
      case let .pin(pin): pin.opensAt
      case let .table(_, date), let .sale(_, date): date
      }
    }
  }

  public enum Closing: Identifiable, Sendable {
    case run(WhatsOnItem, closesAt: Date, visitsBefore: Int)
    case place(Place, endsOn: Date, visitsBefore: Int)

    public var id: String {
      switch self {
      case let .run(item, _, _): "run:\(item.id)"
      case let .place(place, _, _): "place:\(place.id)"
      }
    }

    public var date: Date {
      switch self {
      case let .run(_, date, _), let .place(_, date, _): date
      }
    }
  }

  public let openNow: [OpenNow]
  public let opening: [Opening]
  public let closing: [Closing]
  public let outsideVisits: [WhatsOnItem]

  public var isEmpty: Bool { openNow.isEmpty && opening.isEmpty && closing.isEmpty && outsideVisits.isEmpty }

  public init(_ bookings: ComingUpBookings, deadlines: WhatsOnDeadlines, outsideVisits: [WhatsOnItem] = [], now: Date) {
    // A try waiting on a later night can still have nights open now, and nothing bookable is hidden
    // (ADR-0025 Amendment 1 D1).
    let partlyOpen = bookings.waiting.compactMap { row -> TableTry? in
      guard case let .table(table, _) = row, !table.openDays(now: now).isEmpty else { return nil }
      return table
    }
    // The soonest night first, then by name.
    openNow = (bookings.openPins.map(OpenNow.pin) + (bookings.openTables + partlyOpen).map(OpenNow.table)).sorted {
      func key(_ row: OpenNow) -> (Date, String) {
        switch row {
        case let .pin(pin): (pin.day, pin.place.name)
        case let .table(table): (table.openDays(now: now).first ?? .distantFuture, table.place.name)
        }
      }
      let (lhs, rhs) = (key($0), key($1))
      return lhs.0 == rhs.0 ? NameOrder.areInIncreasingOrder(lhs.1, rhs.1) : lhs.0 < rhs.0
    }
    let waiting = bookings.waiting.map { row -> Opening in
      switch row {
      case let .pin(pin): .pin(pin)
      case let .table(table, date): .table(table, opensAt: date)
      }
    }
    let sales = deadlines.onSale.compactMap { item in
      item.listing.onSaleAt.map { Opening.sale(item, onSaleAt: $0) }
    }
    opening = (waiting + sales).sorted { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }
    let runs = deadlines.closing.compactMap { deadline in
      deadline.item.listing.closesAt.map {
        Closing.run(deadline.item, closesAt: $0, visitsBefore: deadline.staysBeforeClose)
      }
    }
    let places = deadlines.ending.map {
      Closing.place($0.place, endsOn: $0.endsOn, visitsBefore: $0.staysBefore)
    }
    closing = (runs + places).sorted { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }
    let alreadyShown = Set(deadlines.onSale.map(\.id) + deadlines.closing.map { $0.item.id })
    self.outsideVisits = outsideVisits.filter { !alreadyShown.contains($0.id) }.sorted {
      let lhsDate = $0.listing.startsAt <= now ? ($0.listing.closesAt ?? $0.listing.startsAt) : $0.listing.startsAt
      let rhsDate = $1.listing.startsAt <= now ? ($1.listing.closesAt ?? $1.listing.startsAt) : $1.listing.startsAt
      return lhsDate == rhsDate ? NameOrder.areInIncreasingOrder($0.listing.title, $1.listing.title) : lhsDate < rhsDate
    }
  }
}

/// The one line of detail under a Possible Bookings row's name. The row's date is on its tile.
public enum BookingRowText {
  /// "For Tue, Nov 3", or "For Nov 2 onward".
  public static func openNow(_ opening: BookingOpening) -> String {
    switch opening.scope {
    case let .day(day): "For \(night(day))"
    case let .onward(day): "For \(monthDay(day)) onward"
    }
  }

  /// The nights left to try for: while some are still to open, only the ones that already have.
  public static func openNow(_ table: TableTry, now: Date) -> String {
    TableTry.dayRanges(table.nextOpening(now: now) == nil ? table.upcomingDays(now: now) : table.openDays(now: now))
  }

  /// "Monday 8:00 AM · for Mon, Nov 2".
  public static func opening(
    _ opening: BookingOpening, deviceTimeZone: TimeZone = .current, locale: Locale = .current
  ) -> String {
    let when = moment(opening.opensAt, place: opening.place, deviceTimeZone: deviceTimeZone, locale: locale)
    let target = switch opening.scope {
    case let .day(day): "for \(night(day))"
    case let .onward(day): "for \(monthDay(day)) onward"
    }
    return "\(when) · \(target)"
  }

  /// A try's next opening, and the nights still to come that it opens. Nil once every night has opened.
  public static func opening(
    _ table: TableTry, now: Date, deviceTimeZone: TimeZone = .current, locale: Locale = .current
  ) -> String? {
    guard let next = table.nextOpening(now: now) else { return nil }
    let when = moment(next.opensAt, place: table.place, deviceTimeZone: deviceTimeZone, locale: locale)
    let target = TableTry.dayRanges(next.days, format: night, separator: " and ")
    return "\(when) · for \(target)"
  }

  /// "On sale Wednesday · Pretend Ballroom". The weekday is New York's, like the tile.
  public static func onSale(_ date: Date, venue: String, locale: Locale = .current) -> String {
    let style = Date.FormatStyle(locale: locale, timeZone: BookingOpening.newYorkCalendar.timeZone)
    return "On sale \(date.formatted(style.weekday(.wide))) · \(venue)"
  }

  /// "Pretend Cinema · your last visit before it closes". A place has no venue to name.
  public static func closing(venue: String?, visitsBefore: Int, ends: String = "closes") -> String {
    let note = switch visitsBefore {
    case 0: "before your next visit"
    case 1: "your last visit before it \(ends)"
    default: "\(visitsBefore) visits before it \(ends)"
    }
    guard let venue else { return note.prefix(1).uppercased() + note.dropFirst() }
    return "\(venue) · \(note)"
  }

  public static func outsideVisit(
    _ item: WhatsOnItem, stays: [Stay], now: Date, calendar suppliedCalendar: Calendar? = nil
  ) -> String {
    var calendar = suppliedCalendar ?? Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    var parts: [String] = []
    if item.reaction?.kind == .booked { parts.append("Booked") }
    if let badge = item.badge { parts.append(badge) }
    parts.append(item.sourceName)
    if let close = item.listing.closesAt {
      let date = close.formatted(Date.FormatStyle(locale: Locale(identifier: "en_US"), timeZone: calendar.timeZone).month(.abbreviated).day())
      parts.append("through \(date)")
    }
    if let nearest = nearestStay(to: item.listing, stays: stays, now: now, calendar: calendar) {
      parts.append(nearest)
    }
    return parts.joined(separator: " · ")
  }

  /// A stay still to end that's within three days: a longer one would catch the listing. A run is measured from its
  /// last day before a stay, and from its first day after one.
  private static func nearestStay(to listing: Listing, stays: [Stay], now: Date, calendar: Calendar) -> String? {
    let today = calendar.startOfDay(for: now)
    let first = calendar.startOfDay(for: listing.startsAt)
    let close = calendar.startOfDay(for: listing.closesAt ?? listing.startsAt)
    let choices = stays.compactMap { stay -> (distance: Int, arrival: Date, text: String)? in
      let arrival = calendar.startOfDay(for: stay.arrivesOn)
      let last = StayWindows.lastDay(of: stay, calendar: calendar)
      guard last >= today else { return nil }
      if close < arrival {
        let distance = calendar.dateComponents([.day], from: close, to: arrival).day ?? 0
        return (distance, arrival, "\(distance) day\(distance == 1 ? "" : "s") before \(StayWindows.title(stay, calendar: calendar))")
      }
      if first > last {
        let distance = calendar.dateComponents([.day], from: last, to: first).day ?? 0
        return (distance, arrival, "\(distance) day\(distance == 1 ? "" : "s") after \(StayWindows.title(stay, calendar: calendar))")
      }
      return nil
    }.filter { $0.distance <= 3 }
    return choices.sorted { $0.distance == $1.distance ? $0.arrival > $1.arrival : $0.distance < $1.distance }.first?.text
  }

  /// The weekday and time in the device's zone, with the place's own time named when the zones differ.
  private static func moment(_ date: Date, place: Place, deviceTimeZone: TimeZone, locale: Locale) -> String {
    let day = Date.FormatStyle(locale: locale, timeZone: deviceTimeZone).weekday(.wide)
    let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: deviceTimeZone)
    let value = "\(date.formatted(day)) \(date.formatted(time))"
    return value + BookingOpening.placeTime(date, place: place, deviceTimeZone: deviceTimeZone, locale: locale)
  }

  private static func night(_ date: Date) -> String { formatted(date, "EEE, MMM d") }

  private static func monthDay(_ date: Date) -> String { formatted(date, "MMM d") }

  private static func formatted(_ date: Date, _ pattern: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = BookingOpening.newYorkCalendar.timeZone
    formatter.dateFormat = pattern
    return formatter.string(from: date)
  }
}
