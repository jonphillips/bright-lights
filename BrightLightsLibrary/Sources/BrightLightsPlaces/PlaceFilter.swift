import BrightLightsSchema
import Foundation

public struct PlaceFilter: Equatable, Sendable {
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

    public static var visibleCases: [Self] { [.any, .lunch, .dinner] }
    public static var moreCases: [Self] { [.breakfast, .lateNight] }
    public var meal: Meal? { self == .any ? nil : Meal(rawValue: rawValue) }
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
  public var listChoice: ListChoice
  public var memberships: [UUID: [PlaceListMembership]]
  public var today: Date
  public var labels: PlaceLabelFilter
  public var labelIDs: [UUID: Set<UUID>]
  public var vocabulary: PlaceVocabulary

  public init(
    kind: Kind = .all,
    meal: MealChoice = .any,
    standing: Standing = .everything,
    includesNotForUs: Bool = false,
    hidesOutOfSeason: Bool = false,
    listChoice: ListChoice = .anyPlace,
    memberships: [UUID: [PlaceListMembership]] = [:],
    today: Date = .now,
    labels: PlaceLabelFilter = PlaceLabelFilter(),
    labelIDs: [UUID: Set<UUID>] = [:],
    vocabulary: PlaceVocabulary = .empty
  ) {
    self.kind = kind
    self.meal = meal
    self.standing = standing
    self.includesNotForUs = includesNotForUs
    self.hidesOutOfSeason = hidesOutOfSeason
    self.listChoice = listChoice
    self.memberships = memberships
    self.today = today
    self.labels = labels
    self.labelIDs = labelIDs
    self.vocabulary = vocabulary
  }

  public func includes(_ place: Place) -> Bool {
    let placeMemberships = memberships[place.id, default: []]
    guard labels.includes(labelIDs[place.id, default: []], vocabulary: vocabulary) else { return false }
    switch listChoice {
    case .anyPlace: break
    case .onAnyList: guard !placeMemberships.isEmpty else { return false }
    case let .list(id): guard placeMemberships.contains(where: { $0.list.id == id }) else { return false }
    }
    let season = PlaceSeason.resolve(place.when, today: today)
    if hidesOutOfSeason, case .outOfSeason = season { return false }
    if hidesOutOfSeason, case .ended = season { return false }
    if standing == .toTry, case .ended = season, case .once = place.when { return false }
    guard kind.placeKind == nil || place.kind == kind.placeKind else { return false }
    if place.standing == .notForUs {
      return includesNotForUs
    }
    switch standing {
    case .toTry:
      guard case .toTry = place.standing else { return false }
    case .tried:
      guard case .tried = place.standing else { return false }
    case .everything:
      break
    }
    guard kind == .food, let meal = meal.meal else { return true }
    return place.kind == .food && place.meals.values.contains(meal)
  }
}

public struct PlaceLabelFilter: Equatable, Sendable {
  public var selectedIDs: Set<UUID>

  public init(selectedIDs: Set<UUID> = []) { self.selectedIDs = selectedIDs }

  public func includes(_ placeLabelIDs: Set<UUID>, vocabulary: PlaceVocabulary) -> Bool {
    let labels = Dictionary(uniqueKeysWithValues: vocabulary.facets.flatMap(\.labels).map { ($0.id, $0) } + vocabulary.looseLabels.map { ($0.id, $0) })
    let selected = selectedIDs.compactMap { id -> (UUID, PlaceVocabulary.Label)? in
      guard let survivor = vocabulary.survivorIDs[id], let label = labels[survivor] else { return nil }
      return (survivor, label)
    }
    guard !selected.isEmpty else { return true }
    let placeSurvivors = Set(placeLabelIDs.compactMap { vocabulary.survivorIDs[$0] })
    for facet in vocabulary.facets {
      let alternatives = Set(selected.compactMap { pair in
        facet.labels.contains(where: { $0.id == pair.0 }) ? pair.0 : nil
      })
      guard alternatives.isEmpty || !placeSurvivors.isDisjoint(with: alternatives) else { return false }
    }
    for (id, _) in selected where !vocabulary.facets.contains(where: { $0.labels.contains(where: { $0.id == id }) }) {
      guard placeSurvivors.contains(id) else { return false }
    }
    return true
  }

}
