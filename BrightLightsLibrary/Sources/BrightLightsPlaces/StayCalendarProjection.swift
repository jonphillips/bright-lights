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
    public var reservationVenue: String? = nil
    public var linkedListingTitle: String? = nil
    public var id: String { event.id + "|" + event.temporal.identityDescription }
  }

  public enum Offer: Equatable, Sendable {
    case markBooked(UUID)
    case addPlace(venue: String)
  }

  public enum TimelineRow: Identifiable, Sendable {
    case calendar(Row)
    case booking(WhatsOnItem, event: Row?)
    case place(StayPlanPlace, event: Row?)
    case reservation(Row, Place)

    public var id: String {
      switch self {
      case let .calendar(row): "calendar|\(row.id)"
      case let .booking(item, _): "booking|\(item.listing.id.uuidString)"
      case let .place(item, _): "place|\(item.id.uuidString)"
      case let .reservation(row, _): "calendar|\(row.id)"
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
    let listed = listings.map { $0.asAttending(latestReaction[$0.id]) }.filter { listing in
      guard let kind = latestReaction[listing.id]?.kind else { return false }
      return kind == .kept || kind == .interested || kind == .booked || kind == .went
    }
    let rows = events.filter { event in !(event.notes.map(BookingCalendarPlan.markerIsPresent) ?? false) }
      .flatMap { event -> [(Date, Row)] in
        Self.days(for: event.temporal, calendar: newYork).compactMap { day in
          guard day >= start, day <= end else { return nil }
          let dismissedKey = Self.dismissalKey(for: event)
          let candidates = Self.matches(
            event: event, day: day, places: places, listings: listed, sourceNames: sourceNames,
            reactions: latestReaction, calendar: newYork
          )
          let isDismissed = dismissed.contains(dismissedKey)
          let offer: Offer? = isDismissed ? nil : candidates.offer
          return (day, Row(
            event: event, start: Self.start(for: event.temporal, calendar: newYork),
            isAllDay: event.isAllDay, matchedListingID: isDismissed ? nil : candidates.listingID,
            matchedPlaceID: isDismissed ? nil : candidates.placeID, offer: offer,
            reservationVenue: Self.reservationVenue(for: event),
            linkedListingTitle: candidates.listingID.flatMap { id in listed.first { $0.id == id }?.title }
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
  /// stay plan, but considers every canonical performance rather than only listings with a household reaction. A run
  /// matches by name alone on any of its days, so it counts only when we picked it.
  public static func hasMatchingCandidate(
    event: CalendarObservedEvent, places: [Place], listings: [Listing], sources: [Source],
    reactions: [Reaction] = [], calendar: Calendar
  ) -> Bool {
    var newYork = calendar
    newYork.timeZone = TimeZone(identifier: "America/New_York") ?? calendar.timeZone
    let sourceNames = Dictionary(sources.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    let latest = Dictionary(grouping: reactions, by: \.listingID).compactMapValues(WhatsOnProjection.latestReaction(in:))
    let listings = listings.map { $0.asAttending(latest[$0.id]) }.filter { $0.closesAt == nil || latest[$0.id]?.kind.isPicked == true }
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
    reactions: [UUID: Reaction], calendar: Calendar
  ) -> (listingID: UUID?, placeID: UUID?, offer: Offer?) {
    let candidates = matchingCandidates(
      event: event, day: day, places: places, listings: listings, sourceNames: sourceNames, calendar: calendar
    )
    let listingCandidates = candidates.listings
    let placeCandidates = candidates.places
    guard listingCandidates.count <= 1 else { return (nil, nil, nil) }
    if let listing = listingCandidates.first {
      let kind = reactions[listing.id]?.kind
      if kind == .went || (kind == .booked && listing.closesAt == nil) { return (listing.id, nil, nil) }
      return (listing.id, nil, .markBooked(listing.id))
    }
    guard placeCandidates.count <= 1 else { return (nil, nil, nil) }
    guard let place = placeCandidates.first else {
      return (nil, nil, reservationVenue(for: event).map { .addPlace(venue: $0) })
    }
    return (nil, place.id, nil)
  }

  private static func matchingCandidates(
    event: CalendarObservedEvent, day: Date, places: [Place], listings: [Listing], sourceNames: [UUID: String],
    calendar: Calendar
  ) -> (listings: [Listing], places: [Place]) {
    let texts = [event.title, event.location ?? ""].map(normalized)
    let eventStart = start(for: event.temporal, calendar: calendar)
    let listingCandidates = listings.filter { listing in
      guard let eventStart, calendar.isDate(eventStart, inSameDayAs: day) else { return false }
      if let close = listing.closesAt {
        guard calendar.startOfDay(for: listing.startsAt) <= day, day <= calendar.startOfDay(for: close) else { return false }
        let names = [listing.title, firstPerformer(listing.performers)].compactMap { $0 }.map(normalized).filter { !$0.isEmpty }
        return names.contains { name in texts.contains(where: { containsWords(name, in: $0) }) }
      }
      guard calendar.isDate(listing.startsAt, inSameDayAs: day) else { return false }
      if case .day = listing.time {
        let names = [listing.title, firstPerformer(listing.performers)].compactMap { $0 }.map(normalized).filter { !$0.isEmpty }
        return names.contains { name in texts.contains(where: { containsWords(name, in: $0) }) }
      }
      guard abs(listing.startsAt.timeIntervalSince(eventStart)) <= 60 * 60 else { return false }
      let names = [sourceNames[listing.sourceID], listing.room, listing.title, firstPerformer(listing.performers)]
        .compactMap { $0 }.map(normalized).filter { !$0.isEmpty }
      return names.contains { name in texts.contains(where: { containsWords(name, in: $0) }) }
    }
    let venue = reservationVenue(for: event)
    let exact = places.filter { place in venue.map { normalized($0) == normalized(place.name) } ?? false }
    let named = places.filter { place in
      let name = normalized(place.name)
      return name.count >= 4 && texts.contains { containsWords(name, in: $0) }
    }
    let longestNames = named.filter { candidate in
      let name = normalized(candidate.name)
      return !named.contains { other in
        let otherName = normalized(other.name)
        return other.id != candidate.id && otherName != name && otherName.contains(name)
      }
    }
    let forwardIDs = Set(longestNames.map(\.id))
    let reverse = places.filter { place in
      guard let venue else { return false }
      let name = normalized(venue)
      return name.count >= 4 && !forwardIDs.contains(place.id) && containsWords(name, in: normalized(place.name))
    }
    let location = streetNormalized(event.location ?? "")
    let addressed = places.filter { place in
      let street = streetNormalized(place.address?.components(separatedBy: ",").first ?? "")
      let first = street.split(separator: " ").first ?? ""
      let digits = first.prefix(while: \.isNumber)
      let suffix = first.dropFirst(digits.count)
      let isHouseNumber = !digits.isEmpty && (suffix.isEmpty || (suffix.count == 1 && suffix.allSatisfy(\.isLetter)))
      return isHouseNumber && containsWords(street, in: location)
    }
    let nearby = venue == nil ? places.filter { place in
      event.latitude.flatMap { lat in
        event.longitude.map { lon in distance(lat, lon, place.latitude, place.longitude) <= 50 }
      } ?? false
    } : []
    let placeCandidates = [exact, longestNames + reverse, addressed, nearby].first { !$0.isEmpty } ?? []
    return (listingCandidates, placeCandidates)
  }

  public static func meal(for temporal: CalendarEventTime, calendar: Calendar) -> Meal? {
    guard let start = start(for: temporal, calendar: calendar) else { return nil }
    let hour = calendar.component(.hour, from: start)
    if hour < 11 { return .breakfast }
    if hour < 15 { return .lunch }
    if hour < 22 { return .dinner }
    return .lateNight
  }

  /// Merges calendar events into their booked listing or day-pinned place.
  public static func timelineRows(
    calendarEvents: [Row], bookings: [WhatsOnItem], places: [StayPlanPlace],
    allPlaces: [Place] = [], on day: Date, calendar: Calendar
  ) -> [TimelineRow] {
    struct Positioned {
      let row: TimelineRow
      let date: Date
      let rank: Int
      let tieBreak: String
    }
    let ordered = calendarEvents.sorted { ($0.start ?? .distantPast, $0.id) < ($1.start ?? .distantPast, $1.id) }
    var consumed: Set<String> = []
    let bookingRows = bookings.map { item in
      let event = ordered.first { $0.matchedListingID == item.listing.id && !consumed.contains($0.id) }
      for match in ordered where match.matchedListingID == item.listing.id { consumed.insert(match.id) }
      let date: Date
      if case .day = item.listing.time { date = event?.start ?? item.listing.startsAt }
      else { date = item.listing.startsAt }
      return Positioned(row: .booking(item, event: event), date: date, rank: 1, tieBreak: item.listing.title)
    }
    let placeRows = places.compactMap { item -> Positioned? in
      let event = ordered.first { $0.matchedPlaceID == item.place.id && !consumed.contains($0.id) }
      if let event { consumed.insert(event.id) }
      guard event != nil || item.item.meal != nil else { return nil }
      let hour: Int
      switch item.item.meal {
      case .breakfast: hour = 0
      case .lunch: hour = 11
      case .dinner: hour = 15
      case .lateNight: hour = 22
      case nil: hour = 0
      }
      let anchor = calendar.date(byAdding: .hour, value: hour, to: calendar.startOfDay(for: day)) ?? day
      return Positioned(row: .place(item, event: event), date: event.map { $0.start ?? .distantPast } ?? anchor,
        rank: 2, tieBreak: item.place.name)
    }
    let pinnedIDs = Set(places.map(\.place.id))
    let calendarRows = ordered.filter { !consumed.contains($0.id) }.map { row in
      if let id = row.matchedPlaceID, !pinnedIDs.contains(id), let place = allPlaces.first(where: { $0.id == id }) {
        return Positioned(row: .reservation(row, place), date: row.start ?? .distantPast, rank: 0, tieBreak: place.name)
      }
      return Positioned(row: .calendar(row), date: row.start ?? .distantPast, rank: 0, tieBreak: row.event.title)
    }
    return (calendarRows + bookingRows + placeRows).sorted {
      if $0.date != $1.date { return $0.date < $1.date }
      if $0.rank != $1.rank { return $0.rank < $1.rank }
      let comparison = NameOrder.compare($0.tieBreak, $1.tieBreak)
      return comparison == .orderedSame ? $0.row.id < $1.row.id : comparison == .orderedAscending
    }.map(\.row)
  }

  public static func unmealedPlaces(_ places: [StayPlanPlace], timeline: [TimelineRow]) -> [StayPlanPlace] {
    let folded = Set(timeline.compactMap { row -> UUID? in
      if case let .place(place, _) = row { return place.id }
      return nil
    })
    return places.filter { $0.item.meal == nil && !folded.contains($0.id) }
  }

  public static func unavailableMessage(for reason: CalendarUnavailable) -> String {
    switch reason {
    case .noCalendarChosen, .calendarMissing: "Choose a calendar in Settings to see it here"
    case .noAccess: "Allow calendar access in Settings"
    case .failed: "Can't read the calendar right now"
    }
  }

  public static func reservationVenue(for event: CalendarObservedEvent) -> String? {
    var title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
    let tails = [#"\s+for\s+\d+$"#, #",\s*party of\s+\d+$"#, #"\s+\(\d+\)$"#,
      #"\s+[-–|]\s+(resy|opentable|tock)$"#]
    var previous: String
    repeat {
      previous = title
      for tail in tails {
        title = title.replacingOccurrences(of: tail, with: "", options: [.regularExpression, .caseInsensitive])
      }
    } while title != previous
    let patterns = [#"^(?:breakfast|brunch|lunch|dinner|supper|drinks)\s+(?:at|@)\s+(.+)$"#,
      #"^reservations?(?: at|:| -| –)\s*(.+)$"#,
      #"^(?:resy|opentable|tock|sevenrooms)\s*[:\-–]\s*(.+)$"#,
      #"^(.+?)\s+(?:reservation|resy|opentable)$"#]
    var venue: String?
    for pattern in patterns {
      guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
        let match = regex.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
        let range = Range(match.range(at: 1), in: title) else { continue }
      venue = String(title[range]); break
    }
    func validVenue(_ value: String?) -> String? {
      guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), value.count >= 2,
        !["breakfast", "brunch", "lunch", "dinner", "supper", "drinks"].contains(normalized(value)) else { return nil }
      return value
    }
    venue = validVenue(venue)
    if venue == nil, let location = event.location {
      let lines = location.components(separatedBy: .newlines)
      let evidence = event.title + " " + (event.notes ?? "")
      if lines.count >= 2, !lines[0].contains(where: \.isNumber),
        evidence.range(of: #"\b(?:resy|opentable|tock|sevenrooms|reservations?)\b"#,
          options: [.regularExpression, .caseInsensitive]) != nil { venue = lines[0] }
    }
    return validVenue(venue)
  }

  private static func containsWords(_ needle: String, in text: String) -> Bool {
    !needle.isEmpty && (" " + text + " ").contains(" " + needle + " ")
  }

  private static func streetNormalized(_ text: String) -> String {
    normalized(text).split(separator: " ").map { word in
      switch word {
      case "avenue": "ave"
      case "street": "st"
      case "place": "pl"
      case "boulevard": "blvd"
      default: String(word)
      }
    }.joined(separator: " ")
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
