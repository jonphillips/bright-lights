import BrightLightsSchema
import Foundation
import Observation

public enum PlaceQuerySheetTarget: Equatable, Sendable {
  case base(UUID)
  case shelf(UUID, UUID)
  case customShelf(UUID)
  case newLens(UUID)
}

@MainActor
@Observable
public final class PlaceQuerySheetModel: Identifiable, Equatable {
  public let target: PlaceQuerySheetTarget
  public let scope: [Place]
  public let context: PlaceQueryContext
  public private(set) var query: PlaceQuery
  public var nameMatch: String
  public var shelfTitle: String
  public let note: String?
  private let isNewer: Bool
  nonisolated public var id: String {
    switch target {
    case let .base(id): "base-\(id)"
    case let .shelf(_, id): "shelf-\(id)"
    case let .customShelf(id): "custom-shelf-\(id)"
    case let .newLens(id): "new-\(id)"
    }
  }

  public init(target: PlaceQuerySheetTarget, rawQuery: String? = nil, title: String? = nil,
    scope: [Place], context: PlaceQueryContext) {
    self.target = target
    self.scope = scope
    self.context = context
    let decoded: PlaceQuery
    var note: String?
    var isNewer = false
    if let rawQuery {
      do { decoded = try PlaceQuery.decode(rawQuery) }
      catch PlaceQueryError.newer {
        decoded = PlaceQuery()
        note = "Made by a newer Bright Lights. Update to edit it."
        isNewer = true
      }
      catch {
        decoded = PlaceQuery()
        note = switch target {
        case .shelf, .customShelf: "This shelf couldn't be read. Choose its places again."
        case .base: "This base couldn't be read. Choose its places again."
        case .newLens: nil
        }
      }
    } else { decoded = PlaceQuery() }
    query = decoded
    nameMatch = decoded.text ?? ""
    shelfTitle = title ?? ""
    self.note = note
    self.isNewer = isNewer
  }

  nonisolated public static func == (lhs: PlaceQuerySheetModel, rhs: PlaceQuerySheetModel) -> Bool {
    lhs.id == rhs.id
  }

  public static func isRepairable(_ rawQuery: String) -> Bool {
    do { _ = try PlaceQuery.decode(rawQuery); return true }
    catch PlaceQueryError.newer { return false }
    catch { return true }
  }

  public var isShelf: Bool {
    switch target { case .shelf, .customShelf: true; case .base, .newLens: false }
  }

  public var missingProblems: [PlaceQueryProblem] {
    guard case let .broken(problems) = query.resolve(in: context) else { return [] }
    return problems
  }

  public var canSave: Bool { !isNewer && missingProblems.isEmpty }

  public var matchingCount: Int {
    guard case let .resolved(resolved) = query.resolve(in: context) else { return 0 }
    return scope.filter { resolved.includes($0, context: context) }.count
  }

  public var counts: PlaceQueryCounts { PlaceQueryCounts(query: query, places: scope, context: context) }

  /// Meals show when Food is chosen or no kind is, and whenever a meal is chosen, so a meal that
  /// still narrows the query can always be seen and unchosen.
  public var showsMeals: Bool { query.kinds.isEmpty || query.kinds.contains(.food) || !query.meals.isEmpty }

  public func setText(_ text: String) {
    nameMatch = text
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    query.text = trimmed.isEmpty ? nil : trimmed
  }

  public func toggle(_ kind: PlaceKind) { toggle(kind, in: &query.kinds) }
  public func toggle(_ meal: Meal) { toggle(meal, in: &query.meals) }
  public func toggle(_ standing: PlaceQueryStanding) { toggle(standing, in: &query.standings) }
  public func toggleList(_ id: UUID) { toggle(id, in: &query.listIDs) }

  public func toggleLabel(_ id: UUID) {
    toggle(id, in: &query.labelIDs)
  }

  public func remove(_ problem: PlaceQueryProblem) {
    switch problem {
    case let .missingLabel(id): query.labelIDs.remove(id)
    case let .missingList(id): query.listIDs.remove(id)
    }
  }

  public func save(using lensModel: LensModel) async throws -> PlaceLens? {
    guard canSave else { return nil }
    switch target {
    case let .base(lensID):
      try await lensModel.setBaseQuery(id: lensID, query: query)
      return nil
    case let .shelf(_, shelfID):
      try await lensModel.setShelfQuery(id: shelfID, query: query, title: shelfTitle)
      return nil
    case let .customShelf(lensID):
      try await lensModel.addShelf(lensID: lensID, query: query, title: shelfTitle)
      return nil
    case let .newLens(householdID):
      let name = PlaceLensEvaluation.queryTitle(query, context: context)
      return try await lensModel.create(householdID: householdID, name: name, query: query)
    }
  }

  private func toggle<Value: Hashable>(_ value: Value, in values: inout Set<Value>) {
    if !values.insert(value).inserted { values.remove(value) }
  }
}
