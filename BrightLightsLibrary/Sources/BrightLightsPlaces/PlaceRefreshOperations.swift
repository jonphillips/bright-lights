import BookingWindowKit
import BrightLightsSchema
import Foundation
import OpeningHoursKit
import SQLiteData

public struct PlaceRefreshOperations {
  public struct BeforePlace: Codable, Equatable, Sendable {
    public var placeID: UUID
    public var businessStatus: PlaceBusinessStatus?
    public var priceLevel: Int?
    public var bookingWindowEncoded: String?
    public var bookingURL: String?
    public var dossierEncoded: String?
    public var refreshedAt: Date?
    public var hoursEncoded: String?
    public var hoursSource: String?
    public var hoursSourceURL: String?
    public var hoursAsPrinted: String?
    public var hoursReadAt: Date?
    public var websiteURL: String?
    public var declinedAdded: [PlaceDossier.Declined]

    public init(place: Place, declinedAdded: [PlaceDossier.Declined] = []) {
      placeID = place.id; businessStatus = place.businessStatus; priceLevel = place.priceLevel
      bookingWindowEncoded = place.bookingWindowEncoded; bookingURL = place.bookingURL; dossierEncoded = place.dossierEncoded
      refreshedAt = place.refreshedAt; hoursEncoded = place.hoursEncoded; hoursSource = place.hoursSource
      hoursSourceURL = place.hoursSourceURL; hoursAsPrinted = place.hoursAsPrinted; hoursReadAt = place.hoursReadAt
      websiteURL = place.websiteURL; self.declinedAdded = declinedAdded
    }

    public var facts: PlaceFacts {
      PlaceFacts.read(businessStatus: businessStatus, priceLevel: priceLevel,
        bookingWindow: PlaceBookingWindow.decode(bookingWindowEncoded), bookingURL: bookingURL,
        dossierEncoded: dossierEncoded, refreshedAt: refreshedAt)
    }

    public var hours: PlaceHours? {
      guard let encoded = hoursEncoded, let hours = WeeklyHours.decode(encoded),
        let raw = hoursSource, let source = PlaceHoursSource(rawValue: raw), let readAt = hoursReadAt else { return nil }
      return PlaceHours(hours: hours, source: source, sourceURL: hoursSourceURL, asPrinted: hoursAsPrinted, readAt: readAt)
    }
  }

  public struct UndoSnapshot: Codable, Equatable, Sendable {
    public var before: [BeforePlace]
    public var after: [BeforePlace]
    public var acceptedAt: Date

    public init(before: [BeforePlace], after: [BeforePlace], acceptedAt: Date) {
      self.before = before; self.after = after; self.acceptedAt = acceptedAt
    }
  }

  public struct UndoResult: Equatable, Sendable {
    public var restored: Int
    public var skipped: Int
  }

  /// Applies one reviewed contract set in the caller's single database transaction.
  public static func apply(_ contract: BLRefreshContract, enabled: Set<String>, now: Date,
    timeZoneIDs: [UUID: String] = [:], in db: Database) throws -> UndoSnapshot {
    var before: [BeforePlace] = []
    let places = try Place.fetchAll(db)
    let diff = RefreshDiff.make(contract, current: places, now: now)
    for incoming in contract.places {
      // A place merged, deleted or renamed since the set was staged is left out; `RefreshDiff.leftOut` names it.
      guard let place = try? PlaceRefreshQueue.resolve(incoming.ref, in: places),
        BLRefreshContract.validateName(incoming.name, matches: place.name),
        let placeDiff = diff.places.first(where: { $0.place.id == place.id }) else { continue }
      var facts = place.facts
      let declinedStart = facts.dossier.declined.count
      before.append(BeforePlace(place: place))
      for line in placeDiff.lines
      where !enabled.contains(line.id) && !facts.dossier.declined.contains(where: { $0.field == line.field.storageKey && $0.valueKey == line.valueKey }) {
        facts.dossier.declined.append(.init(field: line.field.storageKey, valueKey: line.valueKey, at: now))
      }
      try applyFindings(incoming, enabled: enabled, diff: placeDiff, place: place, facts: &facts,
        timeZoneID: timeZoneIDs[place.id] ?? "America/New_York", now: now, in: db)
      if facts.dossier.walkInOnly && facts.dossier.lookedUp[.booking] == nil && !incoming.searchedFields.contains(.booking) {
        facts.dossier.lookedUp[.booking] = place.facts.refreshedAt ?? .distantPast
      }
      for field in incoming.searchedFields { facts.dossier.lookedUp[field] = now }
      facts.refreshedAt = now
      try PlaceOperations.setFacts(facts, for: place.id, now: now, in: db)
      try Place.find(place.id).update { $0.updatedAt = #bind(now) }.execute(db)
      before[before.count - 1].declinedAdded = Array(facts.dossier.declined.dropFirst(declinedStart))
    }
    let after = try before.map { item -> BeforePlace in
      guard let place = try Place.find(item.placeID).fetchOne(db) else { return item }
      return BeforePlace(place: place, declinedAdded: item.declinedAdded)
    }
    return UndoSnapshot(before: before, after: after, acceptedAt: now)
  }

  public static func undo(_ snapshot: UndoSnapshot, now: Date, in db: Database) throws -> UndoResult {
    var restored = 0
    var skipped = 0
    let afterByID = Dictionary(uniqueKeysWithValues: snapshot.after.map { ($0.placeID, $0) })
    for before in snapshot.before {
      guard let current = try Place.find(before.placeID).fetchOne(db) else { skipped += 1; continue }
      guard let after = afterByID[before.placeID] else { skipped += 1; continue }
      var currentFacts = current.facts
      for outcome in [
        restore(.businessStatus, current: currentFacts, written: after.facts, before: before.facts, into: &currentFacts),
        restore(.priceLevel, current: currentFacts, written: after.facts, before: before.facts, into: &currentFacts),
        restore(.knownFor, current: currentFacts, written: after.facts, before: before.facts, into: &currentFacts),
        restore(.dishes, current: currentFacts, written: after.facts, before: before.facts, into: &currentFacts),
        restore(.bookingWindow, current: currentFacts, written: after.facts, before: before.facts, into: &currentFacts),
        restore(.bookingURL, current: currentFacts, written: after.facts, before: before.facts, into: &currentFacts),
        restore(.menuURL, current: currentFacts, written: after.facts, before: before.facts, into: &currentFacts),
        restore(.walkInOnly, current: currentFacts, written: after.facts, before: before.facts, into: &currentFacts)
      ] {
        if outcome < 0 { skipped += 1 } else { restored += outcome }
      }
      for site in Set(before.facts.dossier.ratings.map(\.site) + after.facts.dossier.ratings.map(\.site)) {
        let beforeRating = before.facts.dossier.ratings.first { $0.site == site }
        let writtenRating = after.facts.dossier.ratings.first { $0.site == site }
        guard beforeRating != writtenRating else { continue }
        let currentRating = currentFacts.dossier.ratings.first { $0.site == site }
        guard currentRating == writtenRating else { skipped += 1; continue }
        currentFacts.dossier.ratings.removeAll { $0.site == site }
        if let beforeRating { currentFacts.dossier.ratings.append(beforeRating) }
        restored += 1
      }
      if before.hours != after.hours {
        if current.hours == after.hours { try restoreHours(before.hours, current: current, now: now, in: db); restored += 1 }
        else { skipped += 1 }
      }
      if before.websiteURL != after.websiteURL {
        if current.websiteURL == after.websiteURL {
          try Place.find(current.id).update { $0.websiteURL = #bind(before.websiteURL) }.execute(db); restored += 1
        } else { skipped += 1 }
      }
      if before.facts.refreshedAt != after.facts.refreshedAt && currentFacts.refreshedAt == after.facts.refreshedAt {
        currentFacts.refreshedAt = before.facts.refreshedAt
      }
      for field in RefreshField.allCases {
        let previous = before.facts.dossier.lookedUp[field]
        let written = after.facts.dossier.lookedUp[field]
        if previous != written && currentFacts.dossier.lookedUp[field] == written {
          currentFacts.dossier.lookedUp[field] = previous
        }
      }
      currentFacts.dossier.declined.removeAll { entry in before.declinedAdded.contains(entry) }
      try PlaceOperations.setFacts(currentFacts, for: current.id, now: now, in: db)
      let previousWindow = PlaceBookingWindow.decode(before.bookingWindowEncoded)
      let writtenWindow = PlaceBookingWindow.decode(after.bookingWindowEncoded)
      if previousWindow != writtenWindow && PlaceBookingWindow.decode(current.bookingWindowEncoded) == writtenWindow {
        try Place.find(current.id).update {
          $0.bookingWindowEncoded = #bind(before.bookingWindowEncoded)
        }.execute(db)
      }
    }
    return UndoResult(restored: restored, skipped: skipped)
  }

  private static func applyFindings(_ incoming: BLRefreshContract.Place, enabled: Set<String>, diff: RefreshDiff.PlaceDiff,
    place: Place, facts: inout PlaceFacts, timeZoneID: String, now: Date, in db: Database) throws {
    try applyStatusPriceWebsite(incoming, enabled: enabled, diff: diff, place: place, facts: &facts, now: now, in: db)
    applyDossier(incoming, enabled: enabled, diff: diff, facts: &facts, now: now)
    applyBooking(incoming, enabled: enabled, diff: diff, facts: &facts, timeZoneID: timeZoneID, now: now)
    try applyHours(incoming, enabled: enabled, diff: diff, place: place, now: now, in: db)
  }

  private static func isEnabled(_ field: RefreshDiff.Field, value: String, enabled: Set<String>, diff: RefreshDiff.PlaceDiff) -> Bool {
    diff.lines.contains { $0.field == field && $0.newValue == value && enabled.contains($0.id) }
  }

  private static func applyStatusPriceWebsite(_ incoming: BLRefreshContract.Place, enabled: Set<String>, diff: RefreshDiff.PlaceDiff,
    place: Place, facts: inout PlaceFacts, now: Date, in db: Database) throws {
    if let status = incoming.status,
      let mapped = PlaceBusinessStatus(rawValue: status.value == "temporarily_closed" ? "temporarilyClosed" : status.value),
      isEnabled(.status, value: mapped.rawValue, enabled: enabled, diff: diff) {
      facts.businessStatus = mapped; facts.dossier.sources.businessStatus = .init(url: status.source, quote: status.quote, at: now)
    }
    if let price = incoming.price, isEnabled(.price, value: String(repeating: "$", count: price.value), enabled: enabled, diff: diff) {
      facts.priceLevel = price.value; facts.dossier.sources.priceLevel = .init(url: price.source, quote: price.quote, at: now)
    }
    if let website = incoming.website, isEnabled(.website, value: website.value, enabled: enabled, diff: diff) {
      try Place.find(place.id).update { $0.websiteURL = #bind(website.value) }.execute(db)
      facts.dossier.sources.websiteURL = .init(url: website.source, at: now)
    }
  }

  private static func applyDossier(_ incoming: BLRefreshContract.Place, enabled: Set<String>, diff: RefreshDiff.PlaceDiff,
    facts: inout PlaceFacts, now: Date) {
    if let known = incoming.known_for {
      if isEnabled(.knownFor, value: known.value, enabled: enabled, diff: diff) {
        facts.dossier.knownFor = .init(value: known.value, source: .init(url: known.source, at: now))
      }
      let dishesValue = known.dishes.joined(separator: ", ")
      if !known.dishes.isEmpty, isEnabled(.dishes, value: dishesValue, enabled: enabled, diff: diff) {
        facts.dossier.dishes = known.dishes.map { .init(value: $0, source: .init(url: known.source, at: now)) }
      }
    }
    for rating in incoming.ratings {
      let value = "\(rating.site) \(rating.value.formatted()) (\(rating.count))"
      guard isEnabled(.rating(rating.site), value: value, enabled: enabled, diff: diff) else { continue }
      facts.dossier.ratings.removeAll { $0.site.localizedCaseInsensitiveCompare(rating.site) == .orderedSame }
      facts.dossier.ratings.append(.init(site: rating.site, value: rating.value, scale: rating.scale,
        count: rating.count, url: rating.url, seenAt: now))
    }
    if let menu = incoming.menu, isEnabled(.menu, value: menu.url, enabled: enabled, diff: diff) {
      facts.dossier.menuURL = .init(value: menu.url, source: .init(url: menu.url, at: now))
    }
  }

  private static func applyBooking(_ incoming: BLRefreshContract.Place, enabled: Set<String>, diff: RefreshDiff.PlaceDiff,
    facts: inout PlaceFacts, timeZoneID: String, now: Date) {
    if let booking = incoming.booking {
      let value = booking.rule.windowRule?.summary ?? (booking.rule == .noReservations ? "Walk-in only" : "Any time")
      if booking.rule == .noReservations, isEnabled(.walkInOnly, value: value, enabled: enabled, diff: diff) {
        facts.dossier.walkInOnly = true; facts.bookingWindow = nil
      } else if isEnabled(.booking, value: value, enabled: enabled, diff: diff), let rule = booking.rule.windowRule {
        facts.dossier.walkInOnly = false
        facts.bookingWindow = PlaceBookingWindow(rule: rule, timeZoneID: timeZoneID, source: .chat,
          sourceURL: booking.source, quote: booking.quote, foundAt: now)
      }
      if let url = booking.url, isEnabled(.bookingURL, value: url, enabled: enabled, diff: diff) {
        facts.bookingURL = url
        facts.dossier.sources.bookingURL = .init(url: booking.source, quote: booking.quote, at: now)
      }
    }
  }

  private static func applyHours(_ incoming: BLRefreshContract.Place, enabled: Set<String>, diff: RefreshDiff.PlaceDiff,
    place: Place, now: Date, in db: Database) throws {
    guard let hours = incoming.hours, let line = diff.lines.first(where: { $0.field == .hours }), enabled.contains(line.id),
      let parsed = WeeklyHoursParser.parse(hours.lines) else { return }
    let merged = WeeklyHoursChange.merge(old: place.hours?.hours, incoming: parsed)
    let schedule = PlaceHours(hours: merged, source: .website, sourceURL: hours.source, asPrinted: hours.quote, readAt: now)
    try Place.find(place.id).update {
      $0.hoursEncoded = #bind(schedule.hours.encoded())
      $0.hoursSource = #bind(PlaceHoursSource.website.rawValue)
      $0.hoursSourceURL = #bind(schedule.sourceURL)
      $0.hoursAsPrinted = #bind(schedule.asPrinted)
      $0.hoursReadAt = #bind(now)
    }.execute(db)
  }

  private static func restore(_ fact: PlaceFact, current: PlaceFacts, written: PlaceFacts,
    before: PlaceFacts, into result: inout PlaceFacts) -> Int {
    let changedByRefresh: Bool = switch fact {
    case .businessStatus: before.businessStatus != written.businessStatus || before.dossier.sources.businessStatus != written.dossier.sources.businessStatus
    case .priceLevel: before.priceLevel != written.priceLevel || before.dossier.sources.priceLevel != written.dossier.sources.priceLevel
    case .knownFor: before.dossier.knownFor != written.dossier.knownFor
    case .dishes: before.dossier.dishes != written.dossier.dishes
    case .rating: false
    case .bookingWindow: before.bookingWindow != written.bookingWindow
    case .bookingURL: before.bookingURL != written.bookingURL || before.dossier.sources.bookingURL != written.dossier.sources.bookingURL
    case .menuURL: before.dossier.menuURL != written.dossier.menuURL
    case .walkInOnly: before.dossier.walkInOnly != written.dossier.walkInOnly
    }
    guard changedByRefresh else { return 0 }
    switch fact {
    case .businessStatus:
      guard current.businessStatus == written.businessStatus,
        current.dossier.sources.businessStatus == written.dossier.sources.businessStatus else { return -1 }
      result.businessStatus = before.businessStatus; result.dossier.sources.businessStatus = before.dossier.sources.businessStatus
    case .priceLevel:
      guard current.priceLevel == written.priceLevel, current.dossier.sources.priceLevel == written.dossier.sources.priceLevel else { return -1 }
      result.priceLevel = before.priceLevel; result.dossier.sources.priceLevel = before.dossier.sources.priceLevel
    case .knownFor:
      guard current.dossier.knownFor == written.dossier.knownFor else { return -1 }
      result.dossier.knownFor = before.dossier.knownFor
    case .dishes:
      guard current.dossier.dishes == written.dossier.dishes else { return -1 }
      result.dossier.dishes = before.dossier.dishes
    case .rating: return 0
    case .bookingWindow:
      guard current.bookingWindow == written.bookingWindow else { return -1 }
      result.bookingWindow = before.bookingWindow
    case .bookingURL:
      guard current.bookingURL == written.bookingURL,
        current.dossier.sources.bookingURL == written.dossier.sources.bookingURL else { return -1 }
      result.bookingURL = before.bookingURL; result.dossier.sources.bookingURL = before.dossier.sources.bookingURL
    case .menuURL:
      guard current.dossier.menuURL == written.dossier.menuURL else { return -1 }
      result.dossier.menuURL = before.dossier.menuURL
    case .walkInOnly:
      guard current.dossier.walkInOnly == written.dossier.walkInOnly else { return -1 }
      result.dossier.walkInOnly = before.dossier.walkInOnly
    }
    return 1
  }

  private static func restoreHours(_ hours: PlaceHours?, current: Place, now: Date, in db: Database) throws {
    let encoded = hours?.hours.encoded()
    try Place.find(current.id).update { row in
      row.hoursEncoded = #bind(encoded)
      row.hoursSource = #bind(hours?.source.rawValue)
      row.hoursSourceURL = #bind(hours?.sourceURL)
      row.hoursAsPrinted = #bind(hours?.asPrinted)
      row.hoursReadAt = #bind(hours?.readAt)
      row.updatedAt = #bind(now)
    }.execute(db)
  }
}

