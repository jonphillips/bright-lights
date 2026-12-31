import BrightLightsSchema
import Foundation

public enum PlaceLensQueryProblem: Equatable, Sendable, Identifiable {
  case missingLabel(UUID)
  case missingList(UUID)
  case unreadable
  case newer
  public var id: String {
    switch self {
    case let .missingLabel(id): "label-\(id)"
    case let .missingList(id): "list-\(id)"
    case .unreadable: "unreadable"
    case .newer: "newer"
    }
  }
}

public enum PlaceLensPlaces: Equatable, Sendable {
  case places([Place])
  case empty
  case broken([PlaceLensQueryProblem])
}

public struct PlaceLensShelfEvaluation: Equatable, Sendable, Identifiable {
  public var shelf: PlaceLensShelf
  public var title: String
  public var state: PlaceLensPlaces
  public var id: UUID { shelf.id }
}

public struct PlaceLensEvaluation: Equatable, Sendable {
  public var base: PlaceLensPlaces
  public var shelves: [PlaceLensShelfEvaluation]
  public var remainder: [Place]
  public var score: PlaceListScore

  public init(lens: PlaceLens, shelves: [PlaceLensShelf], places: [Place], context: PlaceQueryContext) {
    guard let query = try? PlaceQuery.decode(lens.baseQuery) else {
      base = .broken([Self.decodeProblem(lens.baseQuery)])
      self.shelves = []; remainder = []; score = PlaceListScore(places: [])
      return
    }
    guard case let .resolved(resolvedBase) = query.resolve(in: context) else {
      base = .broken(Self.resolutionProblems(query.resolve(in: context)))
      self.shelves = []; remainder = []; score = PlaceListScore(places: [])
      return
    }
    let basePlaces = places.filter { resolvedBase.includes($0, context: context) }
    base = basePlaces.isEmpty ? .empty : .places(basePlaces)
    score = PlaceListScore(places: basePlaces)
    self.shelves = PlaceLensOperations.ordered(shelves).map { shelf in
      let title = Self.title(for: shelf, context: context)
      guard let shelfQuery = try? PlaceQuery.decode(shelf.query) else {
        return PlaceLensShelfEvaluation(shelf: shelf, title: title, state: .broken([Self.decodeProblem(shelf.query)]))
      }
      guard case let .resolved(resolvedShelf) = shelfQuery.resolve(in: context) else {
        return PlaceLensShelfEvaluation(shelf: shelf, title: title,
          state: .broken(Self.resolutionProblems(shelfQuery.resolve(in: context))))
      }
      let matches = basePlaces.filter { resolvedShelf.includes($0, context: context) }
        .sorted { NameOrder.areInIncreasingOrder($0.name, $1.name) }
      return PlaceLensShelfEvaluation(shelf: shelf, title: title, state: matches.isEmpty ? .empty : .places(matches))
    }
    let covered = Set(self.shelves.flatMap { evaluation -> [UUID] in
      if case let .places(rows) = evaluation.state { rows.map(\.id) } else { [] }
    })
    remainder = basePlaces.filter { !covered.contains($0.id) }.sorted {
      NameOrder.areInIncreasingOrder($0.name, $1.name)
    }
  }

  public static func title(for shelf: PlaceLensShelf, context: PlaceQueryContext) -> String {
    if let title = shelf.title, !title.isEmpty { return title }
    guard let query = try? PlaceQuery.decode(shelf.query) else { return "Shelf" }
    return queryTitle(query, context: context)
  }

  public static func queryTitle(_ query: PlaceQuery, context: PlaceQueryContext) -> String {
    // IDs resolve through survivors, as matching does. A label or list that's gone has no name left to show
    // (the query holds IDs only), so it reads "Missing label" or "Missing list" in its place.
    let availableLabels = context.vocabulary.facets.flatMap(\.labels) + context.vocabulary.looseLabels
    let availableLabelIDs = Set(availableLabels.map(\.id))
    let labelIDs = Set(query.labelIDs.map { context.vocabulary.survivorIDs[$0] ?? $0 })
    let names = availableLabels.filter { labelIDs.contains($0.id) }.map(\.name)
    let missingLabels = labelIDs.filter { !availableLabelIDs.contains($0) }.map { _ in "Missing label" }
    let listSurvivors = PlaceListSurvivors.survivorIDs(in: context.lists)
    let listIDs = Set(query.listIDs.map { listSurvivors[$0] ?? $0 })
    let lists = context.lists.filter { listIDs.contains($0.id) }.map(PlaceListShortName.value(for:))
      .sorted { NameOrder.areInIncreasingOrder($0, $1) }
    let missingLists = listIDs.filter { id in !context.lists.contains(where: { $0.id == id }) }.map { _ in "Missing list" }
    let parts = names + missingLabels + query.kinds.sorted { $0.rawValue < $1.rawValue }.map { $0.rawValue.capitalized }
      + query.meals.sorted { $0.rawValue < $1.rawValue }.map(\.title)
      + PlaceQueryStanding.allCases.filter { query.standings.contains($0) }.map(standingTitle)
      + lists + missingLists
      + (query.text.map { ["\"\($0)\""] } ?? [])
    return parts.isEmpty ? "All places" : parts.joined(separator: " · ")
  }

  /// A problem's name in a banner or a Fix chip. A gone label or list can't be named: the query holds IDs only.
  public static func problemTitle(_ problem: PlaceLensQueryProblem) -> String {
    switch problem {
    case .missingLabel: "Missing label"
    case .missingList: "Missing list"
    case .unreadable: "Couldn’t be read"
    case .newer: "Made by a newer Bright Lights"
    }
  }

  private static func standingTitle(_ standing: PlaceQueryStanding) -> String {
    switch standing {
    case .toTry: "To try"
    case .tried: "Tried"
    case .notForUs: "Not for us"
    }
  }

  private static func decodeProblem(_ raw: String) -> PlaceLensQueryProblem {
    do { _ = try PlaceQuery.decode(raw); return .unreadable }
    catch PlaceQueryError.newer { return .newer }
    catch { return .unreadable }
  }

  private static func resolutionProblems(_ resolution: PlaceQueryResolution) -> [PlaceLensQueryProblem] {
    guard case let .broken(problems) = resolution else { return [] }
    return problems.map {
      switch $0 { case let .missingLabel(id): .missingLabel(id); case let .missingList(id): .missingList(id) }
    }
  }
}

public enum PlaceLensSuggestionGroup: Hashable, Sendable, Identifiable {
  case facet(UUID, String)
  case loose
  case lists
  case kinds
  case meals
  public var id: String {
    switch self { case let .facet(id, _): "facet-\(id)"; case .loose: "loose"; case .lists: "lists"; case .kinds: "kinds"; case .meals: "meals" }
  }
  public var title: String { switch self { case let .facet(_, name): name; case .loose: "Other labels"; case .lists: "Lists"; case .kinds: "Kinds"; case .meals: "Meals" } }
}

public struct PlaceLensSuggestion: Equatable, Sendable, Identifiable {
  public var group: PlaceLensSuggestionGroup
  public var name: String
  public var count: Int
  public var query: PlaceQuery
  public var id: String { (try? query.encode()) ?? name }
}

public enum PlaceLensSuggestions {
  public static func make(basePlaces: [Place], existingShelves: [PlaceLensShelf], context: PlaceQueryContext) -> [PlaceLensSuggestion] {
    let counts = PlaceQueryCounts(query: .init(), places: basePlaces, context: context)
    let existing = Set(existingShelves.compactMap { try? PlaceQuery.decode($0.query).encode() })
    var result: [PlaceLensSuggestion] = []
    func append(_ group: PlaceLensSuggestionGroup, _ candidates: [(String, UUID?, PlaceQuery)], _ count: (PlaceQuery) -> Int) {
      for (name, _, query) in candidates.sorted(by: { left, right in
        let lhs = count(left.2), rhs = count(right.2)
        return lhs == rhs ? NameOrder.areInIncreasingOrder(left.0, right.0) : lhs > rhs
      }) {
        let value = count(query)
        guard value > 0, value < basePlaces.count, !existing.contains((try? query.encode()) ?? "") else { continue }
        result.append(PlaceLensSuggestion(group: group, name: name, count: value, query: query))
      }
    }
    for facet in context.vocabulary.facets {
      append(.facet(facet.id, facet.name), facet.labels.map { ($0.name, $0.id, PlaceQuery(labelIDs: [$0.id])) }) { counts.labels[$0.labelIDs.first ?? UUID()] ?? 0 }
    }
    append(.loose, context.vocabulary.looseLabels.map { ($0.name, $0.id, PlaceQuery(labelIDs: [$0.id])) }) { counts.labels[$0.labelIDs.first ?? UUID()] ?? 0 }
    append(.lists, context.lists.map { (PlaceListShortName.value(for: $0), $0.id, PlaceQuery(listIDs: [$0.id])) }) { counts.lists[$0.listIDs.first ?? UUID()] ?? 0 }
    append(.kinds, PlaceKind.allCases.map { ($0.rawValue.capitalized, nil, PlaceQuery(kinds: [$0])) }) { counts.kinds[$0.kinds.first ?? .other] ?? 0 }
    append(.meals, Meal.allCases.map { ($0.title, nil, PlaceQuery(meals: [$0])) }) { counts.meals[$0.meals.first ?? .breakfast] ?? 0 }
    return result
  }
}

public enum PlaceMosaic {
  public static func frames(count: Int, size: CGSize) -> [CGRect] {
    let width = max(0, size.width)
    let height = max(0, size.height)
    let gapX = min(2, width)
    let gapY = min(2, height)
    let halfWidth = (width - gapX) / 2
    let halfHeight = (height - gapY) / 2
    let topLeft = CGRect(x: 0, y: 0, width: halfWidth, height: halfHeight)
    let topRight = CGRect(x: halfWidth + gapX, y: 0, width: halfWidth, height: halfHeight)
    let bottomLeft = CGRect(x: 0, y: halfHeight + gapY, width: halfWidth, height: halfHeight)
    let bottomRight = CGRect(x: halfWidth + gapX, y: halfHeight + gapY, width: halfWidth, height: halfHeight)
    switch count {
    case 1: return [CGRect(origin: .zero, size: CGSize(width: width, height: height))]
    case 2:
      return [CGRect(x: 0, y: 0, width: halfWidth, height: height),
        CGRect(x: halfWidth + gapX, y: 0, width: halfWidth, height: height)]
    case 3:
      return [CGRect(x: 0, y: 0, width: halfWidth, height: height), topRight, bottomRight]
    case 4: return [topLeft, topRight, bottomLeft, bottomRight]
    default: return []
    }
  }

  public static func coverIDs(places: [Place], coverIDsByPlaceID: [UUID: UUID]) -> [UUID] {
    var seen = Set<UUID>()
    var result: [UUID] = []
    for place in places {
      guard let coverID = coverIDsByPlaceID[place.id], seen.insert(coverID).inserted else { continue }
      result.append(coverID)
      if result.count == 4 { break }
    }
    return result
  }
}
