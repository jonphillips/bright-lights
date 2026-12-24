import BrightLightsSchema
import Foundation

public struct PlaceCheckSheet: Equatable, Sendable {
  public struct Row: Identifiable, Equatable, Sendable {
    public var place: Place
    public var lastVisit: Date?
    public var season: PlaceSeason
    public var listBadges: [String]
    public var today: Date
    public var distanceMeters: Double? = nil
    public var hasUnknownHours: Bool
    public var id: UUID { place.id }
  }

  public struct Group: Identifiable, Equatable, Sendable {
    public var title: String
    public var rows: [Row]
    public var id: String { title }
  }

  public var groups: [Group]
  public var filteredPlaces: [Place]
  public var placesMissingMeals: [Place]
  public var missingMealsCount: Int

  public static func searching(
    _ places: [Place], householdID: UUID, query: String, visits: [PlaceVisit],
    memberships: [UUID: [PlaceListMembership]], today: Date
  ) -> Self {
    let matches = PlaceMapSearchResult.matchingPlaces(places, householdID: householdID, query: query, limit: .max)
    return Self(places: matches, visits: visits,
      filter: PlaceFilter(includesNotForUs: true, memberships: memberships, today: today), today: today)
  }

  public init(places: [Place], visits: [PlaceVisit], filter: PlaceFilter = PlaceFilter(), today: Date = .now) {
    let filteredPlaces = filter.filtered(places)
    self.filteredPlaces = filteredPlaces
    let mealIndependentFilter = PlaceFilter(
      kind: filter.kind, meal: .any, standing: filter.standing, includesNotForUs: filter.includesNotForUs,
      hidesOutOfSeason: filter.hidesOutOfSeason, onlyTryingForTable: filter.onlyTryingForTable, listChoice: filter.listChoice,
      memberships: filter.memberships, lists: filter.lists, today: filter.today, selectedLabelIDs: filter.selectedLabelIDs,
      labelIDs: filter.labelIDs, vocabulary: filter.vocabulary, open: filter.open, near: filter.near
    )
    let placesMissingMeals = mealIndependentFilter.filtered(places)
      .filter { $0.kind == .food && $0.meals.values.isEmpty }
    self.placesMissingMeals = placesMissingMeals
    missingMealsCount = filter.kind == .food && filter.meal != .any ? placesMissingMeals.count : 0
    let lastVisits = Dictionary(grouping: visits, by: \.placeID).mapValues { $0.map(\.day).max() }
    let priorities: [(PlaceStanding, (Place) -> Bool)] = [
      (.toTry(.high), { if case .toTry(.high) = $0.standing { true } else { false } }),
      (.toTry(.normal), { if case .toTry(.normal) = $0.standing { true } else { false } }),
      (.toTry(.someday), { if case .toTry(.someday) = $0.standing { true } else { false } }),
      (.tried(.ourPlace), { if case .tried(.ourPlace) = $0.standing { true } else { false } }),
      (.tried(.wouldReturn), { if case .tried(.wouldReturn) = $0.standing { true } else { false } }),
      (.tried(nil), { if case .tried(nil) = $0.standing { true } else { false } }),
      (.tried(.onceWasEnough), { if case .tried(.onceWasEnough) = $0.standing { true } else { false } }),
      (.notForUs, { $0.standing == .notForUs })
    ]
    groups = priorities.compactMap { standing, matches in
      let title = PlaceCardWords.standing(standing)
      let rows = filteredPlaces.filter(matches).sorted {
        if let near = filter.near {
          let left = near.distance(to: $0)
          let right = near.distance(to: $1)
          if left != right { return left < right }
        }
        let order = NameOrder.compare($0.name, $1.name)
        return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
      }.map { place in
        Row(place: place, lastVisit: lastVisits[place.id] ?? nil,
          season: PlaceSeason.resolve(place.when, today: today),
          listBadges: filter.memberships[place.id]?.map(\.badgeText) ?? [], today: today,
          distanceMeters: filter.near?.distance(to: place), hasUnknownHours: filter.hasUnknownHours(for: place))
      }
      return rows.isEmpty ? nil : Group(title: title, rows: rows)
    }
  }
}

public enum PlaceCardWords {
  public static func standing(_ standing: PlaceStanding) -> String {
    switch standing {
    case .toTry(.high): "High priority"
    case .toTry(.normal): "To try"
    case .toTry(.someday): "Someday"
    case .tried(.ourPlace): "Our place"
    case .tried(.wouldReturn): "Would return"
    case .tried(nil): "Tried"
    case .tried(.onceWasEnough): "Once was enough"
    case .notForUs: "Not for us"
    }
  }

  public static func season(_ season: PlaceSeason, today: Date) -> String? {
    return switch season {
    case .always: nil
    case let .inSeason(endsOn?): inSeasonEnd(endsOn, today: today)
    case .inSeason(nil): nil
    case let .outOfSeason(nextOn): "Next on \(date(nextOn))"
    case let .ended(on): "Ended \(date(on))"
    }
  }

  private static func inSeasonEnd(_ endsOn: Date, today: Date) -> String? {
    let today = newYorkCalendar.startOfDay(for: today)
    let windowEnd = newYorkCalendar.date(byAdding: .day, value: deadlineWindowDays, to: today) ?? today
    return endsOn <= windowEnd ? "Ends \(date(endsOn))" : nil
  }

  // Deadlines uses a 60-day planning window; place rows surface the same near-term closing date.
  private static let deadlineWindowDays = 60
  private static let newYorkCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }()

  public static func date(_ value: Date) -> String {
    value.formatted(Date.FormatStyle(timeZone: TimeZone(identifier: "America/New_York")!).month(.abbreviated).day())
  }
}

public extension PlaceKind {
  var symbol: String {
    switch self {
    case .food: "fork.knife"
    case .drink: "wineglass"
    case .coffee: "cup.and.saucer"
    case .park: "tree"
    case .shop: "bag"
    case .sight: "eye"
    case .activity: "figure.walk"
    case .other: "mappin.and.ellipse"
    }
  }
}
