import Foundation

public enum WhatsOnFilter: String, CaseIterable, Hashable, Sendable {
  case picked
  case interestedAndBooked
  case booked
  case everything

  public var title: String {
    switch self {
    case .picked: "Picked"
    case .interestedAndBooked: "Interested & booked"
    case .booked: "Booked"
    case .everything: "Everything"
    }
  }
}

public struct WhatsOnItem: Identifiable, Sendable {
  public let listing: Listing
  public let originalListing: Listing
  public let sourceName: String
  public let reaction: Reaction?
  public let badge: String?
  public var id: Listing.ID { listing.id }

  public static func badge(for listing: Listing, reaction: Reaction?) -> String? {
    switch listing.status {
    case .listed: nil
    case .soldOut: "Sold out"
    case .cancelled: reaction == nil ? nil : "Cancelled"
    case .missing: reaction == nil ? nil : "No longer listed"
    }
  }

  public init(listing: Listing, sourceName: String, reaction: Reaction?, badge: String?, originalListing: Listing? = nil) {
    self.originalListing = originalListing ?? listing
    self.listing = listing
    self.sourceName = sourceName
    self.reaction = reaction
    self.badge = badge
  }
}

public struct WhatsOnDay: Identifiable, Sendable {
  public let date: Date
  public let items: [WhatsOnItem]
  public var id: Date { date }

  public init(date: Date, items: [WhatsOnItem]) {
    self.date = date
    self.items = items
  }
}

public struct WhatsOnStayGroup: Identifiable, Sendable {
  public let stay: Stay?
  public let title: String
  public let days: [WhatsOnDay]
  public let extraDay: WhatsOnDay?
  public let running: [WhatsOnItem]
  public var id: String { stay?.id.uuidString ?? title }

  public init(stay: Stay?, title: String, days: [WhatsOnDay], extraDay: WhatsOnDay? = nil, running: [WhatsOnItem]) {
    self.stay = stay
    self.title = title
    self.days = days
    self.extraDay = extraDay
    self.running = running
  }
}

public struct WhatsOnDeadlines: Sendable {
  public let onSale: [WhatsOnItem]
  public let closing: [(item: WhatsOnItem, staysBeforeClose: Int)]
  public let ending: [(place: Place, endsOn: Date, staysBefore: Int)]
}

/// A view-ready, non-persisted projection of listings against the household's stays.
public struct WhatsOnProjection: Sendable {
  public enum WhileHere: Sendable {
    case here(WhatsOnStayGroup)
    case next(WhatsOnStayGroup, daysUntil: Int)
    case noStay

    public var group: WhatsOnStayGroup? {
      switch self {
      case let .here(group), let .next(group, _): group
      case .noStay: nil
      }
    }

    /// The tab's title, which follows what the tab shows.
    public var title: String {
      switch self {
      case .here: "Current Visit"
      case .next, .noStay: "Next Visit"
      }
    }
  }

  public let currentStay: Stay?
  public let nextStay: Stay?
  public let whileHere: WhileHere
  public let showEverythingByWeek: [WhatsOnStayGroup]
  public let deadlines: WhatsOnDeadlines
  public let outsideVisits: [WhatsOnItem]
  public let passedItems: [WhatsOnItem]
  public var passedCount: Int { passedItems.count }

  public init(
    listings: [Listing], sources: [Source], stays: [Stay], reactions: [Reaction], places: [Place] = [],
    now: Date, calendar: Calendar
  ) {
    var calendar = calendar
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let today = calendar.startOfDay(for: now)
    let sortedStays = stays.sorted {
      if $0.arrivesOn != $1.arrivesOn { return $0.arrivesOn < $1.arrivesOn }
      return $0.id.uuidString < $1.id.uuidString
    }
    let current = Self.currentStay(in: sortedStays, now: now, calendar: calendar)
    let next = sortedStays.first { calendar.startOfDay(for: $0.arrivesOn) > today }
    currentStay = current
    nextStay = next
    let allItems = Self.items(listings: CoveredListing.uncovered(listings, sources: sources), sources: sources, reactions: reactions)
    outsideVisits = allItems.filter { item in
      guard [.kept, .interested, .booked].contains(item.reaction?.kind),
        Self.isOn(item.listing, at: now, calendar: calendar)
      else { return false }
      return !sortedStays.contains { Self.stayCovers(item.listing, stay: $0, now: now, calendar: calendar) }
    }.sorted(by: Self.itemOrder)
    passedItems = allItems.filter { $0.reaction?.kind == .pass && Self.isOn($0.listing, at: now, calendar: calendar) }
    if let current {
      let group = Self.stayListings(current, listings: listings, sources: sources, reactions: reactions, now: now, calendar: calendar)
      whileHere = .here(WhatsOnStayGroup(stay: group.stay, title: WhileHere.here(group).title, days: group.days, extraDay: group.extraDay, running: group.running))
    } else if let next {
      let arrival = calendar.startOfDay(for: next.arrivesOn)
      let daysUntil = calendar.dateComponents([.day], from: today, to: arrival).day ?? 0
      whileHere = .next(Self.stayListings(next, listings: listings, sources: sources, reactions: reactions, now: now, calendar: calendar), daysUntil: daysUntil)
    } else {
      whileHere = .noStay
    }
    let windowEnd = calendar.date(byAdding: .day, value: 60, to: today)!
    let allWindowItems = Self.visibleItems(allItems, now: now, calendar: calendar).filter {
      $0.listing.startsAt < windowEnd && ($0.listing.startsAt >= today || ($0.listing.closesAt.map { $0 >= today } ?? false))
    }
    showEverythingByWeek = Self.weekGroups(allWindowItems, today: today, calendar: calendar)
    let deadlineItems = allItems.filter { Self.isListable($0.listing, reaction: $0.reaction) && $0.reaction?.kind.isHidden != true }
    deadlines = Self.makeDeadlines(deadlineItems, places: places, stays: sortedStays, now: now, today: today, windowEnd: windowEnd, calendar: calendar)
  }

  public static func currentStay(in stays: [Stay], now: Date, calendar: Calendar) -> Stay? {
    StayWindows.ribbon(stays: stays, now: now, calendar: calendar).current
  }

  public static func latestReaction(in reactions: [Reaction]) -> Reaction? {
    reactions.max {
      if $0.updatedAt != $1.updatedAt { return $0.updatedAt < $1.updatedAt }
      return $0.id.uuidString < $1.id.uuidString
    }
  }

  private static func items(listings: [Listing], sources: [Source], reactions: [Reaction]) -> [WhatsOnItem] {
    var latestReaction: [Listing.ID: Reaction] = [:]
    for reaction in reactions {
      if let existing = latestReaction[reaction.listingID],
        existing.updatedAt > reaction.updatedAt ||
          (existing.updatedAt == reaction.updatedAt && existing.id.uuidString > reaction.id.uuidString) { continue }
      latestReaction[reaction.listingID] = reaction
    }
    let sourceNames = Dictionary(sources.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    return listings.map { listing in
      let reaction = latestReaction[listing.id]
      return WhatsOnItem(listing: listing.asAttending(reaction), sourceName: sourceNames[listing.sourceID] ?? "Unknown venue",
        reaction: reaction, badge: WhatsOnItem.badge(for: listing, reaction: reaction), originalListing: listing)
    }
  }

  private static func visibleItems(_ items: [WhatsOnItem], now: Date, calendar: Calendar) -> [WhatsOnItem] {
    items.filter { isVisibleInWhatsOn($0.listing, reaction: $0.reaction, now: now, calendar: calendar) }
      .sorted(by: itemOrder)
  }

  /// Whether a listing crosses What's On's visibility boundary at this moment.
  public static func isVisibleInWhatsOn(_ listing: Listing, reaction: Reaction?, now: Date, calendar: Calendar) -> Bool {
    guard isListable(listing, reaction: reaction), reaction?.kind.isHidden != true else { return false }
    return isOn(listing, at: now, calendar: calendar)
  }

  private static func isListable(_ listing: Listing, reaction: Reaction?) -> Bool {
    listing.status == .listed || listing.status == .soldOut || reaction != nil
  }

  public static func stayListings(
    _ stay: Stay, listings: [Listing], sources: [Source], reactions: [Reaction], now: Date, calendar: Calendar
  ) -> WhatsOnStayGroup {
    var calendar = calendar
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let today = calendar.startOfDay(for: now)
    let arrival = calendar.startOfDay(for: stay.arrivesOn)
    let firstDay = max(today, arrival)
    let title = StayWindows.title(stay, calendar: calendar)
    let items = visibleItems(items(listings: CoveredListing.uncovered(listings, sources: sources), sources: sources, reactions: reactions), now: now, calendar: calendar)
    let end = StayWindows.lastDay(of: stay, calendar: calendar)
    let displayEnd = stay.departureKind == .booked ? end : calendar.date(byAdding: .day, value: 1, to: end)!
    guard displayEnd >= today else {
      return WhatsOnStayGroup(stay: stay, title: title, days: [], running: [])
    }
    let afterDisplayEnd = calendar.date(byAdding: .day, value: 1, to: displayEnd)!
    let performances = items.filter { $0.listing.closesAt == nil && isOn($0.listing, at: now, calendar: calendar)
      && $0.listing.startsAt >= arrival && $0.listing.startsAt < afterDisplayEnd }
    let extraDate = stay.departureKind == .booked ? nil : calendar.date(byAdding: .day, value: 1, to: end)
    let days = dayGroups(performances.filter { item in
      guard let extraDate else { return true }
      return !calendar.isDate(item.listing.startsAt, inSameDayAs: extraDate)
    }, calendar: calendar)
    let extraDay: WhatsOnDay?
    if let extraDate {
      let extraItems = performances.filter { calendar.isDate($0.listing.startsAt, inSameDayAs: extraDate) }
      extraDay = extraItems.isEmpty ? nil : WhatsOnDay(date: extraDate, items: extraItems.sorted(by: itemOrder))
    } else {
      extraDay = nil
    }
    let running = items.filter { item in
      guard let close = item.listing.closesAt else { return false }
      return item.listing.startsAt < afterDisplayEnd && close >= firstDay
    }
    return WhatsOnStayGroup(stay: stay, title: title, days: days, extraDay: extraDay, running: running)
  }

  /// Uses the same date span as `stayListings`: tentative and open departures show their following day,
  /// while a run is covered whenever it overlaps any displayed day.
  private static func stayCovers(_ listing: Listing, stay: Stay, now: Date, calendar: Calendar) -> Bool {
    let today = calendar.startOfDay(for: now)
    let arrival = calendar.startOfDay(for: stay.arrivesOn)
    let firstDay = max(today, arrival)
    let lastDay = StayWindows.lastDay(of: stay, calendar: calendar)
    let displayEnd = stay.departureKind == .booked ? lastDay : calendar.date(byAdding: .day, value: 1, to: lastDay)!
    guard displayEnd >= today else { return false }
    if let close = listing.closesAt {
      let afterDisplayEnd = calendar.date(byAdding: .day, value: 1, to: displayEnd)!
      return listing.startsAt < afterDisplayEnd && close >= firstDay
    }
    let listingDay = calendar.startOfDay(for: listing.startsAt)
    return listingDay >= firstDay && listingDay <= displayEnd
  }

  public static func staysBefore(_ date: Date, stays: [Stay], today: Date) -> Int {
    stays.filter { $0.arrivesOn > today && $0.arrivesOn <= date }.count
  }

  private static func makeDeadlines(_ items: [WhatsOnItem], places: [Place], stays: [Stay], now: Date, today: Date, windowEnd: Date, calendar: Calendar) -> WhatsOnDeadlines {
    let saleEnd = calendar.date(byAdding: .day, value: 14, to: now)!
    let onSale = items.filter { item in
      guard let date = item.listing.onSaleAt else { return false }
      return date >= now && date < saleEnd
    }.sorted { ($0.listing.onSaleAt ?? .distantFuture) < ($1.listing.onSaleAt ?? .distantFuture) }
    let closing = items.compactMap { item -> (WhatsOnItem, Int)? in
      guard let close = item.listing.closesAt, close >= today, close < windowEnd else { return nil }
      let count = staysBefore(close, stays: stays, today: today)
      return (item, count)
    }.sorted { ($0.0.listing.closesAt ?? .distantFuture) < ($1.0.listing.closesAt ?? .distantFuture) }
    let ending = places.compactMap { place -> (Place, Date, Int)? in
      guard case .toTry = place.standing,
        case let .inSeason(endsOn?) = PlaceSeason.resolve(place.when, today: today, calendar: calendar),
        endsOn >= today, endsOn < windowEnd
      else { return nil }
      return (place, endsOn, staysBefore(endsOn, stays: stays, today: today))
    }.sorted {
      if $0.1 != $1.1 { return $0.1 < $1.1 }
      let order = NameOrder.compare($0.0.name, $1.0.name)
      return order == .orderedSame ? $0.0.id.uuidString < $1.0.id.uuidString : order == .orderedAscending
    }
    return WhatsOnDeadlines(onSale: onSale, closing: closing, ending: ending)
  }

  public func filtered(_ items: [WhatsOnItem], by filter: WhatsOnFilter) -> [WhatsOnItem] {
    items.filter { item in
      switch filter {
      case .picked: item.reaction?.kind.isPicked == true
      case .interestedAndBooked: item.reaction?.kind == .interested || item.reaction?.kind == .booked
      case .booked: item.reaction?.kind == .booked
      case .everything: item.reaction == nil || item.reaction?.kind.isPicked == true
      }
    }
  }

  static func isOn(_ listing: Listing, at now: Date, calendar: Calendar) -> Bool {
    if listing.closesAt != nil { return listing.end > now }
    if case .day = listing.time { return listing.end > now }
    return listing.startsAt >= now.addingTimeInterval(-2 * 60 * 60)
  }

  static func itemOrder(_ lhs: WhatsOnItem, _ rhs: WhatsOnItem) -> Bool {
    if lhs.listing.startsAt != rhs.listing.startsAt { return lhs.listing.startsAt < rhs.listing.startsAt }
    if lhs.sourceName != rhs.sourceName { return lhs.sourceName < rhs.sourceName }
    return lhs.listing.id.uuidString < rhs.listing.id.uuidString
  }

  private static func dayGroups(_ items: [WhatsOnItem], calendar: Calendar) -> [WhatsOnDay] {
    Dictionary(grouping: items) { calendar.startOfDay(for: $0.listing.startsAt) }
      .map { WhatsOnDay(date: $0.key, items: $0.value.sorted(by: itemOrder)) }
      .sorted { $0.date < $1.date }
  }

  private static func weekGroups(_ items: [WhatsOnItem], today: Date, calendar: Calendar) -> [WhatsOnStayGroup] {
    Dictionary(grouping: items) { item -> Date in
      let date = max(today, calendar.startOfDay(for: item.listing.startsAt))
      return calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
    }.keys.sorted().map { start in
      let end = calendar.date(byAdding: .day, value: 7, to: start)!
      let groupItems = items.filter {
        let date = max(today, calendar.startOfDay(for: $0.listing.startsAt))
        return date >= start && date < end
      }
      return WhatsOnStayGroup(stay: nil, title: monthDay(start, calendar: calendar) + "–" + dayOfMonth(end.addingTimeInterval(-1), calendar: calendar), days: dayGroups(groupItems, calendar: calendar), running: [])
    }
  }

  private static func monthDay(_ date: Date, calendar: Calendar) -> String {
    let formatter = DateFormatter()
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "MMM d"
    return formatter.string(from: date)
  }

  private static func dayOfMonth(_ date: Date, calendar: Calendar) -> String {
    let formatter = DateFormatter()
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "d"
    return formatter.string(from: date)
  }
}
