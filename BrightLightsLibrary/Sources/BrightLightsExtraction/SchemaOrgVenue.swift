/// The schema.org types a venue's own page publishes as: Restaurant, LocalBusiness and Place, and the food and
/// drink types bars and cafés use instead. One list, so the hours reader and the share sheet agree on a venue.
public enum SchemaOrgVenue {
  public static let types: Set<String> = [
    "Restaurant", "LocalBusiness", "Place", "FoodEstablishment", "BarOrPub", "Brewery", "CafeOrCoffeeShop",
    "Bakery", "Distillery", "Winery", "FastFoodRestaurant", "IceCreamShop",
  ]

  /// Whether an `@type` value (a string or an array, bare or as a schema.org URL) names a venue.
  public static func isVenue(_ type: Any?) -> Bool {
    let types = (type as? [String]) ?? (type as? String).map { [$0] } ?? []
    return types.contains { raw in
      Self.types.contains(raw.split(separator: "/").last.map(String.init) ?? raw)
    }
  }
}
