import Foundation
import BrightLightsSchema

/// A deterministic, view-ready ranking of future stay windows.
public struct NextStayWindows: Sendable {
  public struct Item: Identifiable, Sendable {
    public enum Value: Sendable {
      case listing(Listing)
      case place(Place)
    }

    public let value: Value
    public let weight: Double
    public let reason: String
    public let isClosing: Bool
    public let date: Date
    public var id: UUID {
      switch value {
      case let .listing(listing): listing.id
      case let .place(place): place.id
      }
    }
  }

  public struct Candidate: Identifiable, Sendable {
    public let start: Date
    public let end: Date
    public let score: Double
    public let items: [Item]
    public let stretch: String?
    public var id: Date { start }
    public var summary: String {
      let listings = items.filter { if case .listing = $0.value { true } else { false } }.count
      let closings = items.filter(\.isClosing).count
      return [listings > 0 ? "\(listings) we'd want" : nil, closings > 0 ? "\(closings) closing" : nil]
        .compactMap(\.self).joined(separator: " · ")
    }
  }

  public struct RuledOut: Identifiable, Sendable {
    public let start: Date
    public let end: Date
    public let title: String
    public var id: Date { start }
  }

  public let candidates: [Candidate]
  public let ruledOut: [RuledOut]
  public let standsOut: Bool

  private struct Window {
    let start: Date
    let end: Date
  }

  private struct ScoringContext {
    let listings: [Listing]
    let sources: [UUID: Source]
    let reactions: [UUID: Reaction]
    let taste: TasteCounts
    let places: [Place]
    let calendar: Calendar
  }

  public static func make(
    listings: [Listing], sources: [Source], reactions: [Reaction], tasteRecords: [TasteRecord],
    places: [Place], stays: [Stay], blockedDays: [Date: String] = [:], today: Date, calendar: Calendar
  ) -> Self {
    var calendar = calendar
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let today = calendar.startOfDay(for: today)
    let stays = stays.sorted { $0.arrivesOn < $1.arrivesOn }
    let windows = Self.windows(from: today, stays: stays, calendar: calendar)
    let ruledOut = Self.ruledOut(windows, blockedDays: blockedDays, calendar: calendar)
    let available = windows.filter { !Self.blocked($0, days: blockedDays, calendar: calendar) }
    let context = ScoringContext(
      listings: CoveredListing.uncovered(listings, sources: sources),
      sources: Dictionary(sources.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
      reactions: Dictionary(grouping: reactions, by: \.listingID).compactMapValues(WhatsOnProjection.latestReaction(in:)), taste: TasteCounts(records: tasteRecords),
      places: places, calendar: calendar
    )
    let candidates = Self.rankedCandidates(available, stays: stays, context: context)
    return Self(candidates: candidates, ruledOut: ruledOut, standsOut: candidates.contains { $0.score >= 2 })
  }

  private static func windows(from today: Date, stays: [Stay], calendar: Calendar) -> [Window] {
    let latestEnd = stays.map {
      calendar.startOfDay(for: StayRules.departureDate($0.departure, arrival: $0.arrivesOn, calendar: calendar))
    }.max()
    let earliest = max(calendar.date(byAdding: .day, value: 7, to: today)!,
      latestEnd.map { calendar.date(byAdding: .day, value: 14, to: $0)! } ?? today)
    let latestStart = calendar.date(byAdding: .day, value: 120, to: today)!
    let length = medianNights(stays, calendar: calendar)
    var result: [Window] = []
    var start = earliest
    while start <= latestStart {
      let window = Window(start: start, end: calendar.date(byAdding: .day, value: length, to: start)!)
      if !stays.contains(where: { overlaps(window, stay: $0, calendar: calendar) }) { result.append(window) }
      start = calendar.date(byAdding: .day, value: 1, to: start)!
    }
    return result
  }

  private static func ruledOut(_ windows: [Window], blockedDays: [Date: String], calendar: Calendar) -> [RuledOut] {
    let blocked = windows.compactMap { window -> RuledOut? in
      guard let entry = blockedDays.sorted(by: { $0.key < $1.key }).first(where: {
        let day = calendar.startOfDay(for: $0.key)
        return day >= window.start && day <= window.end
      }) else { return nil }
      return RuledOut(start: window.start, end: window.end, title: entry.value)
    }
    var selected: [RuledOut] = []
    for window in blocked.sorted(by: { $0.start < $1.start }) {
      guard !selected.contains(where: { overlaps(window.start, window.end, $0.start, $0.end) }) else { continue }
      selected.append(window)
    }
    return selected
  }

  private static func overlaps(_ lhsStart: Date, _ lhsEnd: Date, _ rhsStart: Date, _ rhsEnd: Date) -> Bool {
    lhsStart <= rhsEnd && rhsStart <= lhsEnd
  }

  private static func blocked(_ window: Window, days: [Date: String], calendar: Calendar) -> Bool {
    days.keys.contains { date in
      let day = calendar.startOfDay(for: date)
      return day >= window.start && day <= window.end
    }
  }

  private static func rankedCandidates(_ windows: [Window], stays: [Stay], context: ScoringContext) -> [Candidate] {
    let sorted = windows.map { ($0, items(in: $0, context: context)) }.filter { $0.1.reduce(0) { $0 + $1.weight } >= 2 }
      .sorted {
        let lhs = $0.1.reduce(0) { $0 + $1.weight }
        let rhs = $1.1.reduce(0) { $0 + $1.weight }
        return lhs == rhs ? $0.0.start < $1.0.start : lhs > rhs
      }
    var selected: [(Window, [Item])] = []
    for candidate in sorted where selected.count < 3 {
      guard !selected.contains(where: { overlaps(candidate.0, $0.0) }) else { continue }
      selected.append(candidate)
    }
    return selected.map { candidate in makeCandidate(candidate.0, items: candidate.1, stays: stays, context: context) }
  }

  /// `lastChanceBefore` is the day a run or season must close before to count: 28 days after the window ends. A
  /// stretch keeps its candidate's, so a run already on all week isn't credited to the extra day.
  private static func items(in window: Window, context: ScoringContext, lastChanceBefore: Date? = nil) -> [Item] {
    let horizon = lastChanceBefore ?? context.calendar.date(byAdding: .day, value: 28, to: window.end)!
    return (listingItems(in: window, horizon: horizon, context: context)
      + placeItems(in: window, horizon: horizon, places: context.places, calendar: context.calendar))
      .sorted {
        if $0.weight != $1.weight { return $0.weight > $1.weight }
        if $0.date != $1.date { return $0.date < $1.date }
        return $0.id.uuidString < $1.id.uuidString
      }
  }

  private static func listingItems(in window: Window, horizon: Date, context: ScoringContext) -> [Item] {
    context.listings.compactMap { original in
      let reaction = context.reactions[original.id]
      let listing = original.asAttending(reaction)
      guard listing.status == .listed || listing.status == .soldOut,
        let source = context.sources[listing.sourceID] else { return nil }
      guard reaction?.kind.isHidden != true, overlaps(listing, window: window, calendar: context.calendar),
        let weight = listingWeight(listing, reaction: reaction, source: source, taste: context.taste) else { return nil }
      let nightly = source.cadence.lowercased() == "nightly"
      guard !nightly || reaction != nil else { return nil }
      if let close = listing.closesAt, context.calendar.startOfDay(for: close) >= horizon { return nil }
      let reason = listingReason(listing, calendar: context.calendar)
      return Item(value: .listing(original), weight: weight, reason: reason, isClosing: listing.closesAt != nil,
        date: listing.closesAt ?? listing.startsAt)
    }
  }

  private static func listingWeight(_ listing: Listing, reaction: Reaction?, source: Source, taste: TasteCounts) -> Double? {
    if let reaction {
      return switch reaction.kind {
      case .booked: 5
      case .interested: 3
      case .kept, .went: 2
      case .pass, .cleared: nil
      }
    } else {
      let result = taste.result(for: listing, sourceRegistryID: source.registryID)
      guard result.evidence != nil, result.score >= 0.5 else { return nil }
      return result.score
    }
  }

  private static func listingReason(_ listing: Listing, calendar: Calendar) -> String {
    if let close = listing.closesAt { return "\(listing.title), closes \(monthDay(close, calendar: calendar))" }
    return "\(listing.title), \(monthDay(listing.startsAt, calendar: calendar)) · only then"
  }

  private static func placeItems(in window: Window, horizon: Date, places: [Place], calendar: Calendar) -> [Item] {
    places.compactMap { place in
      guard case let .toTry(priority) = place.standing, place.when != .always,
        let weight = priorityWeight(priority), let seasonEnd = seasonEnd(place, window: window, calendar: calendar),
        seasonEnd < horizon else { return nil }
      return Item(value: .place(place), weight: weight,
        reason: "\(place.name), until \(monthDay(seasonEnd, calendar: calendar))", isClosing: true, date: seasonEnd)
    }
  }

  private static func priorityWeight(_ priority: Priority) -> Double? {
    switch priority { case .high: 3; case .normal: 1; case .someday: nil }
  }

  private static func seasonEnd(_ place: Place, window: Window, calendar: Calendar) -> Date? {
    var day = window.start
    var result: Date?
    while day <= window.end {
      if case let .inSeason(endsOn?) = PlaceSeason.resolve(place.when, today: day, calendar: calendar) {
        result = max(result ?? endsOn, endsOn)
      }
      day = calendar.date(byAdding: .day, value: 1, to: day)!
    }
    return result
  }

  private static func overlaps(_ listing: Listing, window: Window, calendar: Calendar) -> Bool {
    let start = calendar.startOfDay(for: listing.startsAt)
    guard let close = listing.closesAt else { return start >= window.start && start <= window.end }
    return start <= window.end && calendar.startOfDay(for: close) >= window.start
  }

  private static func overlaps(_ lhs: Window, _ rhs: Window) -> Bool {
    lhs.start <= rhs.end && rhs.start <= lhs.end
  }

  private static func makeCandidate(_ window: Window, items baseItems: [Item], stays: [Stay], context: ScoringContext) -> Candidate {
    let extensions = [-1, 1].compactMap { direction -> (Window, [Item])? in
      let date = context.calendar.date(byAdding: .day, value: direction, to: direction < 0 ? window.start : window.end)!
      let extended = Window(start: direction < 0 ? date : window.start, end: direction > 0 ? date : window.end)
      guard !stays.contains(where: { overlaps(extended, stay: $0, calendar: context.calendar) }) else { return nil }
      let ids = Set(baseItems.map(\.id))
      let horizon = context.calendar.date(byAdding: .day, value: 28, to: window.end)!
      let additions = items(in: extended, context: context, lastChanceBefore: horizon).filter { !ids.contains($0.id) }
      return (extended, additions)
    }.filter { $0.1.reduce(0) { $0 + $1.weight } >= 2 }
    let best = extensions.max { $0.1.reduce(0) { $0 + $1.weight } < $1.1.reduce(0) { $0 + $1.weight } }
    let stretch = best.map { extensionWindow, additions in stretchLine(extensionWindow, window: window, additions: additions, calendar: context.calendar) }
    return Candidate(start: window.start, end: window.end, score: baseItems.reduce(0) { $0 + $1.weight }, items: baseItems, stretch: stretch)
  }

  private static func stretchLine(_ extended: Window, window: Window, additions: [Item], calendar: Calendar) -> String {
    let direction = extended.start < window.start
      ? "Arriving the \(ordinalDay(extended.start, calendar: calendar)) adds"
      : "Through the \(ordinalDay(extended.end, calendar: calendar)) adds"
    let name = additions.first.map { item -> String in
      switch item.value { case let .listing(listing): listing.title; case let .place(place): place.name }
    } ?? "more"
    let rest = additions.count > 1 ? " and \(additions.count - 1) more" : ""
    return "\(direction) \(name)\(rest)"
  }

  private static func medianNights(_ stays: [Stay], calendar: Calendar) -> Int {
    let values = stays.compactMap { stay -> Int? in
      guard stay.departureKind != .open, let end = stay.departsOn else { return nil }
      return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: stay.arrivesOn), to: calendar.startOfDay(for: end)).day ?? 0)
    }.sorted()
    guard !values.isEmpty else { return 7 }
    let median = values.count.isMultiple(of: 2) ? (values[values.count / 2 - 1] + values[values.count / 2]) / 2 : values[values.count / 2]
    return min(max(median, 4), 10)
  }

  private static func overlaps(_ window: Window, stay: Stay, calendar: Calendar) -> Bool {
    let start = calendar.startOfDay(for: stay.arrivesOn)
    let end = calendar.startOfDay(for: StayRules.departureDate(stay.departure, arrival: start, calendar: calendar))
    return start <= window.end && window.start <= end
  }

  private static func monthDay(_ date: Date, calendar: Calendar) -> String {
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "MMM d"
    return formatter.string(from: date)
  }

  private static func ordinalDay(_ date: Date, calendar: Calendar) -> String {
    let day = calendar.component(.day, from: date)
    let suffix: String
    switch day % 100 {
    case 11...13: suffix = "th"
    default:
      switch day % 10 { case 1: suffix = "st"; case 2: suffix = "nd"; case 3: suffix = "rd"; default: suffix = "th" }
    }
    return "\(day)\(suffix)"
  }
}
