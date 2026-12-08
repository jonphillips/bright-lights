import BrightLightsSchema
import BookingWindowKit
import Dependencies
import Foundation
import Observation

@MainActor
@Observable
public final class PlaceFactsModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.date.now) private var dateNow

  public init() {}

  public func remove(_ fact: PlaceFact, from placeID: UUID) async throws {
    let now = dateNow
    try await database.write { db in
      try PlaceOperations.removeFact(fact, for: placeID, now: now, in: db)
    }
  }

  public func seedSampleFacts(for placeID: UUID) async throws {
    let now = dateNow
    let statusSource = PlaceSource(url: "https://sample-diner.example/about", quote: "We are open daily.", at: now)
    let bookingSource = PlaceSource(url: "https://sample-diner.example/reservations",
      quote: "Reservations open 30 days ahead at 9:00.", at: now)
    let menuSource = PlaceSource(url: "https://sample-diner.example/menu", quote: "Our house specialties.", at: now)
    let dossier = PlaceDossier(
      knownFor: PlaceSourcedText(value: "Hand-cut pasta and a lively dining room.", source: statusSource),
      dishes: [
        PlaceSourcedText(value: "Rigatoni alla vodka", source: menuSource),
        PlaceSourcedText(value: "Olive oil cake", source: menuSource),
      ],
      ratings: [
        PlaceRating(site: "Tripadvisor", value: 4.5, scale: 5, count: 1203,
          url: "https://tripadvisor.sample-diner.example/reviews", seenAt: now),
        PlaceRating(site: "Yelp", value: 4.2, scale: 5, count: 324,
          url: "https://yelp.sample-diner.example/reviews", seenAt: now),
      ],
      menuURL: PlaceSourcedText(value: "https://sample-diner.example/menu", source: menuSource),
      sources: .init(businessStatus: statusSource, priceLevel: statusSource,
        websiteURL: statusSource, bookingURL: bookingSource)
    )
    let facts = try requireSampleFacts(
      businessStatus: .open,
      priceLevel: 2,
      bookingWindow: PlaceBookingWindow(
        rule: .daysAhead(30, releaseTime: LocalTime(hour: 9, minute: 0)),
        timeZoneID: "America/New_York", source: .chat, sourceURL: bookingSource.url,
        quote: bookingSource.quote, foundAt: now
      ),
      bookingURL: "https://reservations.sample-diner.example/sample-diner",
      websiteURL: "https://sample-diner.example",
      dossier: dossier,
      refreshedAt: now
    )
    try await database.write { db in
      try PlaceOperations.setFacts(facts, for: placeID, now: now, in: db)
    }
  }

  public func clearFacts(for placeID: UUID) async throws {
    let now = dateNow
    try await database.write { db in
      try PlaceOperations.clearFacts(for: placeID, now: now, in: db)
    }
  }
}

private func requireSampleFacts(
  businessStatus: PlaceBusinessStatus,
  priceLevel: Int,
  bookingWindow: PlaceBookingWindow,
  bookingURL: String,
  websiteURL: String,
  dossier: PlaceDossier,
  refreshedAt: Date
) throws -> PlaceFacts {
  guard let facts = PlaceFacts(businessStatus: businessStatus, priceLevel: priceLevel,
    bookingWindow: bookingWindow, bookingURL: bookingURL, websiteURL: websiteURL,
    dossier: dossier, refreshedAt: refreshedAt) else {
    throw PlaceFactsError.invalidSample
  }
  return facts
}

private enum PlaceFactsError: Error {
  case invalidSample
}
