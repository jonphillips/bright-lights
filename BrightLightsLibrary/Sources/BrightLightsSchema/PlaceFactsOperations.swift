import Foundation
import SQLiteData

extension PlaceOperations {
  public static func setFacts(_ facts: PlaceFacts, for placeID: UUID, now: Date, in db: Database) throws {
    try Place.update { row in
      row.businessStatus = #bind(facts.businessStatus)
      row.priceLevel = #bind(facts.priceLevel)
      if !facts.dossier.walkInOnly || facts.bookingWindow != nil {
        row.bookingWindowEncoded = #bind(facts.bookingWindow?.encoded())
      }
      row.bookingURL = #bind(facts.bookingURL)
      row.dossierEncoded = #bind(facts.encodedDossier())
      row.refreshedAt = #bind(facts.refreshedAt)
      row.updatedAt = #bind(now)
    }.where { $0.id.eq(placeID) }.execute(db)
  }

  public static func clearFacts(for placeID: UUID, now: Date, in db: Database) throws {
    try Place.update { row in
      row.businessStatus = #bind(nil as PlaceBusinessStatus?)
      row.priceLevel = #bind(nil as Int?)
      row.bookingWindowEncoded = #bind(nil as String?)
      row.bookingURL = #bind(nil as String?)
      row.dossierEncoded = #bind(nil as String?)
      row.refreshedAt = #bind(nil as Date?)
      row.updatedAt = #bind(now)
    }.where { $0.id.eq(placeID) }.execute(db)
  }

  public static func removeFact(_ fact: PlaceFact, for placeID: UUID, now: Date, in db: Database) throws {
    guard var place = try Place.find(placeID).fetchOne(db) else { return }
    var facts = place.facts
    let valueKey: String?
    switch fact {
    case .businessStatus:
      valueKey = facts.businessStatus?.rawValue
      facts.businessStatus = nil
      facts.dossier.sources.businessStatus = nil
    case .priceLevel:
      valueKey = facts.priceLevel.map(String.init)
      facts.priceLevel = nil
      facts.dossier.sources.priceLevel = nil
    case .knownFor:
      valueKey = facts.dossier.knownFor?.value
      facts.dossier.knownFor = nil
    case .dishes:
      valueKey = facts.dossier.dishes.map(\.value).joined(separator: ",")
      facts.dossier.dishes = []
    case let .rating(site):
      valueKey = facts.dossier.ratings.first(where: { $0.site == site }).map { "\($0.value)/\($0.scale)" }
      facts.dossier.ratings.removeAll { $0.site == site }
    case .bookingWindow:
      valueKey = PlaceBookingWindow.decode(place.bookingWindowEncoded)?.rule.summary
      facts.bookingWindow = nil
    case .bookingURL:
      valueKey = facts.bookingURL
      facts.bookingURL = nil
      facts.dossier.sources.bookingURL = nil
    case .menuURL:
      valueKey = facts.dossier.menuURL?.value
      facts.dossier.menuURL = nil
    case .walkInOnly:
      valueKey = facts.dossier.walkInOnly ? "true" : nil
      facts.dossier.walkInOnly = false
      facts.bookingWindow = PlaceBookingWindow.decode(place.bookingWindowEncoded)
    }
    let preservedWindow = place.bookingWindowEncoded
    if let valueKey {
      facts.dossier.declined.append(.init(field: fact.field, valueKey: valueKey, at: now))
    }
    place.facts = facts
    if fact == .bookingWindow { place.bookingWindowEncoded = nil }
    else if facts.dossier.walkInOnly { place.bookingWindowEncoded = preservedWindow }
    try Place.update { row in
      row.businessStatus = #bind(place.businessStatus)
      row.priceLevel = #bind(place.priceLevel)
      row.bookingWindowEncoded = #bind(place.bookingWindowEncoded)
      row.bookingURL = #bind(place.bookingURL)
      row.dossierEncoded = #bind(place.dossierEncoded)
      row.refreshedAt = #bind(place.refreshedAt)
      row.updatedAt = #bind(now)
    }.where { $0.id.eq(placeID) }.execute(db)
  }
}
