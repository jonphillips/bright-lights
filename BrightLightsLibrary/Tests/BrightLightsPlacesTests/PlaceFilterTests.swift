import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import OpeningHoursKit
import Testing

@Suite struct PlaceFilterTests {
  private let householdID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

  @Test func tryingForTableFilterKeepsOnlyMarkedPlaces() {
    var marked = makePlace(name: "Marked", kind: .food)
    let other = makePlace(name: "Other", kind: .food)
    marked.triesForTableSince = Date(timeIntervalSince1970: 100)
    #expect(PlaceFilter(onlyTryingForTable: true).filtered([marked, other]).map(\.id) == [marked.id])
    #expect(PlaceFilter.ChipTitle.filters(includesNotForUs: true, hidesOutOfSeason: false, onlyTryingForTable: true) == "Filters 2")
  }

  @Test func missingMealsCountRespectsTryingFilter() {
    var marked = makePlace(name: "Marked", kind: .food)
    let other = makePlace(name: "Other", kind: .food)
    marked.triesForTableSince = Date(timeIntervalSince1970: 100)
    let filter = PlaceFilter(kind: .food, meal: .dinner, onlyTryingForTable: true)
    let sheet = PlaceCheckSheet(places: [marked, other], visits: [], filter: filter)
    #expect(sheet.placesMissingMeals.map(\.id) == [marked.id])
    #expect(sheet.missingMealsCount == 1)
  }

  @Test func eachKindFiltersPlacesAndAllKeepsEveryKind() {
    let places = PlaceKind.allCases.map { kind in
      makePlace(name: kind.rawValue, kind: kind)
    }

    for kind in PlaceFilter.Kind.allCases {
      let result = PlaceCheckSheet(
        places: places, visits: [], filter: PlaceFilter(kind: kind)
      ).filteredPlaces
      let expected = kind.placeKind.map { placeKind in
        Set(places.filter { $0.kind == placeKind }.map(\.id))
      } ?? Set(places.map(\.id))
      #expect(Set(result.map(\.id)) == expected)
    }
  }

  @Test func mealChoiceKeepsOnlyFoodPlacesMarkedWithThatMeal() {
    let lunchPlace = makePlace(name: "Lunch", kind: .food, meals: [.lunch])
    let dinnerPlace = makePlace(name: "Dinner", kind: .food, meals: [.dinner])
    let unmarkedFood = makePlace(name: "Unmarked", kind: .food)
    let drink = makePlace(name: "Drink", kind: .drink, meals: [.lunch])
    let projection = PlaceCheckSheet(
      places: [lunchPlace, dinnerPlace, unmarkedFood, drink], visits: [],
      filter: PlaceFilter(kind: .food, meal: .lunch)
    )

    #expect(projection.filteredPlaces.map(\.id) == [lunchPlace.id])
  }

  @Test func mealChoiceIsIgnoredUnderOtherKindsAndAll() {
    let food = makePlace(name: "Food", kind: .food)
    let drink = makePlace(name: "Drink", kind: .drink)
    let park = makePlace(name: "Park", kind: .park)
    let places = [food, drink, park]

    let drinks = PlaceCheckSheet(
      places: places, visits: [], filter: PlaceFilter(kind: .drink, meal: .lunch)
    )
    let all = PlaceCheckSheet(
      places: places, visits: [], filter: PlaceFilter(kind: .all, meal: .lunch)
    )

    #expect(drinks.filteredPlaces.map(\.id) == [drink.id])
    #expect(Set(all.filteredPlaces.map(\.id)) == Set(places.map(\.id)))
  }

  @Test func openDayKeepsOpenUnknownAndPlacesWithoutHoursAndRejectsClosed() {
    let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 7))!
    var monday = Array(repeating: DayHours.unknown, count: 7)
    monday[Weekday.monday.rawValue] = .closed
    let closed = makePlace(name: "Closed", hours: hours(monday))
    var openDays = Array(repeating: DayHours.unknown, count: 7)
    openDays[Weekday.monday.rawValue] = .open([])
    let open = makePlace(name: "Open", hours: hours(openDays))
    let unknown = makePlace(name: "Unknown")
    let filter = PlaceFilter(today: date, open: .today)

    #expect(filter.includes(closed) == false)
    #expect(filter.includes(open))
    #expect(filter.includes(unknown))
    #expect(filter.hasUnknownHours(for: unknown))
    #expect(filter.hasUnknownHours(for: open) == false)
    #expect(PlaceFilter.OpenDay(storedValue: "monday") == .weekday(.monday))
  }

  @Test func openDayExcludesClosedForGoodButKeepsTemporarilyClosed() {
    let now = Date(timeIntervalSince1970: 100)
    let source = PlaceSource(url: "https://invented.example/status", at: now)
    let facts: (PlaceBusinessStatus) -> PlaceFacts = { status in
      PlaceFacts(businessStatus: status, dossier: .init(sources: .init(businessStatus: source)))!
    }
    let closed = makePlace(name: "Closed for good", facts: facts(.closed))
    let temporarilyClosed = makePlace(name: "Temporarily closed", facts: facts(.temporarilyClosed))
    let filter = PlaceFilter(today: now, open: .today)

    #expect(!filter.includes(closed))
    #expect(filter.includes(temporarilyClosed))
  }

  @Test func openDayWithMealUsesServiceAndKeepsUnknownAnswers() {
    var days = Array(repeating: DayHours.unknown, count: 7)
    days[Weekday.monday.rawValue] = .open([ServicePeriod(meal: .lunch)])
    let lunchOnly = makePlace(name: "Lunch", meals: [.dinner], hours: hours(days))
    let dinner = makePlace(name: "Dinner", meals: [.dinner], hours: hours([
      .open([ServicePeriod(meal: .dinner)]), .unknown, .unknown, .unknown, .unknown, .unknown, .unknown
    ]))
    let unknown = makePlace(name: "Unspecified", meals: [.dinner])
    let filter = PlaceFilter(kind: .food, meal: .dinner, today: .distantPast, open: .weekday(.monday))

    #expect(filter.includes(lunchOnly) == false)
    #expect(filter.includes(dinner))
    #expect(filter.includes(unknown))
    #expect(filter.hasUnknownHours(for: unknown))
  }

  @Test func openDayKeepsAnUnknownDayOnAPlaceWithHours() {
    var days = Array(repeating: DayHours.closed, count: 7)
    days[Weekday.monday.rawValue] = .unknown
    let place = makePlace(name: "Silent Monday", meals: [.dinner], hours: hours(days))
    let anyMeal = PlaceFilter(today: .distantPast, open: .weekday(.monday))
    let dinner = PlaceFilter(kind: .food, meal: .dinner, today: .distantPast, open: .weekday(.monday))

    #expect(anyMeal.includes(place))
    #expect(anyMeal.hasUnknownHours(for: place))
    #expect(dinner.includes(place))
    #expect(dinner.hasUnknownHours(for: place))
    #expect(PlaceFilter(today: .distantPast, open: .weekday(.tuesday)).includes(place) == false)
  }

  @Test func openDayWithMealRejectsClosedAndKeepsOpenWithoutServiceDetail() {
    var closedDays = Array(repeating: DayHours.unknown, count: 7)
    closedDays[Weekday.monday.rawValue] = .closed
    let closed = makePlace(name: "Closed", meals: [.dinner], hours: hours(closedDays))
    var bareDays = Array(repeating: DayHours.unknown, count: 7)
    bareDays[Weekday.monday.rawValue] = .open([])
    let bare = makePlace(name: "Open, no detail", meals: [.dinner], hours: hours(bareDays))
    let filter = PlaceFilter(kind: .food, meal: .dinner, today: .distantPast, open: .weekday(.monday))

    #expect(filter.includes(closed) == false)
    #expect(filter.hasUnknownHours(for: closed) == false)
    #expect(filter.includes(bare))
    #expect(filter.hasUnknownHours(for: bare))
  }

  @Test func passesOpenDayIgnoresEveryOtherDimension() {
    var days = Array(repeating: DayHours.unknown, count: 7)
    days[Weekday.monday.rawValue] = .closed
    let notForUs = makePlace(name: "Not for us", standing: .notForUs)
    let closedNotForUs = makePlace(name: "Closed, not for us", standing: .notForUs, hours: hours(days))
    let anyDay = PlaceFilter(today: .distantPast)
    let monday = PlaceFilter(today: .distantPast, open: .weekday(.monday))

    #expect(anyDay.includes(notForUs) == false)
    #expect(anyDay.passesOpenDay(notForUs))
    #expect(monday.passesOpenDay(notForUs))
    #expect(monday.passesOpenDay(closedNotForUs) == false)
  }

  @Test func listMembershipFiltersCombineWithOtherFiltersAndAddsEveryBadge() {
    let listed = makePlace(name: "Listed", kind: .food, standing: .toTry(.normal), meals: [.dinner])
    let unlisted = makePlace(name: "Unlisted", kind: .food, standing: .toTry(.normal), meals: [.dinner])
    let older = PlaceList(id: UUID(), householdID: householdID, title: "The 100 Best", publisher: "The New York Times",
      pageURL: "https://example.com/older", importedAt: .now, createdAt: Date(timeIntervalSince1970: 1), updatedAt: .now)
    let newer = PlaceList(id: UUID(), householdID: householdID, title: "Other", publisher: "Eater",
      pageURL: "https://example.com/newer", importedAt: .now, createdAt: Date(timeIntervalSince1970: 2), updatedAt: .now)
    let entries = [
      PlaceListEntry(id: UUID(), listID: newer.id, placeID: listed.id, rank: 3, nameAsListed: listed.name,
        firstSeenOn: .now, createdAt: .now, updatedAt: .now),
      PlaceListEntry(id: UUID(), listID: older.id, placeID: listed.id, rank: 14, nameAsListed: listed.name,
        firstSeenOn: .now, createdAt: .now, updatedAt: .now)
    ]
    let memberships = PlaceListMembershipProjection.make(lists: [newer, older], entries: entries)

    #expect(Set(PlaceCheckSheet(places: [listed, unlisted], visits: [],
      filter: PlaceFilter(listChoice: .onAnyList, memberships: memberships)).filteredPlaces.map(\.id)) == [listed.id])
    #expect(Set(PlaceCheckSheet(places: [listed, unlisted], visits: [],
      filter: PlaceFilter(kind: .food, meal: .dinner, standing: .toTry, listChoice: .list(older.id),
        memberships: memberships)).filteredPlaces.map(\.id)) == [listed.id])
    #expect(PlaceCheckSheet(places: [listed, unlisted], visits: [],
      filter: PlaceFilter(listChoice: .list(newer.id), memberships: memberships))
      .groups.flatMap(\.rows).first?.listBadges == memberships[listed.id]?.map(\.badgeText))
    #expect(PlaceCheckSheet(places: [listed, unlisted], visits: [],
      filter: PlaceFilter(listChoice: .anyPlace, memberships: memberships)).filteredPlaces.count == 2)
    #expect(PlaceCheckSheet(places: [listed, unlisted], visits: [],
      filter: PlaceFilter(listChoice: .list(UUID()), memberships: memberships)).filteredPlaces.count == 2)
  }

  @Test func membershipKeepsCurrentEntriesInListOrderWithBadgeText() throws {
    let place = makePlace(name: "Listed")
    let unranked = PlaceList(id: UUID(), householdID: householdID, title: "Best Bagels", publisher: nil,
      pageURL: "https://example.com/bagels", importedAt: .now, createdAt: Date(timeIntervalSince1970: 3), updatedAt: .now)
    let times = PlaceList(id: UUID(), householdID: householdID, title: "The 100 Best", publisher: "The New York Times",
      pageURL: "https://example.com/times", importedAt: .now, createdAt: Date(timeIntervalSince1970: 1), updatedAt: .now)
    let left = PlaceList(id: UUID(), householdID: householdID, title: "The 38 Essential", publisher: "Eater",
      pageURL: "https://example.com/eater", importedAt: .now, createdAt: Date(timeIntervalSince1970: 2), updatedAt: .now)
    let entries = [
      PlaceListEntry(id: UUID(), listID: unranked.id, placeID: place.id, rank: nil, nameAsListed: place.name,
        firstSeenOn: .now, createdAt: .now, updatedAt: .now),
      PlaceListEntry(id: UUID(), listID: left.id, placeID: place.id, rank: 5, nameAsListed: place.name,
        firstSeenOn: .now, leftOn: .now, createdAt: .now, updatedAt: .now),
      PlaceListEntry(id: UUID(), listID: times.id, placeID: place.id, rank: 14, nameAsListed: place.name,
        firstSeenOn: .now, createdAt: .now, updatedAt: .now)
    ]

    let memberships = PlaceListMembershipProjection.make(lists: [unranked, left, times], entries: entries)

    #expect(memberships[place.id]?.map(\.badgeText) == ["NYT 100 · #14", "Best Bagels"])
    #expect(memberships[UUID()] == nil)
    let sheet = PlaceCheckSheet(places: [place, makePlace(name: "Unlisted", meals: [.dinner])], visits: [],
      filter: PlaceFilter(memberships: memberships))
    #expect(sheet.groups.flatMap(\.rows).first { $0.id == place.id }?.listBadges == ["NYT 100 · #14", "Best Bagels"])
    let unlistedRow = try #require(sheet.groups.flatMap(\.rows).first { $0.place.name == "Unlisted" })
    #expect(unlistedRow.listBadges.isEmpty)
  }

  @Test func duplicatePageMembershipsCollapseOntoTheOldestListAndPlace() {
    let place = makePlace(name: "Listed")
    let older = PlaceList(id: UUID(), householdID: householdID, title: "Original", publisher: "Example",
      pageURL: "https://example.com/guide", importedAt: .now, createdAt: Date(timeIntervalSince1970: 1), updatedAt: .now)
    let newer = PlaceList(id: UUID(), householdID: householdID, title: "Copy", publisher: "Example",
      pageURL: "https://EXAMPLE.com/guide/?utm_source=test", importedAt: .now,
      createdAt: Date(timeIntervalSince1970: 2), updatedAt: .now)
    let entries = [
      PlaceListEntry(id: UUID(), listID: older.id, placeID: place.id, rank: nil,
        nameAsListed: place.name, firstSeenOn: .now, createdAt: .now, updatedAt: .now),
      PlaceListEntry(id: UUID(), listID: newer.id, placeID: place.id, rank: 4,
        nameAsListed: place.name, ratingAsListed: "4 stars", firstSeenOn: .now, createdAt: .now, updatedAt: .now)
    ]

    let memberships = PlaceListMembershipProjection.make(lists: [newer, older], entries: entries)

    #expect(PlaceListSurvivors.uniqueLists([newer, older]).map(\.id) == [older.id])
    #expect(memberships[place.id]?.count == 1)
    #expect(memberships[place.id]?.first?.list.id == older.id)
    #expect(memberships[place.id]?.first?.badgeText == "Example · #4 · 4 stars")
  }

  @Test func membershipCarriesDishesOnlyForCrowdEntries() {
    let place = makePlace(name: "Listed")
    let crowd = PlaceList(id: UUID(), householdID: householdID, title: "Thread", publisher: "r/InventedFood",
      pageURL: "https://www.reddit.com/r/inventedfood/comments/abc", importedAt: .now, createdAt: Date(timeIntervalSince1970: 1),
      updatedAt: .now, coverage: .partial)
    let published = PlaceList(id: UUID(), householdID: householdID, title: "Guide", publisher: "Example",
      pageURL: "https://example.com/guide", importedAt: .now, createdAt: Date(timeIntervalSince1970: 2), updatedAt: .now)
    let entries = [
      PlaceListEntry(id: UUID(), listID: crowd.id, placeID: place.id, rank: nil, nameAsListed: place.name,
        detailsAsListed: "Invented dish 4+", firstSeenOn: .now, createdAt: .now, updatedAt: .now, mentions: 6),
      PlaceListEntry(id: UUID(), listID: published.id, placeID: place.id, rank: 2, nameAsListed: place.name,
        detailsAsListed: "Cuisine", firstSeenOn: .now, createdAt: .now, updatedAt: .now)
    ]

    let memberships = PlaceListMembershipProjection.make(lists: [crowd, published], entries: entries)

    #expect(memberships[place.id]?.map(\.dishes) == ["Invented dish 4+", nil])
  }

  @Test func membershipBadgeAndListRowTextCombineNameRankAndRating() {
    let list = PlaceList(id: UUID(), householdID: householdID, title: "NYT 100", pageURL: "https://example.com/list",
      importedAt: .now, createdAt: .now, updatedAt: .now)
    let cases: [(Int?, String?, String, String)] = [
      (14, "8.4", "NYT 100 · #14 · 8.4", "Lilia · 8.4"),
      (nil, "★★", "NYT 100 · ★★", "Lilia · ★★"),
      (14, nil, "NYT 100 · #14", "Lilia"),
      (nil, nil, "NYT 100", "Lilia")
    ]
    for (rank, rating, badge, rowText) in cases {
      #expect(PlaceListMembership(list: list, rank: rank, rating: rating).badgeText == badge)
      #expect(PlaceListRowText.nameAndRating(name: "Lilia", rating: rating) == rowText)
    }
  }

  @Test func listChoiceReadsAndWritesItsStoredValue() {
    let list = PlaceList(id: UUID(), householdID: householdID, title: "The 100 Best", publisher: "The New York Times",
      pageURL: "https://example.com/times", importedAt: .now, createdAt: .now, updatedAt: .now)

    #expect(PlaceFilter.ListChoice(storedValue: "", lists: [list]) == .anyPlace)
    #expect(PlaceFilter.ListChoice(storedValue: "any", lists: [list]) == .onAnyList)
    #expect(PlaceFilter.ListChoice(storedValue: list.id.uuidString, lists: [list]) == .list(list.id))
    #expect(PlaceFilter.ListChoice(storedValue: UUID().uuidString, lists: [list]) == .anyPlace)
    for choice in [PlaceFilter.ListChoice.anyPlace, .onAnyList, .list(list.id)] {
      #expect(PlaceFilter.ListChoice(storedValue: choice.storedValue, lists: [list]) == choice)
    }
  }

  @Test func labelFiltersOrWithinFacetAndAndAcrossFacetsAndLooseLabels() {
    let now = Date(timeIntervalSince1970: 1)
    let cuisine = PlaceFacet(id: UUID(), householdID: householdID, name: "Cuisine", position: 0, createdAt: now, updatedAt: now)
    let neighborhood = PlaceFacet(id: UUID(), householdID: householdID, name: "Neighborhood", position: 1, createdAt: now, updatedAt: now)
    let sichuan = PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Sichuan", createdAt: now, updatedAt: now)
    let noodles = PlaceLabel(id: UUID(), householdID: householdID, facetID: cuisine.id, name: "Noodles", createdAt: now, updatedAt: now)
    let williamsburg = PlaceLabel(id: UUID(), householdID: householdID, facetID: neighborhood.id, name: "Williamsburg", createdAt: now, updatedAt: now)
    let takeout = PlaceLabel(id: UUID(), householdID: householdID, name: "takeout", createdAt: now, updatedAt: now)
    let placeA = makePlace(name: "A")
    let placeB = makePlace(name: "B")
    let assignments = [
      PlaceLabelAssignment(id: UUID(), placeID: placeA.id, labelID: sichuan.id, createdAt: now),
      PlaceLabelAssignment(id: UUID(), placeID: placeA.id, labelID: williamsburg.id, createdAt: now),
      PlaceLabelAssignment(id: UUID(), placeID: placeA.id, labelID: takeout.id, createdAt: now),
      PlaceLabelAssignment(id: UUID(), placeID: placeB.id, labelID: noodles.id, createdAt: now),
      PlaceLabelAssignment(id: UUID(), placeID: placeB.id, labelID: takeout.id, createdAt: now)
    ]
    let vocabulary = PlaceVocabulary.make(householdID: householdID, facets: [cuisine, neighborhood],
      labels: [sichuan, noodles, williamsburg, takeout], assignments: assignments)
    let ids = Dictionary(grouping: assignments, by: \.placeID).mapValues { Set($0.map(\.labelID)) }
    func matches(_ selected: Set<UUID>, _ place: Place) -> Bool {
      PlaceFilter(selectedLabelIDs: selected, labelIDs: ids, vocabulary: vocabulary).includes(place)
    }

    #expect(matches([], placeA))
    #expect(matches([sichuan.id, noodles.id], placeA))
    #expect(matches([sichuan.id, williamsburg.id], placeA))
    #expect(!matches([sichuan.id, williamsburg.id], placeB))
    #expect(matches([takeout.id], placeB))
    #expect(matches([UUID()], placeB))

    let combined = PlaceCheckSheet(places: [placeA, placeB], visits: [], filter: PlaceFilter(
      kind: .food, standing: .toTry, selectedLabelIDs: [sichuan.id],
      labelIDs: ids, vocabulary: vocabulary))
    #expect(combined.filteredPlaces.map(\.id) == [placeA.id])
    let wrongStanding = PlaceCheckSheet(places: [placeA, placeB], visits: [], filter: PlaceFilter(
      kind: .food, standing: .tried, selectedLabelIDs: [sichuan.id],
      labelIDs: ids, vocabulary: vocabulary))
    #expect(wrongStanding.filteredPlaces.isEmpty)
  }

  @Test func standingChoicesFilterOrdinaryPlaces() {
    let toTry = makePlace(name: "To try", standing: .toTry(.high))
    let tried = makePlace(name: "Tried", standing: .tried(.ourPlace))
    let notForUs = makePlace(name: "Not for us", standing: .notForUs)
    let places = [toTry, tried, notForUs]

    let toTryProjection = PlaceCheckSheet(
      places: places, visits: [], filter: PlaceFilter(standing: .toTry)
    )
    let triedProjection = PlaceCheckSheet(
      places: places, visits: [], filter: PlaceFilter(standing: .tried)
    )
    let everythingProjection = PlaceCheckSheet(places: places, visits: [])

    #expect(toTryProjection.filteredPlaces.map(\.id) == [toTry.id])
    #expect(triedProjection.filteredPlaces.map(\.id) == [tried.id])
    #expect(Set(everythingProjection.filteredPlaces.map(\.id)) == Set([toTry.id, tried.id]))
  }

  @Test func notForUsCanBeAddedUnderEveryStandingChoice() {
    let ordinary = makePlace(name: "Ordinary", standing: .toTry(.normal))
    let notForUs = makePlace(name: "Not for us", standing: .notForUs)

    for standing in PlaceFilter.Standing.allCases {
      let hidden = PlaceCheckSheet(
        places: [ordinary, notForUs], visits: [], filter: PlaceFilter(standing: standing)
      )
      let shown = PlaceCheckSheet(
        places: [ordinary, notForUs], visits: [],
        filter: PlaceFilter(standing: standing, includesNotForUs: true)
      )
      #expect(!hidden.filteredPlaces.contains { $0.id == notForUs.id })
      #expect(shown.filteredPlaces.contains { $0.id == notForUs.id })
    }
  }

  @Test func missingMealsCountFollowsFoodAndStandingFilters() {
    let toTryMissing = makePlace(name: "To try missing", kind: .food, standing: .toTry(.normal))
    let toTrySet = makePlace(name: "To try set", kind: .food, standing: .toTry(.normal), meals: [.lunch])
    let triedMissing = makePlace(name: "Tried missing", kind: .food, standing: .tried(nil))
    let notForUsMissing = makePlace(name: "Not for us missing", kind: .food, standing: .notForUs)
    let drinkMissing = makePlace(name: "Drink missing", kind: .drink)
    let places = [toTryMissing, toTrySet, triedMissing, notForUsMissing, drinkMissing]

    func count(_ filter: PlaceFilter) -> Int {
      PlaceCheckSheet(places: places, visits: [], filter: filter).missingMealsCount
    }

    #expect(count(PlaceFilter(kind: .food, meal: .lunch, standing: .toTry)) == 1)
    #expect(count(PlaceFilter(kind: .food, meal: .dinner, standing: .tried)) == 1)
    #expect(count(PlaceFilter(kind: .food, meal: .lunch, standing: .everything)) == 2)
    #expect(count(PlaceFilter(kind: .food, meal: .lunch, standing: .everything, includesNotForUs: true)) == 3)
    #expect(count(PlaceFilter(kind: .drink, meal: .lunch)) == 0)
    #expect(count(PlaceFilter(kind: .all, meal: .lunch)) == 0)
    #expect(count(PlaceFilter(kind: .food, meal: .any)) == 0)
  }

  @Test func outOfSeasonToggleAndEndedOnceStandingRules() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let today = calendar.date(from: DateComponents(year: 2027, month: 3, day: 10))!
    let summer = makePlace(name: "Summer", standing: .toTry(.normal))
    var summerPlace = summer
    summerPlace.when = .yearly(from: MonthDay(month: 6, day: 1), to: MonthDay(month: 8, day: 31))
    let ended = makePlace(name: "Ended", standing: .toTry(.high))
    var endedPlace = ended
    endedPlace.when = .once(from: calendar.date(byAdding: .day, value: -5, to: today)!, to: calendar.date(byAdding: .day, value: -2, to: today)!)
    var winterPlace = makePlace(name: "Winter", standing: .toTry(.normal))
    winterPlace.when = .yearly(from: MonthDay(month: 11, day: 20), to: MonthDay(month: 3, day: 31))
    let alwaysPlace = makePlace(name: "Always", standing: .toTry(.normal))
    let places = [summerPlace, endedPlace, winterPlace, alwaysPlace]

    let ordinary = PlaceCheckSheet(places: places, visits: [], filter: PlaceFilter(today: today), today: today)
    let toTry = PlaceCheckSheet(places: places, visits: [], filter: PlaceFilter(standing: .toTry, today: today), today: today)
    let hidden = PlaceCheckSheet(
      places: places, visits: [], filter: PlaceFilter(hidesOutOfSeason: true, today: today), today: today
    )
    #expect(Set(ordinary.filteredPlaces.map(\.id)) == Set(places.map(\.id)))
    #expect(Set(toTry.filteredPlaces.map(\.id)) == [summerPlace.id, winterPlace.id, alwaysPlace.id])
    #expect(Set(hidden.filteredPlaces.map(\.id)) == [winterPlace.id, alwaysPlace.id])
    #expect(ordinary.groups.flatMap(\.rows).first(where: { $0.place.id == summerPlace.id })?.season
      == .outOfSeason(nextOn: calendar.date(from: DateComponents(year: 2027, month: 6, day: 1))!))
  }

  private func makePlace(
    name: String,
    kind: PlaceKind = .food,
    standing: PlaceStanding = .toTry(.normal),
    meals: Set<BrightLightsSchema.Meal> = [],
    hours: PlaceHours? = nil,
    facts: PlaceFacts = .empty
  ) -> Place {
    Place(
      id: UUID(), householdID: householdID, name: name,
      latitude: 40.7, longitude: -73.9, kind: kind, meals: Meals(meals), standing: standing,
      hours: hours, facts: facts
    )
  }

  private func hours(_ days: [DayHours]) -> PlaceHours {
    PlaceHours(hours: WeeklyHours(days: days), source: .hand, readAt: .distantPast)
  }
}
