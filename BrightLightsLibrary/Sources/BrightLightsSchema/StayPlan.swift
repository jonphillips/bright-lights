import CryptoKit
import Foundation
import SQLiteData

@Table
public struct StayPlanItem: Identifiable, Equatable, Sendable {
  public let id: UUID
  public var stayID: Stay.ID
  public var placeID: Place.ID
  public var day: Date?
  public var meal: Meal?
  public var authorID: UUID?
  public var createdAt: Date
  public var updatedAt: Date

  public init(
    id: UUID, stayID: UUID, placeID: UUID, day: Date? = nil, meal: Meal? = nil,
    authorID: UUID? = nil, createdAt: Date = .now, updatedAt: Date = .now
  ) {
    self.id = id
    self.stayID = stayID
    self.placeID = placeID
    self.day = day
    self.meal = meal
    self.authorID = authorID
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }

  public static func id(stayID: UUID, placeID: UUID) -> UUID {
    let input = "\(stayID.uuidString)|\(placeID.uuidString)"
    var bytes = Array(SHA256.hash(data: Data(input.utf8)).prefix(16))
    bytes[6] = (bytes[6] & 0x0f) | 0x80
    bytes[8] = (bytes[8] & 0x3f) | 0x80
    return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
      bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
  }
}

public enum StayPlanOperations {
  /// Pinning a place the stay had skipped takes the skip back: a skipped place has no pin (ADR-0025 D5).
  @discardableResult
  public static func pin(
    placeID: UUID, to stayID: UUID, day: Date? = nil, meal: Meal? = nil,
    authorID: UUID? = nil, now: Date = .now, in db: Database
  ) throws -> StayPlanItem? {
    guard let stay = try Stay.find(stayID).fetchOne(db),
      let place = try Place.find(placeID).fetchOne(db), place.householdID == stay.householdID else { return nil }
    let id = StayPlanItem.id(stayID: stayID, placeID: placeID)
    let item = StayPlanItem(
      id: id, stayID: stayID, placeID: placeID,
      day: day.map { StayRules.normalized($0, calendar: Calendar(identifier: .gregorian)) },
      meal: meal, authorID: authorID, createdAt: try StayPlanItem.find(id).fetchOne(db)?.createdAt ?? now,
      updatedAt: now
    )
    try StayPlanItem.upsert { StayPlanItem.Draft(item) }.execute(db)
    let outcomeID = TableOutcome.id(stayID: stayID, placeID: placeID)
    if try TableOutcome.find(outcomeID).fetchOne(db)?.outcome == .skipped {
      try TableOutcome.find(outcomeID).delete().execute(db)
    }
    return item
  }

  public static func remove(placeID: UUID, from stayID: UUID, in db: Database) throws {
    let outcomeID = TableOutcome.id(stayID: stayID, placeID: placeID)
    if try TableOutcome.find(outcomeID).fetchOne(db)?.outcome == .booked {
      try TableOutcome.find(outcomeID).delete().execute(db)
    }
    try StayPlanItem.find(StayPlanItem.id(stayID: stayID, placeID: placeID)).delete().execute(db)
  }

  /// Pins the place to `stayID` and, when it came from a different stay, removes the old pin in the same write.
  @discardableResult
  public static func repin(
    placeID: UUID, from oldStayID: UUID, to stayID: UUID, day: Date? = nil, meal: Meal? = nil,
    authorID: UUID? = nil, now: Date = .now, in db: Database
  ) throws -> StayPlanItem? {
    guard let item = try pin(placeID: placeID, to: stayID, day: day, meal: meal, authorID: authorID, now: now, in: db)
    else { return nil }
    if oldStayID != stayID { try remove(placeID: placeID, from: oldStayID, in: db) }
    return item
  }

  @discardableResult
  public static func moveNotGotToNextStay(
    from stayID: UUID, visits: [PlaceVisit], authorID: UUID?, now: Date = .now, in db: Database
  ) throws -> Int {
    guard let stay = try Stay.find(stayID).fetchOne(db) else { return 0 }
    let calendar = Calendar.newYork
    let start = calendar.startOfDay(for: stay.arrivesOn)
    let end = calendar.startOfDay(for: StayRules.departureDate(stay.departure, arrival: start, calendar: calendar))
    let today = calendar.startOfDay(for: now)
    guard end < today,
      let next = Stay.next(after: stay, in: try Stay.where({ $0.householdID.eq(stay.householdID) }).fetchAll(db),
        now: now, calendar: calendar) else { return 0 }
    let rows = try StayPlanItem.where { $0.stayID.eq(stayID) }.fetchAll(db)
    var moved = 0
    for row in rows {
      guard !visits.contains(where: {
        $0.placeID == row.placeID && calendar.startOfDay(for: $0.day) >= start && calendar.startOfDay(for: $0.day) <= end
      }),
        try Place.find(row.placeID).fetchOne(db) != nil,
        try StayPlanItem.find(StayPlanItem.id(stayID: next.id, placeID: row.placeID)).fetchOne(db) == nil,
        try TableOutcome.find(TableOutcome.id(stayID: next.id, placeID: row.placeID)).fetchOne(db)?.outcome != .skipped
      else { continue }
      if try pin(placeID: row.placeID, to: next.id, meal: row.meal, authorID: authorID, now: now, in: db) != nil {
        moved += 1
      }
    }
    return moved
  }
}

public extension Stay {
  /// The stay's first through last day, as start-of-day dates in `calendar`.
  func dayRange(calendar: Calendar) -> ClosedRange<Date> {
    let start = calendar.startOfDay(for: arrivesOn)
    let end = calendar.startOfDay(for: StayRules.departureDate(departure, arrival: start, calendar: calendar))
    return start...Swift.max(start, end)
  }

  func pinDay(_ date: Date?, calendar: Calendar) -> Date? {
    date.map(calendar.startOfDay(for:)).flatMap { dayRange(calendar: calendar).contains($0) ? $0 : nil }
  }

  static func next(after stay: Stay, in stays: [Stay], now: Date, calendar: Calendar) -> Stay? {
    let end = stay.dayRange(calendar: calendar).upperBound
    let today = calendar.startOfDay(for: now)
    return stays.filter {
      let range = $0.dayRange(calendar: calendar)
      return $0.householdID == stay.householdID && range.lowerBound > end && range.upperBound >= today
    }.sorted {
      if $0.arrivesOn != $1.arrivesOn { return $0.arrivesOn < $1.arrivesOn }
      return $0.id.uuidString < $1.id.uuidString
    }.first
  }

  /// The day of `date` when it falls within the stay, otherwise the nearest day of the stay.
  func clampedDay(_ date: Date, calendar: Calendar) -> Date {
    let range = dayRange(calendar: calendar)
    return Swift.min(Swift.max(calendar.startOfDay(for: date), range.lowerBound), range.upperBound)
  }
}

public struct StayPlanPlace: Identifiable, Sendable {
  public let item: StayPlanItem
  public let place: Place
  public let day: Date?
  public let visit: PlaceVisit?
  public var id: UUID { item.id }
}

public struct StayPlanSeasonalOffer: Identifiable, Sendable {
  public let place: Place
  public let endsOn: Date?
  public var id: UUID { place.id }
}

public struct StayPlanDay: Identifiable, Sendable {
  public let date: Date
  public let bookings: [WhatsOnItem]
  public let options: [WhatsOnItem]
  public let places: [StayPlanPlace]
  public var id: Date { date }
}

public struct StayPlanProjection: Sendable {
  public let days: [StayPlanDay]
  public let running: [WhatsOnItem]
  public let extraDay: WhatsOnDay?
  public let thisStay: [StayPlanPlace]
  public let onOnlyNow: [StayPlanSeasonalOffer]
  public let didntGetTo: [StayPlanPlace]
  public let nextStay: Stay?
  public let isEnded: Bool

  public init(
    stay: Stay, stays: [Stay], places: [Place], planItems: [StayPlanItem], visits: [PlaceVisit],
    listings: [Listing], sources: [Source], reactions: [Reaction], now: Date, calendar: Calendar
  ) {
    var calendar = calendar
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let start = calendar.startOfDay(for: stay.arrivesOn)
    let end = calendar.startOfDay(for: StayRules.departureDate(stay.departure, arrival: start, calendar: calendar))
    let today = calendar.startOfDay(for: now)
    nextStay = Stay.next(after: stay, in: stays, now: now, calendar: calendar)
    isEnded = end < today

    let bookings = Self.bookings(listings: listings, sources: sources, reactions: reactions, start: start, end: end, calendar: calendar)

    let inStayVisits = visits.filter { $0.day >= start && $0.day < calendar.date(byAdding: .day, value: 1, to: end)! }
    let latestVisitByPlace = Self.latestVisits(inStayVisits)
    let placeByID = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let rows = planItems.filter { $0.stayID == stay.id }.compactMap { item -> StayPlanPlace? in
      guard let place = placeByID[item.placeID] else { return nil }
      let validDay = stay.pinDay(item.day, calendar: calendar)
      return StayPlanPlace(item: item, place: place, day: validDay, visit: latestVisitByPlace[place.id] ?? nil)
    }
    let visitedIDs = Set(inStayVisits.map(\.placeID))
    thisStay = rows.filter { $0.day == nil }.sorted(by: Self.placeOrder)
    didntGetTo = isEnded ? rows.filter { !visitedIDs.contains($0.place.id) }.sorted(by: Self.placeOrder) : []

    var dayDates: [Date] = []
    var cursor = start
    while cursor <= end {
      dayDates.append(cursor)
      cursor = calendar.date(byAdding: .day, value: 1, to: cursor)!
    }
    let group = WhatsOnProjection.stayListings(stay, listings: listings, sources: sources, reactions: reactions, now: now, calendar: calendar)
    let optionsByDay = Self.optionsByDay(group)
    running = group.running.filter { $0.reaction?.kind.isPicked == true }
    extraDay = group.extraDay.flatMap(Self.optionsDay)
    let placesByDay = Dictionary(grouping: rows.filter { $0.day != nil }, by: { $0.day! })
    let bookingsByDay = Dictionary(grouping: bookings, by: { calendar.startOfDay(for: $0.listing.startsAt) })
    days = dayDates.map { date in
      StayPlanDay(
        date: date,
        bookings: (bookingsByDay[date] ?? []).sorted { $0.listing.startsAt < $1.listing.startsAt },
        options: optionsByDay[date] ?? [],
        places: (placesByDay[date] ?? []).sorted(by: Self.placeOrder)
      )
    }

    let pinnedIDs = Set(rows.map { $0.place.id })
    onOnlyNow = places.compactMap { place -> StayPlanSeasonalOffer? in
      guard !pinnedIDs.contains(place.id), case .toTry = place.standing, place.when != .always
      else { return nil }
      let endDate = Self.seasonEnd(place, from: start, through: end, calendar: calendar)
      return endDate.map { StayPlanSeasonalOffer(place: place, endsOn: $0) }
    }.sorted {
      if $0.endsOn != $1.endsOn { return ($0.endsOn ?? .distantFuture) < ($1.endsOn ?? .distantFuture) }
      return Self.nameOrder($0.place, $1.place)
    }
  }

  private static func bookings(
    listings: [Listing], sources: [Source], reactions: [Reaction], start: Date, end: Date, calendar: Calendar
  ) -> [WhatsOnItem] {
    var reactionsByListing: [UUID: Reaction] = [:]
    for reaction in reactions {
      if let old = reactionsByListing[reaction.listingID],
        old.updatedAt > reaction.updatedAt ||
          (old.updatedAt == reaction.updatedAt && old.id.uuidString > reaction.id.uuidString) { continue }
      reactionsByListing[reaction.listingID] = reaction
    }
    let sourceNames = Dictionary(sources.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    return listings.compactMap { listing -> WhatsOnItem? in
      guard let reaction = reactionsByListing[listing.id], reaction.kind == .booked || reaction.kind == .went,
        listing.closesAt == nil, listing.startsAt >= start, listing.startsAt < calendar.date(byAdding: .day, value: 1, to: end)!
      else { return nil }
      return WhatsOnItem(listing: listing, sourceName: sourceNames[listing.sourceID] ?? "Unknown venue", reaction: reaction,
        badge: reaction.kind == .booked && listing.status != .soldOut ? WhatsOnItem.badge(for: listing, reaction: reaction) : nil)
    }

  }

  private static func optionsDay(_ day: WhatsOnDay) -> WhatsOnDay? {
    let items = day.items.filter { $0.reaction?.kind == .kept || $0.reaction?.kind == .interested }
    return items.isEmpty ? nil : WhatsOnDay(date: day.date, items: items)
  }

  private static func optionsByDay(_ group: WhatsOnStayGroup) -> [Date: [WhatsOnItem]] {
    Dictionary(uniqueKeysWithValues: group.days.compactMap { day in
      optionsDay(day).map { ($0.date, $0.items) }
    })
  }

  private static func seasonEnd(_ place: Place, from start: Date, through end: Date, calendar: Calendar) -> Date? {
    guard place.when != .always else { return nil }
    var day = start
    var lastEnd: Date?
    while day <= end {
      if case let .inSeason(endsOn) = PlaceSeason.resolve(place.when, today: day, calendar: calendar) {
        lastEnd = endsOn
      }
      day = calendar.date(byAdding: .day, value: 1, to: day)!
    }
    return lastEnd
  }

  private static func latestVisits(_ visits: [PlaceVisit]) -> [UUID: PlaceVisit?] {
    Dictionary(grouping: visits, by: \.placeID).mapValues {
      $0.max { lhs, rhs in lhs.day == rhs.day ? lhs.createdAt < rhs.createdAt : lhs.day < rhs.day }
    }
  }

  private static func placeOrder(_ lhs: StayPlanPlace, _ rhs: StayPlanPlace) -> Bool {
    if lhs.item.meal != rhs.item.meal { return (lhs.item.meal?.rawValue ?? "") < (rhs.item.meal?.rawValue ?? "") }
    return nameOrder(lhs.place, rhs.place)
  }

  private static func nameOrder(_ lhs: Place, _ rhs: Place) -> Bool {
    let order = NameOrder.compare(lhs.name, rhs.name)
    return order == .orderedSame ? lhs.id.uuidString < rhs.id.uuidString : order == .orderedAscending
  }
}

private extension Calendar {
  static let newYork: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }()
}

/// A link to a trip in Coming up, with the same option count as the trip.
public struct ComingUpStay: Identifiable, Sendable {
  public let stay: Stay
  public let optionCount: Int
  public let isCurrent: Bool
  public var id: Stay.ID { stay.id }

  public static func upcoming(
    stays: [Stay], listings: [Listing], sources: [Source], reactions: [Reaction], now: Date, calendar: Calendar
  ) -> [ComingUpStay] {
    var calendar = calendar
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let today = calendar.startOfDay(for: now)
    let horizon = calendar.date(byAdding: .day, value: 60, to: today)!
    let current = WhatsOnProjection.currentStay(in: stays, now: now, calendar: calendar)
    return stays.filter {
      let arrival = calendar.startOfDay(for: $0.arrivesOn)
      return $0.id == current?.id || (arrival > today && arrival <= horizon)
    }.sorted {
      if $0.arrivesOn != $1.arrivesOn { return $0.arrivesOn < $1.arrivesOn }
      return $0.id.uuidString < $1.id.uuidString
    }.map { stay in
      let plan = StayPlanProjection(
        stay: stay, stays: stays, places: [], planItems: [], visits: [], listings: listings,
        sources: sources, reactions: reactions, now: now, calendar: calendar
      )
      return ComingUpStay(
        stay: stay, optionCount: plan.days.reduce(0) { $0 + $1.options.count } + (plan.extraDay?.items.count ?? 0),
        isCurrent: stay.id == current?.id
      )
    }
  }
}
