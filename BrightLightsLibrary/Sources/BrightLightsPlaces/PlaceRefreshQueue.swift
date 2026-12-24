import CryptoKit
import Foundation
import BrightLightsSchema

public struct PlaceRefreshQueue: Sendable {
  public enum Filter: Equatable, Sendable { case stay(UUID) }

  public struct Plan: Equatable, Sendable {
    public var item: StayPlanItem
    public var stay: Stay
    public init(item: StayPlanItem, stay: Stay) { self.item = item; self.stay = stay }
  }

  public struct Candidate: Equatable, Sendable, Identifiable {
    public var place: Place
    public var stay: Stay?
    public var planItem: StayPlanItem?
    public var id: UUID { place.id }
    public var ref: String { Self.ref(for: place.id) }

    public init(place: Place, stay: Stay? = nil, planItem: StayPlanItem? = nil) {
      self.place = place
      self.stay = stay
      self.planItem = planItem
    }

    private static func ref(for id: UUID) -> String { PlaceRefreshQueue.ref(for: id) }
  }

  /// ADR-0018 D2's normal page size and hard per-call cap.
  public static let defaultLimit = 10
  public static let maximumLimit = 25
  /// ADR-0018 D2's 60-day skip, expressed as 60 days × 24 hours × 60 minutes × 60 seconds.
  public static let refreshInterval: TimeInterval = 60 * 24 * 60 * 60

  public static func ref(for id: UUID) -> String {
    let digest = SHA256.hash(data: Data(id.uuidString.lowercased().utf8))
    // RFC 4648 base32 uses five bits per character; ADR-0018 D2 exposes the first eight.
    let alphabet = Array("abcdefghijklmnopqrstuvwxyz234567")
    var result = ""
    var buffer: UInt32 = 0
    var bits = 0
    for byte in digest {
      buffer = (buffer << 8) | UInt32(byte)
      bits += 8
      while bits >= 5 && result.count < 8 {
        bits -= 5
        result.append(alphabet[Int((buffer >> bits) & 31)])
      }
      if result.count == 8 { break }
    }
    return result
  }

  public static func next(
    places: [Place], plan: [Plan], now: Date,
    filter: Filter? = nil, limit: Int = defaultLimit
  ) -> [Candidate] {
    Array(due(places: places, plan: plan, now: now, filter: filter).prefix(min(max(limit, 0), maximumLimit)))
  }

  /// Every place due, in queue order, uncapped: `next` pages it, and its count is the chat's total.
  public static func due(places: [Place], plan: [Plan], now: Date, filter: Filter? = nil, waitingRefs: Set<String> = []) -> [Candidate] {
    let placeByID = Dictionary(uniqueKeysWithValues: places.map { ($0.id, $0) })
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let today = calendar.startOfDay(for: now)
    let stayFilter: UUID?
    if case let .some(.stay(id)) = filter { stayFilter = id } else { stayFilter = nil }
    let matchingPlans = plan.compactMap { plan -> Candidate? in
      let item = plan.item
      guard placeByID[item.placeID] != nil, stayFilter == nil || item.stayID == stayFilter else { return nil }
      return Candidate(place: placeByID[item.placeID]!, stay: plan.stay, planItem: item)
    }
    let upcomingPlans = matchingPlans.filter { ($0.stay?.dayRange(calendar: calendar).upperBound ?? .distantPast) >= today }
    var pinnedPriority: [UUID: Candidate] = [:]
    for candidate in upcomingPlans where candidate.place.facts.bookingWindow == nil && !candidate.place.facts.dossier.walkInOnly {
      if let current = pinnedPriority[candidate.place.id],
        (current.stay?.arrivesOn ?? .distantFuture) <= (candidate.stay?.arrivesOn ?? .distantFuture) { continue }
      pinnedPriority[candidate.place.id] = candidate
    }
    let eligible = places.filter { place in
      if case .notForUs = place.standing { return false }
      if place.facts.businessStatus == .closed || waitingRefs.contains(ref(for: place.id)) { return false }
      if stayFilter != nil && !matchingPlans.contains(where: { $0.place.id == place.id }) { return false }
      if pinnedPriority[place.id] != nil || needsTableRefresh(place) { return true }
      return place.facts.refreshedAt.map { now.timeIntervalSince($0) >= refreshInterval } ?? true
    }
    // The stay a place is shown with: its first-tier stay, else its earliest stay that hasn't ended. Never an ended one.
    var byID = pinnedPriority
    for candidate in upcomingPlans where pinnedPriority[candidate.place.id] == nil {
      if let current = byID[candidate.place.id],
        (current.stay?.arrivesOn ?? .distantFuture) <= (candidate.stay?.arrivesOn ?? .distantFuture) { continue }
      byID[candidate.place.id] = candidate
    }
    return eligible.sorted { lhs, rhs in
      let leftPinned = pinnedPriority[lhs.id]
      let rightPinned = pinnedPriority[rhs.id]
      if let leftPinned, let rightPinned {
        let left = leftPinned.stay?.arrivesOn ?? .distantFuture, right = rightPinned.stay?.arrivesOn ?? .distantFuture
        if left != right { return left < right }
        return NameOrder.areInIncreasingOrder(lhs.name, rhs.name)
      }
      if leftPinned != nil || rightPinned != nil { return leftPinned != nil }
      let leftTrying = needsTableRefresh(lhs), rightTrying = needsTableRefresh(rhs)
      if leftTrying != rightTrying { return leftTrying }
      let leftTier = tier(lhs)
      let rightTier = tier(rhs)
      if leftTier != rightTier { return leftTier < rightTier }
      if leftTier == 1, lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
      if leftTier == 3, lhs.facts.refreshedAt != rhs.facts.refreshedAt {
        return (lhs.facts.refreshedAt ?? .distantPast) < (rhs.facts.refreshedAt ?? .distantPast)
      }
      return NameOrder.areInIncreasingOrder(lhs.name, rhs.name)
    }.map { place in byID[place.id] ?? Candidate(place: place) }
  }

  private static func needsTableRefresh(_ place: Place) -> Bool {
    guard let since = place.triesForTableSince, place.facts.bookingWindow == nil,
      place.facts.businessStatus != .closed, !place.facts.dossier.walkInOnly else { return false }
    return place.facts.refreshedAt.map { $0 < since } ?? true
  }

  private static func tier(_ place: Place) -> Int {
    if place.facts.refreshedAt == nil { return 1 }
    if place.hours == nil && place.hoursCheckedAt != nil { return 2 }
    return 3
  }

  public static func resolve(_ ref: String, in places: [Place]) throws -> Place {
    try resolve(ref, in: places, using: self.ref(for:))
  }

  public static func resolve(_ ref: String, in places: [Place], using refFor: (UUID) -> String) throws -> Place {
    let matches = places.filter { refFor($0.id) == ref }
    guard matches.count < 2 else {
      throw BLRefreshContract.ContractError("Ref collision for \(ref): \(matches[0].name) and \(matches[1].name).")
    }
    guard let place = matches.first else { throw BLRefreshContract.ContractError("Unknown place ref \(ref).") }
    return place
  }
}
