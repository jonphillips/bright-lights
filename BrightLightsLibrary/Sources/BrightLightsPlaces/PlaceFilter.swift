import BrightLightsSchema
import Foundation
import OpeningHoursKit

public struct PlaceFilter: Equatable, Sendable {
  public enum ChipTitle {
    public static func meal(_ choice: MealChoice) -> String { choice == .any ? "Meal" : choice.title }
    public static func open(_ day: OpenDay?) -> String {
      guard let day else { return "Open" }
      return day == .today ? "Open today" : "Open \(day.title)"
    }
    public static func list(_ choice: ListChoice, lists: [PlaceList]) -> String {
      switch choice {
      case .anyPlace: "List"
      case .onAnyList: "On any list"
      case let .list(id): lists.first(where: { $0.id == id }).map(PlaceListShortName.value(for:)) ?? "List"
      }
    }
    public static func labels(count: Int) -> String { count == 0 ? "Labels" : "Labels \(count)" }
    public static func filters(includesNotForUs: Bool, hidesOutOfSeason: Bool, onlyTryingForTable: Bool = false) -> String {
      let count = [includesNotForUs, hidesOutOfSeason, onlyTryingForTable].filter { $0 }.count
      return count == 0 ? "Filters" : "Filters \(count)"
    }
  }
  public enum OpenDay: Equatable, Sendable {
    case today
    case weekday(Weekday)

    public static let weekdays: [Self] = Weekday.allCases.map(Self.weekday)

    public init?(storedValue: String) {
      if storedValue == "today" { self = .today; return }
      guard let weekday = Weekday.allCases.first(where: { $0.label.lowercased() == storedValue.lowercased() }) else { return nil }
      self = .weekday(weekday)
    }

    public var storedValue: String {
      switch self {
      case .today: "today"
      case let .weekday(weekday): weekday.label.lowercased()
      }
    }

    public var title: String {
      switch self {
      case .today: "Today"
      case let .weekday(weekday): weekday.label
      }
    }

    public func resolvedWeekday(today: Date, calendar: Calendar = .current) -> Weekday? {
      switch self {
      case .today: Weekday.from(today, calendar: calendar)
      case let .weekday(weekday): weekday
      }
    }
  }

  public enum ListChoice: Equatable, Sendable {
    case anyPlace
    case onAnyList
    case list(UUID)

    /// Reads the device-local stored value: empty for Any place, `any`, or a list's ID.
    /// A list that no longer exists reads as Any place.
    public init(storedValue: String, lists: [PlaceList]) {
      if storedValue == "any" { self = .onAnyList; return }
      if let id = UUID(uuidString: storedValue), lists.contains(where: { $0.id == id }) { self = .list(id); return }
      self = .anyPlace
    }

    public var storedValue: String {
      switch self {
      case .anyPlace: ""
      case .onAnyList: "any"
      case let .list(id): id.uuidString
      }
    }
  }
  public enum Kind: String, CaseIterable, Sendable {
    case all
    case food
    case drink
    case coffee
    case park
    case shop
    case sight
    case activity
    case other

    public static var allCases: [Self] { [.food, .all, .drink, .coffee, .park, .shop, .sight, .activity, .other] }

    public var placeKind: PlaceKind? { self == .all ? nil : PlaceKind(rawValue: rawValue) }
    public var title: String { self == .all ? "All" : rawValue.capitalized }
  }

  public enum MealChoice: String, CaseIterable, Sendable {
    case any
    case lunch
    case dinner
    case breakfast
    case lateNight

    public var meal: BrightLightsSchema.Meal? { self == .any ? nil : BrightLightsSchema.Meal(rawValue: rawValue) }
    public var title: String { self == .any ? "Any meal" : meal?.title ?? rawValue.capitalized }
  }

  public enum Standing: String, CaseIterable, Sendable {
    case toTry
    case tried
    case everything

    public var title: String {
      switch self {
      case .toTry: "To try"
      case .tried: "Tried"
      case .everything: "Everything"
      }
    }
  }

  public var kind: Kind
  public var meal: MealChoice
  public var standing: Standing
  public var includesNotForUs: Bool
  public var hidesOutOfSeason: Bool
  public var onlyTryingForTable: Bool
  public var listChoice: ListChoice
  public var memberships: [UUID: [PlaceListMembership]]
  public var lists: [PlaceList]
  public var today: Date
  public var selectedLabelIDs: Set<UUID>
  public var labelIDs: [UUID: Set<UUID>]
  public var vocabulary: PlaceVocabulary
  public var near: PlaceNearness?
  public var open: OpenDay?

  public var query: PlaceQuery {
    var standings: Set<PlaceQueryStanding>
    switch standing {
    case .toTry: standings = [.toTry]
    case .tried: standings = [.tried]
    case .everything: standings = [.toTry, .tried]
    }
    if includesNotForUs { standings.insert(.notForUs) }
    return PlaceQuery(
      labelIDs: selectedLabelIDs,
      kinds: kind.placeKind.map { [$0] } ?? [],
      meals: kind == .food ? (meal.meal.map { [$0] } ?? []) : [],
      standings: standings,
      listIDs: { if case let .list(id) = listChoice { [id] } else { [] } }()
    )
  }

  public init(
    kind: Kind = .all,
    meal: MealChoice = .any,
    standing: Standing = .everything,
    includesNotForUs: Bool = false,
    hidesOutOfSeason: Bool = false,
    onlyTryingForTable: Bool = false,
    listChoice: ListChoice = .anyPlace,
    memberships: [UUID: [PlaceListMembership]] = [:],
    lists: [PlaceList] = [],
    today: Date = .now,
    selectedLabelIDs: Set<UUID> = [],
    labelIDs: [UUID: Set<UUID>] = [:],
    vocabulary: PlaceVocabulary = .empty,
    open: OpenDay? = nil,
    near: PlaceNearness? = nil
  ) {
    self.kind = kind
    self.meal = meal
    self.standing = standing
    self.includesNotForUs = includesNotForUs
    self.hidesOutOfSeason = hidesOutOfSeason
    self.onlyTryingForTable = onlyTryingForTable
    self.listChoice = listChoice
    self.memberships = memberships
    self.lists = lists.isEmpty ? PlaceListSurvivors.uniqueLists(memberships.values.flatMap { $0.map(\.list) }) : lists
    self.today = today
    self.selectedLabelIDs = selectedLabelIDs
    self.labelIDs = labelIDs
    self.vocabulary = vocabulary
    self.near = near
    self.open = open
  }

  public func includes(_ place: Place) -> Bool {
    filtered([place]).contains { $0.id == place.id }
  }

  /// Resolves the query once, then applies screen-only rules to the collection.
  public func filtered(_ places: [Place]) -> [Place] {
    let context = PlaceQueryContext(vocabulary: vocabulary, labelIDs: labelIDs, memberships: memberships, lists: lists)
    let resolved = resolvedQuery(in: context)
    return places.filter { place in
      guard passesScreenChoices(place) else { return false }
      if case .onAnyList = listChoice, memberships[place.id, default: []].isEmpty { return false }
      return resolved.includes(place, context: context)
    }
  }

  /// Device-local filters treat a deleted label or list as unselected.
  private func resolvedQuery(in context: PlaceQueryContext) -> ResolvedPlaceQuery {
    var query = self.query
    switch query.resolve(in: context) {
    case let .resolved(resolved): return resolved
    case let .broken(problems):
      for problem in problems {
        switch problem {
        case let .missingLabel(id): query.labelIDs.remove(id)
        case let .missingList(id): query.listIDs.remove(id)
        }
      }
    }
    guard case let .resolved(resolved) = query.resolve(in: context) else {
      preconditionFailure("Removing unresolved IDs must produce a resolved place query")
    }
    return resolved
  }

  /// Rules that shape the Places screen but are not part of a saved query.
  public func passesScreenChoices(_ place: Place) -> Bool {
    if onlyTryingForTable && place.triesForTableSince == nil { return false }
    if let near, near.distance(to: place) > near.radius.meters { return false }
    guard passesOpenDay(place) else { return false }
    let season = PlaceSeason.resolve(place.when, today: today)
    if hidesOutOfSeason, case .outOfSeason = season { return false }
    if hidesOutOfSeason, case .ended = season { return false }
    if standing == .toTry, case .ended = season, case .once = place.when { return false }
    return true
  }

  /// True when the selected day passes because hours are missing or do not assert
  /// whether the place serves the selected meal.
  public func hasUnknownHours(for place: Place) -> Bool {
    guard let open, let weekday = open.resolvedWeekday(today: today) else { return false }
    guard let hours = place.hours?.hours else { return true }
    if let meal = meal.meal, kind == .food, let openingHoursMeal = meal.openingHoursKitMeal {
      return hours.serves(openingHoursMeal, on: weekday) == nil
    }
    if case .unknown = hours[weekday] { return true }
    return false
  }

  /// The Open day test alone, with no other dimension: a list's detail shows every place on it,
  /// not-for-us included, and narrows only by the day.
  public func passesOpenDay(_ place: Place) -> Bool {
    guard let open else { return true }
    if place.facts.businessStatus == .closed { return false }
    guard let weekday = open.resolvedWeekday(today: today), let hours = place.hours?.hours else { return true }
    switch hours[weekday] {
    case .closed:
      return false
    case .unknown:
      return true
    case .open:
      guard kind == .food, let meal = meal.meal, let openingHoursMeal = meal.openingHoursKitMeal else { return true }
      return hours.serves(openingHoursMeal, on: weekday) != false
    }
  }
}
