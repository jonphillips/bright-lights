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
  public let sourceName: String
  public let reaction: Reaction?
  public let badge: String?
  public var id: Listing.ID { listing.id }

  public init(listing: Listing, sourceName: String, reaction: Reaction?, badge: String?) {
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
  public let note: String?
  public let days: [WhatsOnDay]
  public let extraDay: WhatsOnDay?
  public let running: [WhatsOnItem]
  public var id: String { stay?.id.uuidString ?? title }

  public init(stay: Stay?, title: String, note: String?, days: [WhatsOnDay], extraDay: WhatsOnDay? = nil, running: [WhatsOnItem]) {
    self.stay = stay
    self.title = title
    self.note = note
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
  }

  public let currentStay: Stay?
  public let nextStay: Stay?
  public let whileHere: WhileHere
  public let comingUp: [WhatsOnStayGroup]
  public let showEverythingByWeek: [WhatsOnStayGroup]
  public let deadlines: WhatsOnDeadlines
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
    let visible = Self.visibleItems(allItems, now: now, calendar: calendar)
    passedItems = allItems.filter { $0.reaction?.kind == .pass && Self.isOn($0.listing, at: now, calendar: calendar) }
    if let current {
      let group = Self.stayListings(current, listings: listings, sources: sources, reactions: reactions, now: now, calendar: calendar)
      whileHere = .here(WhatsOnStayGroup(stay: group.stay, title: "While we're here", note: group.note, days: group.days, extraDay: group.extraDay, running: group.running))
    } else if let next {
      let arrival = calendar.startOfDay(for: next.arrivesOn)
      let daysUntil = calendar.dateComponents([.day], from: today, to: arrival).day ?? 0
      whileHere = .next(Self.stayListings(next, listings: listings, sources: sources, reactions: reactions, now: now, calendar: calendar), daysUntil: daysUntil)
    } else {
      whileHere = .noStay
    }
    let windowEnd = calendar.date(byAdding: .day, value: 60, to: today)!
    let futureStays = sortedStays.filter { $0.arrivesOn <= windowEnd && StayWindows.lastDay(of: $0, calendar: calendar) >= today }
    comingUp = Self.comingUpGroups(visible, stays: futureStays, current: current, today: today, windowEnd: windowEnd, calendar: calendar)
    let allWindowItems = Self.visibleItems(allItems, now: now, calendar: calendar).filter {
      $0.listing.startsAt < windowEnd && ($0.listing.startsAt >= today || ($0.listing.closesAt.map { $0 >= today } ?? false))
    }
    showEverythingByWeek = Self.weekGroups(allWindowItems, today: today, calendar: calendar, note: nil)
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
      let badge: String?
      switch listing.status {
      case .listed: badge = nil
      case .soldOut: badge = "Sold out"
      case .cancelled: badge = reaction == nil ? nil : "Cancelled"
      case .missing: badge = reaction == nil ? nil : "No longer listed"
      }
      return WhatsOnItem(listing: listing, sourceName: sourceNames[listing.sourceID] ?? "Unknown venue", reaction: reaction, badge: badge)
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
    let performanceStart = max(now.addingTimeInterval(-2 * 60 * 60), arrival)
    let title = StayWindows.title(stay, calendar: calendar)
    let items = visibleItems(items(listings: CoveredListing.uncovered(listings, sources: sources), sources: sources, reactions: reactions), now: now, calendar: calendar)
    let end = StayWindows.lastDay(of: stay, calendar: calendar)
    let displayEnd = stay.departureKind == .booked ? end : calendar.date(byAdding: .day, value: 1, to: end)!
    guard displayEnd >= today else {
      return WhatsOnStayGroup(stay: stay, title: title, note: nil, days: [], running: [])
    }
    let afterDisplayEnd = calendar.date(byAdding: .day, value: 1, to: displayEnd)!
    let performances = items.filter { $0.listing.closesAt == nil && $0.listing.startsAt >= performanceStart && $0.listing.startsAt < afterDisplayEnd }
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
    return WhatsOnStayGroup(stay: stay, title: title, note: nil, days: days, extraDay: extraDay, running: running)
  }

  private static func comingUpGroups(_ visible: [WhatsOnItem], stays: [Stay], current: Stay?, today: Date, windowEnd: Date, calendar: Calendar) -> [WhatsOnStayGroup] {
    let coming = visible.filter { item in
      item.listing.startsAt < windowEnd && (item.listing.startsAt >= today || (item.listing.closesAt.map { $0 >= today } ?? false))
    }
    guard !stays.isEmpty else { return weekGroups(coming, today: today, calendar: calendar, note: "Add your next stay to narrow this") }
    return stays.map { stay in
      let start = stay.id == current?.id ? calendar.date(byAdding: .day, value: 1, to: today)! : max(stay.arrivesOn, today)
      let end = StayWindows.lastDay(of: stay, calendar: calendar)
      let afterEnd = calendar.date(byAdding: .day, value: 1, to: end)!
      let group = coming.filter { item in
        guard item.listing.startsAt < afterEnd else { return false }
        return item.listing.closesAt.map { $0 >= start } ?? (item.listing.startsAt >= start)
      }
      return WhatsOnStayGroup(stay: stay, title: StayWindows.title(stay, calendar: calendar), note: stay.departureKind == .booked ? nil : stay.departureKind.rawValue.capitalized, days: dayGroups(group.filter { $0.listing.closesAt == nil }, calendar: calendar), running: group.filter { $0.listing.closesAt != nil })
    }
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

  private static func isOn(_ listing: Listing, at now: Date, calendar: Calendar) -> Bool {
    if let closes = listing.closesAt {
      return closes >= calendar.startOfDay(for: now)
    }
    return listing.startsAt >= now.addingTimeInterval(-2 * 60 * 60)
  }

  private static func itemOrder(_ lhs: WhatsOnItem, _ rhs: WhatsOnItem) -> Bool {
    if lhs.listing.startsAt != rhs.listing.startsAt { return lhs.listing.startsAt < rhs.listing.startsAt }
    if lhs.sourceName != rhs.sourceName { return lhs.sourceName < rhs.sourceName }
    return lhs.listing.id.uuidString < rhs.listing.id.uuidString
  }

  private static func dayGroups(_ items: [WhatsOnItem], calendar: Calendar) -> [WhatsOnDay] {
    Dictionary(grouping: items) { calendar.startOfDay(for: $0.listing.startsAt) }
      .map { WhatsOnDay(date: $0.key, items: $0.value.sorted(by: itemOrder)) }
      .sorted { $0.date < $1.date }
  }

  private static func weekGroups(_ items: [WhatsOnItem], today: Date, calendar: Calendar, note: String?) -> [WhatsOnStayGroup] {
    Dictionary(grouping: items) { item -> Date in
      let date = max(today, calendar.startOfDay(for: item.listing.startsAt))
      return calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
    }.keys.sorted().map { start in
      let end = calendar.date(byAdding: .day, value: 7, to: start)!
      let groupItems = items.filter {
        let date = max(today, calendar.startOfDay(for: $0.listing.startsAt))
        return date >= start && date < end
      }
      return WhatsOnStayGroup(stay: nil, title: monthDay(start, calendar: calendar) + "–" + dayOfMonth(end.addingTimeInterval(-1), calendar: calendar), note: note, days: dayGroups(groupItems, calendar: calendar), running: [])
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
