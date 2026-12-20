import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Foundation

/// An intentionally lossy, display-only projection: it retains event identity and time while omitting notes,
/// recurrence rules, availability, and other source details that the stay plan does not display or act on.
public struct StayCalendarProjection: Sendable {
  public struct Day: Identifiable, Sendable {
    public let date: Date
    public let events: [Row]
    public var id: Date { date }
  }

  public struct Row: Identifiable, Sendable {
    public let event: CalendarObservedEvent
    public let start: Date?
    public let isAllDay: Bool
    public let matchedListingID: UUID?
    public let matchedPlaceID: UUID?
    public let offer: Offer?
    public var id: String { event.id + "|" + event.temporal.identityDescription }
  }

  public enum Offer: Equatable, Sendable {
    case markBooked(UUID)
    case pinPlace(UUID, day: Date, meal: Meal?)
  }

  public enum TimelineRow: Identifiable, Sendable {
    case calendar(Row)
    case booking(WhatsOnItem)
    case place(StayPlanPlace)

    public var id: String {
      switch self {
      case let .calendar(row): "calendar|\(row.id)"
      case let .booking(item): "booking|\(item.listing.id.uuidString)"
      case let .place(item): "place|\(item.id.uuidString)"
      }
    }
  }

  public let days: [Day]
  public let unavailable: CalendarUnavailable?

  /// Days with a listing or an unmatched calendar event, in display order.
  public static func shownDates(listingDays: [Date], calendarDays: [Day], from start: Date) -> [Date] {
    let eventDays = calendarDays.filter { $0.events.contains { $0.matchedListingID == nil } }.map(\.date)
    return Set(listingDays + eventDays).filter { $0 >= start }.sorted()
  }

  public init(
    read: CalendarRead, stay: Stay, plan: StayPlanProjection, places: [Place], listings: [Listing],
    sources: [Source], reactions: [Reaction], dismissed: Set<String>, calendar: Calendar
  ) {
    guard case let .events(events) = read else {
      if case let .unavailable(reason) = read {
        days = []; unavailable = reason
      } else {
        days = []; unavailable = nil
      }
      return
    }
    var newYork = calendar
    newYork.timeZone = TimeZone(identifier: "America/New_York") ?? calendar.timeZone
    let start = newYork.startOfDay(for: stay.arrivesOn)
    let end = newYork.startOfDay(for: StayRules.departureDate(stay.departure, arrival: start, calendar: newYork))
    let dates = sequence(first: start) { newYork.date(byAdding: .day, value: 1, to: $0) }
      .prefix(while: { $0 <= end })
    let sourceNames = Dictionary(sources.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    var latestReaction: [UUID: Reaction] = [:]
    for reaction in reactions {
      if let old = latestReaction[reaction.listingID],
        old.updatedAt > reaction.updatedAt ||
          (old.updatedAt == reaction.updatedAt && old.id.uuidString > reaction.id.uuidString) { continue }
      latestReaction[reaction.listingID] = reaction
    }
    let listed = listings.filter { listing in
      guard let kind = latestReaction[listing.id]?.kind else { return false }
      return kind == .kept || kind == .interested || kind == .booked
    }
    let rows = events.filter { event in !(event.notes.map(BookingCalendarPlan.markerIsPresent) ?? false) }
      .flatMap { event -> [(Date, Row)] in
        Self.days(for: event.temporal, calendar: newYork).compactMap { day in
          guard day >= start, day <= end else { return nil }
          let dismissedKey = Self.dismissalKey(for: event)
          let candidates = Self.matches(
            event: event, day: day, places: places, listings: listed, sourceNames: sourceNames,
            plan: plan, calendar: newYork
          )
          let offer: Offer? = dismissed.contains(dismissedKey) ? nil : candidates.offer
          return (day, Row(
            event: event, start: Self.start(for: event.temporal, calendar: newYork),
            isAllDay: event.isAllDay, matchedListingID: candidates.listingID,
            matchedPlaceID: candidates.placeID, offer: offer
          ))
        }
      }
    self.days = dates.map { day in
      Day(date: day, events: rows.filter { $0.0 == day }.map(\.1).sorted {
        switch ($0.isAllDay, $1.isAllDay, $0.start, $1.start) {
        case (true, false, _, _): true
        case (false, true, _, _): false
        case (_, _, let lhs?, let rhs?): lhs == rhs ? $0.event.title < $1.event.title : lhs < rhs
        default: $0.event.title < $1.event.title
        }
      })
    }
    unavailable = nil
  }

  public static func dismissalKey(for event: CalendarObservedEvent) -> String {
    "\(event.externalIdentifier ?? event.id)|\(event.temporal.identityDescription)"
  }

  /// Whether an event names any listing or place. Home commitment filtering uses the same candidate search as the
  /// stay plan, but considers every canonical listing rather than only listings with a household reaction.
  public static func hasMatchingCandidate(
    event: CalendarObservedEvent, places: [Place], listings: [Listing], sources: [Source], calendar: Calendar
  ) -> Bool {
    var newYork = calendar
    newYork.timeZone = TimeZone(identifier: "America/New_York") ?? calendar.timeZone
    let sourceNames = Dictionary(sources.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    return Self.days(for: event.temporal, calendar: newYork).contains { day in
      let candidates = Self.matchingCandidates(
        event: event, day: day, places: places, listings: listings, sourceNames: sourceNames, calendar: newYork
      )
      return !candidates.listings.isEmpty || !candidates.places.isEmpty
    }
  }

  public static func readDismissals(from value: String) -> [String: Date] {
    guard let data = value.data(using: .utf8),
      let values = try? JSONDecoder().decode([String: Date].self, from: data) else { return [:] }
    return values
  }

  public static func encodedDismissals(_ values: [String: Date]) -> String? {
    guard let data = try? JSONEncoder().encode(values) else { return nil }
    return String(data: data, encoding: .utf8)
  }

  public static func prunedDismissals(
    _ values: [String: Date], now: Date, calendar: Calendar
  ) -> [String: Date] {
    let cutoff = calendar.date(byAdding: .day, value: -120, to: now) ?? .distantPast
    return values.filter { $0.value >= cutoff }
  }

  private static func days(for temporal: CalendarEventTime, calendar: Calendar) -> [Date] {
    guard let first = temporal.startDate(in: calendar.timeZone).date(in: calendar.timeZone) else { return [] }
    var last = first
    if case let .allDay(_, endExclusive) = temporal {
      last = endExclusive.adding(days: -1)?.date(in: calendar.timeZone) ?? first
    }
    guard last >= first else { return [] }
    var result: [Date] = []
    var cursor = calendar.startOfDay(for: first)
    while cursor <= calendar.startOfDay(for: last) {
      result.append(cursor)
      guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
      cursor = next
    }
    return result
  }

  private static func start(for temporal: CalendarEventTime, calendar: Calendar) -> Date? {
    switch temporal {
    case let .absolute(start, _, _): start
    case let .floating(start, _): start.instant(in: calendar.timeZone)
    case .allDay: nil
    }
  }

  private static func matches(
    event: CalendarObservedEvent, day: Date, places: [Place], listings: [Listing], sourceNames: [UUID: String],
    plan: StayPlanProjection, calendar: Calendar
  ) -> (listingID: UUID?, placeID: UUID?, offer: Offer?) {
    let candidates = matchingCandidates(
      event: event, day: day, places: places, listings: listings, sourceNames: sourceNames, calendar: calendar
    )
    let listingCandidates = candidates.listings
    let placeCandidates = candidates.places
    guard listingCandidates.count <= 1 else { return (nil, nil, nil) }
    if let listing = listingCandidates.first {
      if latestReactionIsBooked(listing.id, in: plan) { return (listing.id, nil, nil) }
      return (listing.id, nil, .markBooked(listing.id))
    }
    guard placeCandidates.count <= 1 else { return (nil, nil, nil) }
    guard let place = placeCandidates.first else { return (nil, nil, nil) }
    if plan.days.first(where: { $0.date == day })?.places.contains(where: { $0.place.id == place.id }) == true {
      return (nil, place.id, nil)
    }
    return (nil, place.id, .pinPlace(place.id, day: day, meal: meal(for: event.temporal, calendar: calendar)))
  }

  private static func matchingCandidates(
    event: CalendarObservedEvent, day: Date, places: [Place], listings: [Listing], sourceNames: [UUID: String],
    calendar: Calendar
  ) -> (listings: [Listing], places: [Place]) {
    let texts = [event.title, event.location ?? ""].map(normalized)
    let eventStart = start(for: event.temporal, calendar: calendar)
    let listingCandidates = listings.filter { listing in
      guard let eventStart, calendar.isDate(listing.startsAt, inSameDayAs: day),
        calendar.isDate(eventStart, inSameDayAs: day), abs(listing.startsAt.timeIntervalSince(eventStart)) <= 60 * 60
      else { return false }
      let names = [sourceNames[listing.sourceID], listing.room, listing.title, firstPerformer(listing.performers)]
        .compactMap { $0 }.map(normalized).filter { !$0.isEmpty }
      return names.contains { name in texts.contains(where: { $0.contains(name) }) }
    }
    let placeCandidates = places.filter { place in
      let name = normalized(place.name)
      guard name.count >= 4 else { return false }
      let byName = texts.contains { $0.contains(name) }
      let byCoordinate = event.latitude.flatMap { lat in
        event.longitude.map { lon in distance(lat, lon, place.latitude, place.longitude) <= 100 }
      } ?? false
      return byName || byCoordinate
    }
    return (listingCandidates, placeCandidates)
  }

  private static func latestReactionIsBooked(_ id: UUID, in plan: StayPlanProjection) -> Bool {
    plan.days.contains { $0.bookings.contains { $0.listing.id == id } }
  }

  public static func meal(for temporal: CalendarEventTime, calendar: Calendar) -> Meal? {
    guard let start = start(for: temporal, calendar: calendar) else { return nil }
    let hour = calendar.component(.hour, from: start)
    if hour < 11 { return .breakfast }
    if hour < 15 { return .lunch }
    if hour < 22 { return .dinner }
    return .lateNight
  }

  /// Merges timed calendar events, bookings, and meal-pinned places for one day.
  /// All-day rows lead; callers append errands and places without a meal afterward.
  public static func timelineRows(
    calendarEvents: [Row], bookings: [WhatsOnItem], places: [StayPlanPlace], on day: Date,
    calendar: Calendar
  ) -> [TimelineRow] {
    struct Positioned {
      let row: TimelineRow
      let date: Date
      let rank: Int
      let tieBreak: String
    }

    let calendarRows = calendarEvents.map { row in
      Positioned(row: .calendar(row), date: row.start ?? .distantPast, rank: 0, tieBreak: row.event.title)
    }
    let bookingRows = bookings.map { item in
      Positioned(row: .booking(item), date: item.listing.startsAt, rank: 1, tieBreak: item.listing.title)
    }
    let placeRows = places.compactMap { item -> Positioned? in
      guard let meal = item.item.meal else { return nil }
      // The stay plan anchors meal rows at their windows: breakfast 00:00, lunch 11:00, dinner 15:00, late night 22:00.
      let hour: Int
      switch meal {
      case .breakfast: hour = 0
      case .lunch: hour = 11
      case .dinner: hour = 15
      case .lateNight: hour = 22
      }
      guard let date = calendar.date(byAdding: .hour, value: hour, to: calendar.startOfDay(for: day)) else {
        return nil
      }
      return Positioned(row: .place(item), date: date, rank: 2, tieBreak: item.place.name)
    }

    return (calendarRows + bookingRows + placeRows).sorted {
      if $0.date != $1.date { return $0.date < $1.date }
      if $0.rank != $1.rank { return $0.rank < $1.rank }
      let comparison = NameOrder.compare($0.tieBreak, $1.tieBreak)
      return comparison == .orderedSame ? $0.row.id < $1.row.id : comparison == .orderedAscending
    }.map(\.row)
  }

  public static func unavailableMessage(for reason: CalendarUnavailable) -> String {
    switch reason {
    case .noCalendarChosen, .calendarMissing: "Choose a calendar in Settings to see it here"
    case .noAccess: "Allow calendar access in Settings"
    case .failed: "Can't read the calendar right now"
    }
  }

  private static func firstPerformer(_ encoded: String) -> String? {
    (try? JSONDecoder().decode([String].self, from: Data(encoded.utf8)))?.first
  }

  private static func normalized(_ text: String) -> String {
    let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    let words = folded.unicodeScalars.map { CharacterSet.punctuationCharacters.contains($0) ? "" : String($0) }
      .joined().split(whereSeparator: \.isWhitespace).map(String.init)
    let withoutThe = words.first == "the" ? words.dropFirst() : words[...]
    return withoutThe.joined(separator: " ")
  }

  private static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
    let radians = Double.pi / 180
    let dLat = (lat2 - lat1) * radians
    let dLon = (lon2 - lon1) * radians
    let value = sin(dLat / 2) * sin(dLat / 2)
      + cos(lat1 * radians) * cos(lat2 * radians) * sin(dLon / 2) * sin(dLon / 2)
    return 6_371_000 * 2 * atan2(sqrt(value), sqrt(1 - value))
  }
}

private extension BookingCalendarPlan {
  static func markerIsPresent(_ notes: String) -> Bool {
    notes.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(marker)
  }
}
