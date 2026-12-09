import BrightLightsSchema
import Foundation

public struct PlaceQueryContext: Equatable, Sendable {
  public var vocabulary: PlaceVocabulary
  public var labelIDs: [UUID: Set<UUID>]
  public var memberships: [UUID: [PlaceListMembership]]
  public var lists: [PlaceList]

  public init(vocabulary: PlaceVocabulary, labelIDs: [UUID: Set<UUID>], memberships: [UUID: [PlaceListMembership]],
    lists: [PlaceList] = []) {
    self.vocabulary = vocabulary; self.labelIDs = labelIDs; self.memberships = memberships; self.lists = lists
  }
}

public struct ResolvedPlaceQuery: Equatable, Sendable {
  public var query: PlaceQuery
  public init(_ query: PlaceQuery) { self.query = query }

  public func includes(_ place: Place, context: PlaceQueryContext) -> Bool {
    let query = self.query
    if !query.kinds.isEmpty && !query.kinds.contains(place.kind) { return false }
    if !query.meals.isEmpty && query.meals.isDisjoint(with: place.meals.values) { return false }
    if !query.standings.isEmpty && !query.standings.contains(where: { $0.matches(place.standing) }) { return false }
    if !query.listIDs.isEmpty {
      let ids = Set(context.memberships[place.id, default: []].map { $0.list.id })
      if query.listIDs.isDisjoint(with: ids) { return false }
    }
    if let text = query.text, !PlaceLabel.normalized(place.name).contains(PlaceLabel.normalized(text)) { return false }
    return Self.labelsMatch(query.labelIDs, placeLabels: context.labelIDs[place.id, default: []], vocabulary: context.vocabulary)
  }

  static func labelsMatch(_ selectedIDs: Set<UUID>, placeLabels: Set<UUID>, vocabulary: PlaceVocabulary) -> Bool {
    let selected = Set(selectedIDs.compactMap { vocabulary.survivorIDs[$0] })
    let assigned = Set(placeLabels.compactMap { vocabulary.survivorIDs[$0] })
    for facet in vocabulary.facets {
      let facetLabels = Set(facet.labels.map(\.id))
      let alternatives = selected.intersection(facetLabels)
      if !alternatives.isEmpty && alternatives.isDisjoint(with: assigned) { return false }
    }
    let facetedIDs = Set(vocabulary.facets.flatMap { $0.labels.map(\.id) })
    return selected.subtracting(facetedIDs).isSubset(of: assigned)
  }
}

public enum PlaceQueryProblem: Equatable, Sendable, Identifiable {
  case missingLabel(UUID)
  case missingList(UUID)
  public var id: String { switch self { case let .missingLabel(id): "label-\(id)"; case let .missingList(id): "list-\(id)" } }
}

public enum PlaceQueryResolution: Equatable, Sendable {
  case resolved(ResolvedPlaceQuery)
  case broken([PlaceQueryProblem])
}

public extension PlaceQuery {
  func resolve(in context: PlaceQueryContext) -> PlaceQueryResolution {
    let labels = Set(context.vocabulary.facets.flatMap { $0.labels.map(\.id) } + context.vocabulary.looseLabels.map(\.id))
    let listSurvivors = PlaceListSurvivors.survivorIDs(in: context.lists)
    var resolvedLabels = Set<UUID>()
    var resolvedLists = Set<UUID>()
    var problems: [PlaceQueryProblem] = []
    for id in labelIDs {
      guard let survivor = context.vocabulary.survivorIDs[id], labels.contains(survivor) else {
        problems.append(.missingLabel(id)); continue
      }
      resolvedLabels.insert(survivor)
    }
    for id in listIDs {
      guard let survivor = listSurvivors[id], context.lists.contains(where: { $0.id == survivor }) else {
        problems.append(.missingList(id)); continue
      }
      resolvedLists.insert(survivor)
    }
    guard problems.isEmpty else { return .broken(problems.sorted { $0.id < $1.id }) }
    var resolved = self
    resolved.labelIDs = resolvedLabels
    resolved.listIDs = resolvedLists
    return .resolved(ResolvedPlaceQuery(resolved))
  }
}

private extension PlaceQueryStanding {
  func matches(_ standing: PlaceStanding) -> Bool {
    switch (self, standing) {
    case (.toTry, .toTry): true
    case (.tried, .tried): true
    case (.notForUs, .notForUs): true
    default: false
    }
  }
}

public struct PlaceQueryCounts: Equatable, Sendable {
  public var kinds: [PlaceKind: Int]
  public var meals: [Meal: Int]
  public var standings: [PlaceQueryStanding: Int]
  public var lists: [UUID: Int]
  public var labels: [UUID: Int]

  public init(query: PlaceQuery, places: [Place], context: PlaceQueryContext) {
    func count(_ candidate: PlaceQuery) -> Int {
      guard case let .resolved(resolved) = candidate.resolve(in: context) else { return 0 }
      return places.filter { resolved.includes($0, context: context) }.count
    }
    kinds = Dictionary(uniqueKeysWithValues: PlaceKind.allCases.map { kind in
      (kind, countWith(query) { $0.kinds = [kind] })
    })
    meals = Dictionary(uniqueKeysWithValues: Meal.allCases.map { meal in
      (meal, countWith(query) { $0.meals = [meal] })
    })
    standings = Dictionary(uniqueKeysWithValues: PlaceQueryStanding.allCases.map { standing in
      (standing, countWith(query) { $0.standings = [standing] })
    })
    let allLists = Set(context.lists.map(\.id) + context.memberships.values.flatMap { $0.map { $0.list.id } })
    lists = Dictionary(uniqueKeysWithValues: allLists.map { id in (id, countWith(query) { $0.listIDs = [id] }) })
    let allLabels = Set(context.vocabulary.facets.flatMap { $0.labels.map(\.id) } + context.vocabulary.looseLabels.map(\.id))
    let facetLabels = context.vocabulary.facets.map { Set($0.labels.map(\.id)) }
    labels = Dictionary(uniqueKeysWithValues: allLabels.map { id in
      var candidate = query
      if let member = facetLabels.first(where: { $0.contains(id) }) {
        candidate.labelIDs.subtract(member)
        candidate.labelIDs.insert(id)
      } else {
        candidate.labelIDs.insert(id)
      }
      return (id, count(candidate))
    })

    func countWith(_ source: PlaceQuery, _ configure: (inout PlaceQuery) -> Void) -> Int {
      var candidate = source
      candidate.kinds = source.kinds; candidate.meals = source.meals; candidate.standings = source.standings
      candidate.listIDs = source.listIDs
      configure(&candidate)
      return count(candidate)
    }
  }
}

private extension PlaceQueryStanding {
  static var allCases: [Self] { [.toTry, .tried, .notForUs] }
}

