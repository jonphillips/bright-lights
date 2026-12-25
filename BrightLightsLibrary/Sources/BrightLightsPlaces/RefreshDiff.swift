import BookingWindowKit
import BrightLightsSchema
import Foundation
import OpeningHoursKit

public struct RefreshDiff: Equatable, Sendable {
  /// ADR-0018 D6's corroboration window: 30 calendar days expressed as seconds.
  private static let recentWebsiteWindow: TimeInterval = 30 * 24 * 60 * 60

  public enum Field: Equatable, Hashable, Sendable {
    case status, hours, website, price, knownFor, dishes, rating(String), menu, booking, bookingURL, walkInOnly
  }

  public enum FlagReason: String, Equatable, Sendable {
    case closed, closesDay, handHours, recentWebsiteHours, websiteHost, ratingDrop, bookingChange, thirdPartyBooking
  }

  public enum Kind: Equatable, Sendable {
    case flag(FlagReason)
    case change
    case addition
    case declinedBefore
  }

  public struct Line: Identifiable, Equatable, Sendable {
    public var id: String { "\(placeID?.uuidString ?? "unbound"):\(field.storageKey):\(valueKey)" }
    public var placeID: UUID?
    public var field: Field
    public var oldValue: String?
    public var newValue: String
    public var sourceHost: String
    public var quote: String?
    public var sourceURL: String
    public var kind: Kind
    public var details: [String]
    public var startsOn: Bool { kind == .change || kind == .addition }
    public var valueKey: String

    public init(placeID: UUID? = nil, field: Field, oldValue: String?, newValue: String, sourceHost: String, quote: String?,
      sourceURL: String, kind: Kind, valueKey: String, details: [String] = []) {
      self.placeID = placeID; self.field = field; self.oldValue = oldValue; self.newValue = newValue; self.sourceHost = sourceHost
      self.quote = quote; self.sourceURL = sourceURL; self.kind = kind; self.valueKey = valueKey; self.details = details
    }
  }

  public enum Outcome: Equatable, Sendable {
    case changed, confirmed, nothingFound
  }

  public struct PlaceDiff: Identifiable, Equatable, Sendable {
    public var id: String { place.id.uuidString }
    public var place: BrightLightsSchema.Place
    public var lines: [Line]
    public var outcome: Outcome
    public var note: String?
  }

  /// A place in the set that no longer matches one of ours, so accepting leaves it alone.
  public struct LeftOut: Identifiable, Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
      case gone, sharedRef
      case renamed(String)
    }

    /// Its position in the set.
    public var id: Int
    public var name: String
    public var reason: Reason
  }

  public var places: [PlaceDiff]
  public var leftOut: [LeftOut] = []

  public static func make(_ contract: BLRefreshContract, current: [BrightLightsSchema.Place], now: Date) -> Self {
    let byRef = Dictionary(grouping: current, by: { PlaceRefreshQueue.ref(for: $0.id) })
    var leftOut: [LeftOut] = []
    let places: [PlaceDiff] = contract.places.enumerated().compactMap { index, incoming in
      let matches = byRef[incoming.ref] ?? []
      guard matches.count == 1, let place = matches.first else {
        leftOut.append(LeftOut(id: index, name: incoming.name, reason: matches.isEmpty ? .gone : .sharedRef))
        return nil
      }
      guard BLRefreshContract.validateName(incoming.name, matches: place.name) else {
        leftOut.append(LeftOut(id: index, name: incoming.name, reason: .renamed(place.name)))
        return nil
      }
      let lines = lines(for: incoming, place: place, now: now)
      let outcome: Outcome
      if !lines.isEmpty { outcome = .changed }
      else if !incoming.foundFields.isEmpty { outcome = .confirmed }
      else { outcome = .nothingFound }
      return PlaceDiff(place: place, lines: lines, outcome: outcome, note: incoming.note)
    }
    return Self(places: places, leftOut: leftOut)
  }

  public static func host(_ rawURL: String) -> String {
    URL(string: rawURL)?.host?.lowercased().replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression) ?? rawURL
  }

  private static func lines(for incoming: BLRefreshContract.Place, place: BrightLightsSchema.Place, now: Date) -> [Line] {
    let facts = place.facts
    var lines = statusLines(incoming, facts: facts) + hoursLines(incoming, place: place, now: now)
      + websiteAndPriceLines(incoming, place: place, facts: facts) + dossierLines(incoming, facts: facts)
      + bookingLines(incoming, place: place, facts: facts)
    for index in lines.indices { lines[index].placeID = place.id }
    return lines
  }

  private static func statusLines(_ incoming: BLRefreshContract.Place, facts: PlaceFacts) -> [Line] {
    guard let status = incoming.status,
      let value = PlaceBusinessStatus(rawValue: status.value == "temporarily_closed" ? "temporarilyClosed" : status.value) else { return [] }
    let old = facts.businessStatus?.rawValue
    let reason: FlagReason? = value != .open && (old == nil || old == PlaceBusinessStatus.open.rawValue) ? .closed : nil
    return makeLine(.status, old: old, new: value.rawValue, url: status.source, quote: status.quote, facts: facts,
      reason: reason, declinedKey: value.rawValue).map { [$0] } ?? []
  }

  private static func hoursLines(_ incoming: BLRefreshContract.Place, place: BrightLightsSchema.Place, now: Date) -> [Line] {
    guard let hours = incoming.hours, let parsed = WeeklyHoursParser.parse(hours.lines) else { return [] }
    let old = place.hours?.hours
    let merged = WeeklyHoursChange.merge(old: old, incoming: parsed)
    guard old != merged else { return [] }
    let recentWebsiteRead = place.hours.map {
      $0.source == .website && place.websiteURL.map(host) != nil && $0.sourceURL.map(host) == place.websiteURL.map(host)
        && now.timeIntervalSince($0.readAt) <= recentWebsiteWindow
    } ?? false
    let reason: FlagReason? = place.hours?.source == .hand ? .handHours
      : (old.map { WeeklyHoursChange.closesAnOpenDay(old: $0, new: merged) } == true ? .closesDay
        : (recentWebsiteRead ? .recentWebsiteHours : nil))
    let newValue = WeeklyHoursChange.sentences(old: old, new: merged).joined(separator: " · ")
    // A decline is of these hours, not of the sentence about them, which many different hours share.
    let proposed = Weekday.allCases.filter { parsed[$0] != .unknown }
      .map { "\($0.shortLabel) \(parsed[$0].display)" }.joined(separator: "; ")
    return makeLine(.hours, old: nil,
      new: newValue.isEmpty ? "Hours updated" : newValue, url: hours.source, quote: hours.quote, facts: place.facts,
      existingOldValue: old != nil,
      reason: reason, declinedKey: proposed, details: WeeklyHoursChange.daySentences(old: old, new: merged)).map { [$0] } ?? []
  }

  private static func websiteAndPriceLines(_ incoming: BLRefreshContract.Place, place: BrightLightsSchema.Place,
    facts: PlaceFacts) -> [Line] {
    var lines: [Line] = []
    if let website = incoming.website {
      let reason: FlagReason? = place.websiteURL.flatMap { host($0) == host(website.value) ? nil : .websiteHost }
      if let line = makeLine(.website, old: place.websiteURL, new: website.value, url: website.source,
        quote: nil, facts: facts, reason: reason) { lines.append(line) }
    }
    if let price = incoming.price {
      let new = String(repeating: "$", count: price.value)
      let old = facts.priceLevel.map { String(repeating: "$", count: $0) }
      if let line = makeLine(.price, old: old, new: new, url: price.source, quote: price.quote,
        facts: facts, declinedKey: String(price.value)) { lines.append(line) }
    }
    return lines
  }

  private static func dossierLines(_ incoming: BLRefreshContract.Place, facts: PlaceFacts) -> [Line] {
    var lines: [Line] = []
    if let known = incoming.known_for {
      if let line = makeLine(.knownFor, old: facts.dossier.knownFor?.value, new: known.value,
        url: known.source, quote: nil, facts: facts, declinedKey: known.value) { lines.append(line) }
      if !known.dishes.isEmpty,
        let line = makeLine(.dishes, old: facts.dossier.dishes.isEmpty ? nil : facts.dossier.dishes.map(\.value).joined(separator: ", "),
          new: known.dishes.joined(separator: ", "), url: known.source, quote: nil, facts: facts,
          declinedKey: known.dishes.joined(separator: ",")) { lines.append(line) }
    }
    for rating in incoming.ratings {
      let old = facts.dossier.ratings.first { $0.site.localizedCaseInsensitiveCompare(rating.site) == .orderedSame }
      let value = "\(rating.site) \(rating.value.formatted()) (\(rating.count))"
      let reason: FlagReason? = old.map { $0.value - rating.value >= $0.scale / 5 } == true ? .ratingDrop : nil
      if let line = makeLine(.rating(rating.site), old: old.map { "\($0.site) \($0.value.formatted()) (\($0.count))" },
        new: value, url: rating.url, quote: nil, facts: facts, reason: reason,
        declinedKey: "\(rating.value)/\(rating.scale)") { lines.append(line) }
    }
    if let menu = incoming.menu,
      let line = makeLine(.menu, old: facts.dossier.menuURL?.value, new: menu.url, url: menu.url,
        quote: nil, facts: facts) { lines.append(line) }
    return lines
  }

  private static func bookingLines(_ incoming: BLRefreshContract.Place, place: BrightLightsSchema.Place,
    facts: PlaceFacts) -> [Line] {
    guard let booking = incoming.booking else { return [] }
    var lines: [Line] = []
    let old = facts.dossier.walkInOnly ? "Walk-in only" : facts.bookingWindow?.rule.summary
    let new = booking.rule.windowRule?.summary ?? (booking.rule == .noReservations ? "Walk-in only" : "Any time")
    let sourceHost = host(booking.source)
    let allowed = [place.websiteURL, facts.bookingURL, booking.url].compactMap { $0 }.map(host)
      + ["resy.com", "exploretock.com", "opentable.com", "sevenrooms.com"]
    let reason: FlagReason? = old != nil && old != new ? .bookingChange
      : (booking.rule.windowRule != nil && !allowed.contains(where: { sourceHost == $0 || sourceHost.hasSuffix(".\($0)") }) ? .thirdPartyBooking : nil)
    if booking.rule == .noReservations {
      if let line = makeLine(.walkInOnly, old: facts.dossier.walkInOnly ? "Walk-in only" : facts.bookingWindow?.rule.summary,
        new: "Walk-in only", url: booking.source, quote: booking.quote, facts: facts,
        reason: facts.bookingWindow == nil ? nil : .bookingChange, declinedKey: "true") { lines.append(line) }
    } else if let line = makeLine(.booking, old: old, new: new, url: booking.source,
      quote: booking.quote, facts: facts, reason: reason) { lines.append(line) }
    if let url = booking.url,
      let line = makeLine(.bookingURL, old: facts.bookingURL, new: url, url: booking.source,
        quote: booking.quote, facts: facts, declinedKey: url) { lines.append(line) }
    return lines
  }

  private static func makeLine(_ field: Field, old: String?, new: String, url: String, quote: String?, facts: PlaceFacts,
    existingOldValue: Bool? = nil, reason: FlagReason? = nil, declinedKey: String? = nil, details: [String] = []) -> Line? {
    guard old != new else { return nil }
    let key = declinedKey ?? new
    let declined = facts.dossier.declined.contains { $0.field == field.storageKey && $0.valueKey == key }
    let kind: Kind = declined ? .declinedBefore : reason.map(Kind.flag) ?? ((existingOldValue ?? (old != nil)) ? .change : .addition)
    return Line(field: field, oldValue: old, newValue: new, sourceHost: host(url), quote: quote,
      sourceURL: url, kind: kind, valueKey: key, details: details)
  }
}

public enum WeeklyHoursChange {
  public static func merge(old: WeeklyHours?, incoming: WeeklyHours) -> WeeklyHours {
    guard let old else { return incoming }
    var merged = old
    for day in Weekday.allCases where incoming[day] != .unknown { merged[day] = incoming[day] }
    return merged
  }

  public static func closesAnOpenDay(old: WeeklyHours, new: WeeklyHours) -> Bool {
    Weekday.allCases.contains { isOpen(old[$0]) && new[$0].isClosed }
  }

  public static func sentences(old: WeeklyHours?, new: WeeklyHours, locale: Locale = .current) -> [String] {
    let details = daySentences(old: old, new: new, locale: locale)
    let changedDays = Weekday.allCases.filter { (old ?? .unknown)[$0] != new[$0] }.count
    return changedDays >= 3 ? ["Hours changed on \(changedDays) days"] : details
  }

  public static func daySentences(old: WeeklyHours?, new: WeeklyHours, locale: Locale = .current) -> [String] {
    let baseline = old ?? .unknown
    let changed = Weekday.allCases.filter { baseline[$0] != new[$0] }
    guard !changed.isEmpty else { return [] }
    let newlyKnown = changed.filter { isUnknown(baseline[$0]) && !isUnknown(new[$0]) }
    let groupedNewlyKnown = newlyKnown.isEmpty ? [] : ["Hours for " + newlyKnown.map(\.shortLabel).joined(separator: ", ")]
    return changed.filter { !newlyKnown.contains($0) }.map { day in
      switch new[day] {
      case .unknown: return "Hours for \(day.shortLabel)"
      case .closed: return isOpen(baseline[day]) ? "Now closed \(day.shortLabel)" : "Closed \(day.shortLabel)"
      case let .open(periods):
        let hours = periods.map { PlaceHoursText.display($0, locale: locale) }.joined(separator: ", ")
        if baseline[day].isClosed { return "\(day.shortLabel) now open\(hours.isEmpty ? "" : ", \(hours)")" }
        if case let .open(oldPeriods) = baseline[day], openingTimeChangedOnly(old: oldPeriods, new: periods),
          let oldOpen = oldPeriods.first?.interval?.open, let newOpen = periods.first?.interval?.open {
          return "\(day.shortLabel) opens \(PlaceHoursText.displayTime(newOpen, locale: locale)) (was \(PlaceHoursText.displayTime(oldOpen, locale: locale)))"
        }
        return "\(day.shortLabel) hours changed to \(hours) (was \(PlaceHoursText.display(baseline[day], locale: locale)))"
      }
    } + groupedNewlyKnown
  }

  private static func openingTimeChangedOnly(old: [ServicePeriod], new: [ServicePeriod]) -> Bool {
    guard old.count == new.count, let oldFirst = old.first?.interval, let newFirst = new.first?.interval,
      oldFirst.open != newFirst.open else { return false }
    var restored = new
    restored[0].interval?.open = oldFirst.open
    return restored == old
  }

  private static func isOpen(_ hours: DayHours) -> Bool {
    if case .open = hours { true } else { false }
  }

  private static func isUnknown(_ hours: DayHours) -> Bool {
    if case .unknown = hours { true } else { false }
  }
}

extension RefreshDiff.Field {
  var storageKey: String {
    switch self {
    case .status: "businessStatus"
    case .hours: "hours"
    case .website: "websiteURL"
    case .price: "priceLevel"
    case .knownFor: "knownFor"
    case .dishes: "dishes"
    case let .rating(site): "rating:\(site)"
    case .menu: "menuURL"
    case .booking: "bookingWindow"
    case .bookingURL: "bookingURL"
    case .walkInOnly: "walkInOnly"
    }
  }
}
