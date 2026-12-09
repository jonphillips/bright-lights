import Foundation

/// A portable, versioned description of a set of places.
public struct PlaceQuery: Equatable, Sendable {
  public var labelIDs: Set<UUID>
  public var kinds: Set<PlaceKind>
  public var meals: Set<Meal>
  public var standings: Set<PlaceQueryStanding>
  public var listIDs: Set<UUID>
  public var text: String?

  public init(labelIDs: Set<UUID> = [], kinds: Set<PlaceKind> = [], meals: Set<Meal> = [],
    standings: Set<PlaceQueryStanding> = [], listIDs: Set<UUID> = [], text: String? = nil) {
    self.labelIDs = labelIDs; self.kinds = kinds; self.meals = meals; self.standings = standings
    self.listIDs = listIDs; self.text = text
  }

  public func encode() throws -> String {
    var value: [String: Any] = ["v": 1]
    if !labelIDs.isEmpty { value["labels"] = labelIDs.map(\.uuidString).sorted() }
    if !kinds.isEmpty { value["kinds"] = kinds.map(\.rawValue).sorted() }
    if !meals.isEmpty { value["meals"] = meals.map(\.rawValue).sorted() }
    if !standings.isEmpty { value["standings"] = standings.map(\.rawValue).sorted() }
    if !listIDs.isEmpty { value["lists"] = listIDs.map(\.uuidString).sorted() }
    if let text { value["text"] = text }
    let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
    guard let encoded = String(data: data, encoding: .utf8) else { throw PlaceQueryError.unreadable }
    return encoded
  }

  public static func decode(_ value: String) throws -> Self {
    guard let data = value.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data),
      let json = object as? [String: Any], let version = json["v"] as? Int else { throw PlaceQueryError.unreadable }
    guard version <= 1 else { throw PlaceQueryError.newer }
    func strings(_ key: String) throws -> [String] {
      guard let raw = json[key] else { return [] }
      guard let values = raw as? [String] else { throw PlaceQueryError.unreadable }
      return values
    }
    let labels = try strings("labels").compactMap(UUID.init(uuidString:))
    let rawLabels = try strings("labels")
    guard labels.count == rawLabels.count else { throw PlaceQueryError.unreadable }
    let rawKinds = try strings("kinds")
    let kinds = rawKinds.compactMap(PlaceKind.init(rawValue:))
    let rawMeals = try strings("meals")
    let meals = rawMeals.compactMap(Meal.init(rawValue:))
    let rawStandings = try strings("standings")
    let standings = rawStandings.compactMap(PlaceQueryStanding.init(rawValue:))
    guard kinds.count == rawKinds.count, meals.count == rawMeals.count, standings.count == rawStandings.count else {
      throw PlaceQueryError.newer
    }
    let rawLists = try strings("lists").compactMap(UUID.init(uuidString:))
    let listStrings = try strings("lists")
    guard rawLists.count == listStrings.count else { throw PlaceQueryError.unreadable }
    let text: String?
    if let raw = json["text"] {
      guard let string = raw as? String else { throw PlaceQueryError.unreadable }
      text = string
    } else { text = nil }
    return Self(labelIDs: Set(labels), kinds: Set(kinds), meals: Set(meals), standings: Set(standings),
      listIDs: Set(rawLists), text: text)
  }
}

public enum PlaceQueryStanding: String, Equatable, Hashable, Sendable {
  case toTry
  case tried
  case notForUs
}

public enum PlaceQueryError: Error, Equatable, Sendable {
  case unreadable
  case newer
}
