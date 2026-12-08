import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

@Suite struct PlaceFactsSummaryTests {
  @Test func priceAndBestRatingMakeACompactSummary() {
    let source = PlaceSource(url: "https://invented.example", at: Date(timeIntervalSince1970: 10))
    let rating = PlaceRating(site: "Tripadvisor", value: 4.5, scale: 5, count: 1203,
      url: "https://invented.example/rating", seenAt: source.at)
    #expect(PlaceFactsSummary.make(nil) == nil)
    let priceSource = PlaceDossier(sources: .init(priceLevel: source))
    #expect(PlaceFactsSummary.make(.init(priceLevel: 2, dossier: priceSource)) == "$$")
    #expect(PlaceFactsSummary.make(.init(dossier: .init(ratings: [rating]))) == "Tripadvisor 4.5")
    #expect(PlaceFactsSummary.make(.init(priceLevel: 2, dossier: .init(ratings: [rating], sources: .init(priceLevel: source))))
      == "$$ · Tripadvisor 4.5")
  }

  @Test func mostReviewedRatingWinsAndClosedForGoodReplacesHoursLine() {
    let now = Date(timeIntervalSince1970: 10)
    let source = PlaceSource(url: "https://invented.example", at: now)
    let ratings = [
      PlaceRating(site: "Yelp", value: 4.8, scale: 5, count: 200, url: "https://yelp.example", seenAt: now),
      PlaceRating(site: "Tripadvisor", value: 4.5, scale: 5, count: 1203, url: "https://tripadvisor.example", seenAt: now),
    ]
    let openFacts = PlaceFacts(priceLevel: 2, dossier: .init(ratings: ratings, sources: .init(priceLevel: source)))
    let closedFacts = PlaceFacts(businessStatus: .closed,
      dossier: .init(ratings: ratings, sources: .init(businessStatus: source)))
    #expect(PlaceFactsSummary.make(openFacts) == "$$ · Tripadvisor 4.5")
    #expect(PlaceFactsSummary.hoursLine(closedFacts, hours: nil, today: now) == "Closed for good")
  }

  @Test func hoursCaptionNamesOwnHostAndNormalizesWWWOnEitherSide() {
    let date = Date(timeIntervalSince1970: 1_701_900_000)
    #expect(PlaceSourceCaption.make(sourceURL: "https://restaurant.example/hours", at: date,
      websiteURL: "https://restaurant.example") == "From their site, Dec 6")
    #expect(PlaceSourceCaption.make(sourceURL: "https://restaurant.example/hours", at: date,
      websiteURL: "https://www.restaurant.example") == "From their site, Dec 6")
    #expect(PlaceSourceCaption.make(sourceURL: "https://www.tripadvisor.com/place", at: date,
      websiteURL: "https://restaurant.example") == "From tripadvisor.com, Dec 6")
  }
}
