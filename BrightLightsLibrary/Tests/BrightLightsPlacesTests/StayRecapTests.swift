@testable import BrightLightsPlaces
@testable import BrightLightsSchema
import Foundation
import Testing

@Suite struct StayRecapTests {
  private var calendar: Calendar {
    var value = Calendar(identifier: .gregorian)
    value.timeZone = TimeZone(identifier: "America/New_York")!
    return value
  }

  private func date(_ day: Int, hour: Int = 12) -> Date {
    calendar.date(from: DateComponents(year: 2027, month: 2, day: day, hour: hour))!
  }

  @Test func selectedNightPlacesLiveAndArchivedShowsInTheStay() {
    let household = UUID()
    let stay = Stay(id: UUID(), householdID: household, arrivesOn: date(2, hour: 0), departure: .booked(date(5, hour: 0)))
    let run = Listing(id: UUID(), sourceID: UUID(), stableKey: "run", title: "Invented Run",
      startsAt: date(1, hour: 0), closesAt: date(6, hour: 0), rung: .model, capturedBy: .mac)
    let night = date(3, hour: 19)
    let reaction = Reaction(id: UUID(), listingID: run.id, kind: .went, attendsAt: night)
    let record = TasteRecord(id: UUID(), householdID: household, sourceRegistryID: "venue", sourceName: "Venue",
      stableKey: "run", title: run.title, performers: "[]", startsAt: night, kind: .went,
      firstDecidedAt: night, updatedAt: night)
    func recap(_ listings: [Listing], _ records: [TasteRecord]) -> StayRecap {
      StayRecap.make(stay: stay, listings: listings, reactions: [reaction], tasteRecords: records, sources: [],
        visits: [], places: [], facets: [], labels: [], assignments: [], lists: [], entries: [], calendar: calendar)
    }
    #expect(recap([run], []).shows.first?.listing?.id == run.id)
    #expect(recap([], [record]).shows.map(\.title) == [run.title])
  }

  @Test func summarizesShowsVisitsLabelsListsRegularsAndInterestedShows() {
    let householdID = UUID()
    let stay = Stay(id: UUID(), householdID: householdID, arrivesOn: date(2, hour: 0), departure: .booked(date(5, hour: 0)))
    let lilia = Place(id: UUID(), householdID: householdID, name: "Lilia", latitude: 40.7, longitude: -73.9, standing: .tried(.ourPlace))
    let other = Place(id: UUID(), householdID: householdID, name: "Other", latitude: 40.7, longitude: -73.9, standing: .tried(nil))
    let earlierLilia = PlaceVisit(id: UUID(), placeID: lilia.id, day: date(1))
    let show = Listing(id: UUID(), sourceID: UUID(), stableKey: "show", title: "Show", startsAt: date(3), rung: .model, capturedBy: .mac)
    let interested = Listing(id: UUID(), sourceID: show.sourceID, stableKey: "interested", title: "Maybe", startsAt: date(4), rung: .model, capturedBy: .mac)
    let outside = Listing(id: UUID(), sourceID: show.sourceID, stableKey: "outside", title: "Outside", startsAt: date(6), rung: .model, capturedBy: .mac)
    let neighborhood = PlaceFacet(id: UUID(), householdID: householdID, name: "Neighborhood", seedKey: .neighborhood, position: 0, createdAt: date(1), updatedAt: date(1))
    let cuisine = PlaceFacet(id: UUID(), householdID: householdID, name: "Cuisine", seedKey: .cuisine, position: 1, createdAt: date(1), updatedAt: date(1))
    let greenpoint = PlaceLabel(id: UUID(), householdID: householdID, facetID: neighborhood.id, name: "Greenpoint", createdAt: date(1), updatedAt: date(1))
    let williamsburg = PlaceLabel(id: UUID(), householdID: householdID, facetID: neighborhood.id, name: "Williamsburg", createdAt: date(1), updatedAt: date(1))
    let italian = PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Italian", createdAt: date(1), updatedAt: date(1))
    let japanese = PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Japanese", createdAt: date(1), updatedAt: date(1))
    let assignments = [
      PlaceLabelAssignment(id: UUID(), placeID: lilia.id, labelID: williamsburg.id, createdAt: date(1)),
      PlaceLabelAssignment(id: UUID(), placeID: lilia.id, labelID: japanese.id, createdAt: date(1)),
      PlaceLabelAssignment(id: UUID(), placeID: other.id, labelID: greenpoint.id, createdAt: date(1)),
      PlaceLabelAssignment(id: UUID(), placeID: other.id, labelID: italian.id, createdAt: date(1))
    ]
    let list = PlaceList(id: UUID(), householdID: householdID, title: "NYT 100", shortName: "NYT 100", pageURL: "https://example.test/list", importedAt: date(1), createdAt: date(1), updatedAt: date(1))
    let entry = PlaceListEntry(id: UUID(), listID: list.id, placeID: lilia.id, rank: 1, nameAsListed: "Lilia", firstSeenOn: date(1), createdAt: date(1), updatedAt: date(1))
    let previousMembers = (0..<30).map { index in
      Place(id: UUID(), householdID: householdID, name: "Old \(index)", latitude: 40.7, longitude: -73.9, standing: .tried(nil))
    }
    let newMembers = (0..<2).map { index in
      Place(id: UUID(), householdID: householdID, name: "New \(index)", latitude: 40.7, longitude: -73.9, standing: .tried(nil))
    }
    let baselineEntries = previousMembers.enumerated().map { index, place in
      PlaceListEntry(id: UUID(), listID: list.id, placeID: place.id, rank: index + 2, nameAsListed: place.name, firstSeenOn: date(1), createdAt: date(1), updatedAt: date(1))
    }
    let newEntries = newMembers.enumerated().map { index, place in
      PlaceListEntry(id: UUID(), listID: list.id, placeID: place.id, rank: index + 32, nameAsListed: place.name, firstSeenOn: date(2), createdAt: date(2), updatedAt: date(2))
    }
    let result = StayRecap.make(
      stay: stay, listings: [outside, interested, show],
      reactions: [Reaction(id: UUID(), listingID: show.id, kind: .went), Reaction(id: UUID(), listingID: interested.id, kind: .interested)],
      tasteRecords: [], sources: [], visits: [earlierLilia, PlaceVisit(id: UUID(), placeID: lilia.id, day: date(2), meal: .dinner),
        PlaceVisit(id: UUID(), placeID: lilia.id, day: date(3)), PlaceVisit(id: UUID(), placeID: lilia.id, day: date(4)),
        PlaceVisit(id: UUID(), placeID: other.id, day: date(4)),
        PlaceVisit(id: UUID(), placeID: newMembers[0].id, day: date(3)), PlaceVisit(id: UUID(), placeID: newMembers[1].id, day: date(4))],
      places: [lilia, other] + previousMembers + newMembers, facets: [neighborhood, cuisine],
      labels: [greenpoint, williamsburg, italian, japanese], assignments: assignments, lists: [list],
      entries: [entry] + baselineEntries + newEntries + [PlaceListEntry(id: UUID(), listID: list.id, placeID: other.id, rank: 34, nameAsListed: other.name, firstSeenOn: date(2), createdAt: date(2), updatedAt: date(2))], calendar: calendar
    )

    #expect(result.shows.map(\.listing?.id) == [show.id])
    #expect(result.places.map(\.place.id).count == 4)
    #expect(result.places.first?.isNew == false)
    #expect(result.places.last?.isNew == true)
    #expect(result.places.first?.regularVisitNumber == 4)
    #expect(result.places.first?.meals == [.dinner])
    #expect(result.newNeighborhoods.map(\.name) == ["Greenpoint"])
    #expect(result.newCuisines.map(\.name) == ["Italian"])
    #expect(result.listProgress.first?.before == 31)
    #expect(result.listProgress.first?.after == 34)
    #expect(result.gotAway.map(\.listing?.id) == [interested.id])
    #expect(result.headline == "1 show · 4 places, 3 new · 1 new neighborhood")
  }

  @Test func boundsCurrentStayToCompletedDaysAndLeavesEmptyRecapEmpty() {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2, hour: 0), departure: .open)
    let place = Place(id: UUID(), householdID: stay.householdID, name: "Today", latitude: 40.7, longitude: -73.9)
    let today = PlaceVisit(id: UUID(), placeID: place.id, day: date(3))
    let yesterday = PlaceVisit(id: UUID(), placeID: place.id, day: date(2))
    let inputs = (listings: [Listing](), reactions: [Reaction](), places: [place], facets: [PlaceFacet](), labels: [PlaceLabel](), assignments: [PlaceLabelAssignment](), lists: [PlaceList](), entries: [PlaceListEntry]())
    let soFar = StayRecap.make(stay: stay, listings: inputs.listings, reactions: inputs.reactions,
      tasteRecords: [], sources: [], visits: [today, yesterday], places: inputs.places, facets: inputs.facets, labels: inputs.labels,
      assignments: inputs.assignments, lists: inputs.lists, entries: inputs.entries, through: date(2), calendar: calendar)
    let emptyStay = Stay(id: UUID(), householdID: stay.householdID, arrivesOn: date(10), departure: .open)
    let empty = StayRecap.make(stay: emptyStay, listings: [], reactions: [], tasteRecords: [], sources: [], visits: [], places: [], facets: [], labels: [],
      assignments: [], lists: [], entries: [], calendar: calendar)

    #expect(soFar.placeCount == 1)
    #expect(empty.isEmpty)
    #expect(empty.headline.isEmpty)
  }

  @Test func listProgressIgnoresLaterStaysAndPlacesNotTried() {
    let householdID = UUID()
    let stay = Stay(id: UUID(), householdID: householdID, arrivesOn: date(2, hour: 0), departure: .booked(date(5, hour: 0)))
    let before = Place(id: UUID(), householdID: householdID, name: "Before", latitude: 40.7, longitude: -73.9, standing: .tried(nil))
    let during = Place(id: UUID(), householdID: householdID, name: "During", latitude: 40.7, longitude: -73.9, standing: .tried(nil))
    let disliked = Place(id: UUID(), householdID: householdID, name: "Disliked", latitude: 40.7, longitude: -73.9, standing: .notForUs)
    let later = Place(id: UUID(), householdID: householdID, name: "Later", latitude: 40.7, longitude: -73.9, standing: .tried(nil))
    let list = PlaceList(id: UUID(), householdID: householdID, title: "Invented 50", pageURL: "https://example.test/fifty", importedAt: date(1), createdAt: date(1), updatedAt: date(1))
    let entries = [before, during, disliked, later].enumerated().map { index, place in
      PlaceListEntry(id: UUID(), listID: list.id, placeID: place.id, rank: index + 1, nameAsListed: place.name, firstSeenOn: date(1), createdAt: date(1), updatedAt: date(1))
    }
    let result = StayRecap.make(
      stay: stay, listings: [], reactions: [],
      tasteRecords: [], sources: [], visits: [PlaceVisit(id: UUID(), placeID: before.id, day: date(1)), PlaceVisit(id: UUID(), placeID: during.id, day: date(3)),
        PlaceVisit(id: UUID(), placeID: disliked.id, day: date(3)), PlaceVisit(id: UUID(), placeID: later.id, day: date(20))],
      places: [before, during, disliked, later], facets: [], labels: [], assignments: [], lists: [list], entries: entries,
      calendar: calendar
    )

    #expect(result.listProgress.map(\.before) == [1])
    #expect(result.listProgress.map(\.after) == [2])
  }

  @Test func readsTheLatestReactionForAListing() {
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2, hour: 0), departure: .open)
    let show = Listing(id: UUID(), sourceID: UUID(), stableKey: "show", title: "Show", startsAt: date(9), rung: .model, capturedBy: .mac)
    let afterOpenDeparture = Listing(id: UUID(), sourceID: show.sourceID, stableKey: "late", title: "Late", startsAt: date(10), rung: .model, capturedBy: .mac)
    let result = StayRecap.make(
      stay: stay, listings: [show, afterOpenDeparture],
      reactions: [Reaction(id: UUID(), listingID: show.id, kind: .went, updatedAt: date(9)),
        Reaction(id: UUID(), listingID: show.id, kind: .interested, updatedAt: date(1)),
        Reaction(id: UUID(), listingID: afterOpenDeparture.id, kind: .went, updatedAt: date(10))],
      tasteRecords: [], sources: [], visits: [], places: [], facets: [], labels: [], assignments: [], lists: [], entries: [], calendar: calendar
    )

    #expect(result.shows.map(\.listing?.id) == [show.id])
    #expect(result.gotAway.isEmpty)

    let onlyGotAway = StayRecap.make(
      stay: stay, listings: [show], reactions: [Reaction(id: UUID(), listingID: show.id, kind: .interested)],
      tasteRecords: [], sources: [], visits: [], places: [], facets: [], labels: [], assignments: [], lists: [], entries: [], calendar: calendar
    )
    #expect(onlyGotAway.gotAway.map(\.listing?.id) == [show.id])
    #expect(onlyGotAway.isEmpty)
  }
}
