import BrightLightsSchema
import Foundation

/// A query-only summary of the activity recorded during one stay.
public struct StayRecap: Equatable, Sendable {
  public struct Show: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var listing: Listing?

    public init(listing: Listing) {
      id = listing.id
      title = listing.title
      self.listing = listing
    }

    public init(record: TasteRecord) {
      id = record.id
      title = record.title
      listing = nil
    }
  }

  public struct PlaceVisitSummary: Equatable, Sendable, Identifiable {
    public var place: Place
    public var visitCount: Int
    public var isNew: Bool
    public var regularVisitNumber: Int?
    public var meals: Set<Meal>
    public var id: UUID { place.id }
  }

  public struct LabelSummary: Equatable, Sendable, Identifiable {
    public var name: String
    public var id: String { name }
  }

  public struct ListProgress: Equatable, Sendable, Identifiable {
    public var list: PlaceList
    public var before: Int
    public var after: Int
    public var id: UUID { list.id }
  }

  public struct GotAway: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var listing: Listing?

    public init(listing: Listing) {
      id = listing.id
      title = listing.title
      self.listing = listing
    }

    public init(record: TasteRecord) {
      id = record.id
      title = record.title
      listing = nil
    }
  }

  public var shows: [Show]
  public var places: [PlaceVisitSummary]
  public var newNeighborhoods: [LabelSummary]
  public var newCuisines: [LabelSummary]
  public var listProgress: [ListProgress]
  public var gotAway: [GotAway]

  public var showCount: Int { shows.count }
  public var placeCount: Int { places.count }
  public var newPlaceCount: Int { places.filter(\.isNew).count }
  /// No shows and no visits: the recap is left out, even when a listing got away.
  public var isEmpty: Bool { shows.isEmpty && places.isEmpty }

  public var headline: String {
    var parts: [String] = []
    if showCount > 0 { parts.append("\(showCount) \(showCount == 1 ? "show" : "shows")") }
    if placeCount > 0 {
      let new = newPlaceCount > 0 ? ", \(newPlaceCount) new" : ""
      parts.append("\(placeCount) \(placeCount == 1 ? "place" : "places")\(new)")
    }
    if !newNeighborhoods.isEmpty {
      parts.append("\(newNeighborhoods.count) new \(newNeighborhoods.count == 1 ? "neighborhood" : "neighborhoods")")
    }
    return parts.joined(separator: " · ")
  }

  /// `through` bounds an in-progress recap to days already completed.
  public static func make(
    stay: Stay, listings: [Listing], reactions: [Reaction], tasteRecords: [TasteRecord], sources: [Source], visits: [PlaceVisit], places: [Place],
    facets: [PlaceFacet], labels: [PlaceLabel], assignments: [PlaceLabelAssignment],
    lists: [PlaceList], entries: [PlaceListEntry], through: Date? = nil, calendar: Calendar
  ) -> Self {
    var calendar = calendar
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let start = calendar.startOfDay(for: stay.arrivesOn)
    let stayEnd = calendar.startOfDay(for: StayRules.departureDate(stay.departure, arrival: start, calendar: calendar))
    let end = min(stayEnd, through.map(calendar.startOfDay(for:)) ?? stayEnd)
    guard end >= start else { return .init(shows: [], places: [], newNeighborhoods: [], newCuisines: [], listProgress: [], gotAway: []) }

    let during = visits.filter { let day = calendar.startOfDay(for: $0.day); return start <= day && day <= end }
    let before = visits.filter { calendar.startOfDay(for: $0.day) < start }
    let placesByID = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let reactionByListing = Dictionary(grouping: reactions, by: \.listingID)
      .compactMapValues { WhatsOnProjection.latestReaction(in: $0) }
    let archived = archivedRecords(tasteRecords, listings: listings, sources: sources,
      householdID: stay.householdID, days: start...end, calendar: calendar)
    let liveShows = listings.compactMap { listing -> (date: Date, row: Show)? in
      let attended = listing.asAttending(reactionByListing[listing.id])
      let day = calendar.startOfDay(for: attended.startsAt)
      guard start <= day && day <= end && reactionByListing[listing.id]?.kind == .went else { return nil }
      return (attended.startsAt, Show(listing: listing))
    }
    let archivedShows = archived.filter { $0.kind == .went }.map { (date: $0.startsAt, row: Show(record: $0)) }
    let shows = (liveShows + archivedShows).sorted {
      $0.date == $1.date ? $0.row.id.uuidString < $1.row.id.uuidString : $0.date < $1.date
    }.map(\.row)
    let visitedIDs = Set(during.map(\.placeID))
    let beforeCounts = Dictionary(grouping: before, by: \.placeID).mapValues(\.count)
    let duringByPlace = Dictionary(grouping: during, by: \.placeID)
    let placeSummaries = duringByPlace.compactMap { id, rows -> PlaceVisitSummary? in
      guard let place = placesByID[id] else { return nil }
      let previousCount = beforeCounts[id, default: 0]
      let total = previousCount + rows.count
      return PlaceVisitSummary(
        place: place, visitCount: rows.count, isNew: previousCount == 0,
        regularVisitNumber: total >= 3 ? total : nil,
        meals: Set(rows.compactMap(\.meal))
      )
    }.sorted { NameOrder.areInIncreasingOrder($0.place.name, $1.place.name) }

    let neighborhoods = newLabels(for: .neighborhood, visitedIDs: visitedIDs, priorVisits: before,
      facets: facets, labels: labels, assignments: assignments)
    let cuisines = newLabels(for: .cuisine, visitedIDs: visitedIDs, priorVisits: before,
      facets: facets, labels: labels, assignments: assignments)
    let visitedByEnd = Set(visits.filter { calendar.startOfDay(for: $0.day) <= end }.map(\.placeID))
    let listProgress = listProgress(lists: lists, entries: entries, places: places,
      visitedIDs: visitedIDs, priorCounts: beforeCounts,
      firstVisitedLater: Set(visits.map(\.placeID)).subtracting(visitedByEnd))
    let liveGotAway = listings.filter { listing in
      let day = calendar.startOfDay(for: listing.startsAt)
      return start <= day && day <= end && reactionByListing[listing.id]?.kind == .interested
    }.map { (date: $0.startsAt, row: GotAway(listing: $0)) }
    let archivedGotAway = archived.filter { $0.kind == .interested }.map { (date: $0.startsAt, row: GotAway(record: $0)) }
    let gotAway = (liveGotAway + archivedGotAway).sorted {
      $0.date == $1.date ? $0.row.id.uuidString < $1.row.id.uuidString : $0.date < $1.date
    }.map(\.row)
    return Self(shows: shows, places: placeSummaries,
      newNeighborhoods: neighborhoods, newCuisines: cuisines,
      listProgress: listProgress, gotAway: gotAway)
  }

  private static func archivedRecords(
    _ tasteRecords: [TasteRecord], listings: [Listing], sources: [Source],
    householdID: UUID, days: ClosedRange<Date>, calendar: Calendar
  ) -> [TasteRecord] {
    let sourceByID = Dictionary(sources.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    struct Key: Hashable {
      let registryID: String
      let stableKey: String
    }
    let listingKeys = Set(listings.compactMap { listing in
      sourceByID[listing.sourceID].map { Key(registryID: $0.registryID, stableKey: listing.stableKey) }
    })
    return tasteRecords.filter { record in
      let day = calendar.startOfDay(for: record.startsAt)
      return record.householdID == householdID && days.contains(day)
        && !listingKeys.contains(Key(registryID: record.sourceRegistryID, stableKey: record.stableKey))
    }
  }

  private static func newLabels(
    for seed: PlaceFacetSeed, visitedIDs: Set<UUID>, priorVisits: [PlaceVisit],
    facets: [PlaceFacet], labels: [PlaceLabel], assignments: [PlaceLabelAssignment]
  ) -> [LabelSummary] {
    let facetIDs = Set(facets.filter { $0.seedKey == seed }.map(\.id))
    let labelsByID = Dictionary(labels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let labelIDsByPlace = Dictionary(grouping: assignments, by: \.placeID).mapValues { Set($0.map(\.labelID)) }
    func names(for placeID: UUID) -> [String] {
      (labelIDsByPlace[placeID] ?? []).compactMap { labelID in
        guard let label = labelsByID[labelID], let facetID = label.facetID, facetIDs.contains(facetID) else { return nil }
        return label.name
      }
    }
    let currentNames = visitedIDs.flatMap(names(for:))
    let earlierNames = Set(priorVisits.flatMap { names(for: $0.placeID).map(PlaceLabel.normalized) })
    return Set(currentNames.filter { !earlierNames.contains(PlaceLabel.normalized($0)) })
      .sorted { PlaceLabel.normalized($0) < PlaceLabel.normalized($1) }.map(LabelSummary.init(name:))
  }

  /// Tried is today's standing, as the list screen counts it, less places first visited after the recap's end,
  /// so an older stay's numbers don't move when a later stay tries more of the list.
  private static func listProgress(
    lists: [PlaceList], entries: [PlaceListEntry], places: [Place], visitedIDs: Set<UUID>, priorCounts: [UUID: Int],
    firstVisitedLater: Set<UUID>
  ) -> [ListProgress] {
    let triedIDs = Set(places.filter { if case .tried = $0.standing { true } else { false } }.map(\.id))
      .subtracting(firstVisitedLater)
    let placeIDsByList = Dictionary(grouping: entries.filter { $0.leftOn == nil }, by: \.listID)
      .mapValues { Set($0.map(\.placeID)) }
    return lists.compactMap { list in
      guard let memberIDs = placeIDsByList[list.id], !memberIDs.isDisjoint(with: visitedIDs) else { return nil }
      let after = memberIDs.intersection(triedIDs).count
      let newlyTried = visitedIDs.intersection(memberIDs).intersection(triedIDs).filter { priorCounts[$0, default: 0] == 0 }.count
      return ListProgress(list: list, before: max(0, after - newlyTried), after: after)
    }.sorted { PlaceList.order($0.list, $1.list) }
  }
}
