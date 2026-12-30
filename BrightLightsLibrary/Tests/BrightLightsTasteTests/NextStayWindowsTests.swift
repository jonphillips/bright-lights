import BrightLightsSchema
import BrightLightsTaste
import Foundation
import Testing

@Suite
struct NextStayWindowsTests {
  @Test func oneNightEventSelectsItsWeekAndExplainsWhy() {
    let source = source(cadence: "weekly")
    let talk = listing(source: source, title: "Invented talk", date: date(2027, 2, 11))
    let reaction = Reaction(id: UUID(), listingID: talk.id, kind: .kept, updatedAt: date(2026, 12, 1))
    let result = make(listings: [talk], sources: [source], reactions: [reaction])

    #expect(result.candidates.first?.items.map(\.id) == [talk.id])
    #expect(result.candidates.first?.items.first?.reason == "Invented talk, Feb 11 · only then")
    #expect(result.candidates.first?.summary == "1 we'd want")
    #expect(result.standsOut)
  }

  @Test func blockedCommitmentRemovesItsCandidateAndReportsOneDistinctWeek() {
    let source = source(cadence: "weekly")
    let blocked = listing(source: source, title: "Busy-week show", date: date(2027, 2, 11))
    let nextBest = listing(source: source, title: "Next-week show", date: date(2027, 3, 11))
    let reactions = [blocked, nextBest].map {
      Reaction(id: UUID(), listingID: $0.id, kind: .kept, updatedAt: date(2026, 12, 1))
    }
    let result = NextStayWindows.make(
      listings: [blocked, nextBest], sources: [source], reactions: reactions, tasteRecords: [], places: [], stays: [],
      blockedDays: [date(2027, 2, 11): "Dentist"], today: date(2027, 1, 1), calendar: newYork
    )

    #expect(result.candidates.first?.items.map(\.id) == [nextBest.id])
    #expect(result.ruledOut.count == 1)
    #expect(result.ruledOut.first?.title == "Dentist")
  }

  @Test func bookedTicketOutweighsAWeekOfUnscreenedShows() {
    let source = source(cadence: "weekly")
    let booked = listing(source: source, title: "Booked", date: date(2027, 2, 10))
    let busyWeek = (0..<5).map { index in listing(source: source, title: "Unscreened \(index)", date: date(2027, 2, 20 + index)) }
    let reaction = Reaction(id: UUID(), listingID: booked.id, kind: .booked, updatedAt: date(2026, 12, 1))
    let result = make(listings: [booked] + busyWeek, sources: [source], reactions: [reaction])

    #expect(result.candidates.first?.items.map(\.id).contains(booked.id) == true)
    #expect(result.candidates.first?.score == 5)
  }

  @Test func nightlyUnscreenedListingsAreBackgroundButReactionsCount() {
    let source = source(cadence: "nightly")
    let plain = listing(source: source, title: "Nightly show", date: date(2027, 2, 10))
    let picked = listing(source: source, title: "Picked nightly show", date: date(2027, 2, 11))
    let unreactedRun = listing(source: source, title: "Unreacted run", date: date(2027, 2, 12), closesAt: date(2027, 2, 20))
    let reaction = Reaction(id: UUID(), listingID: picked.id, kind: .interested, updatedAt: date(2026, 12, 1))
    let result = make(listings: [plain, picked, unreactedRun], sources: [source], reactions: [reaction])

    #expect(result.candidates.flatMap(\.items).map(\.id).contains(picked.id))
    #expect(!result.candidates.flatMap(\.items).map(\.id).contains(plain.id))
    #expect(!result.candidates.flatMap(\.items).map(\.id).contains(unreactedRun.id))
  }

  @Test func passedAndClearedListingsDoNotCount() {
    let source = source(cadence: "weekly")
    let passed = listing(source: source, title: "Passed", date: date(2027, 2, 10))
    let cleared = listing(source: source, title: "Cleared", date: date(2027, 2, 11))
    let reactions = [
      Reaction(id: UUID(), listingID: passed.id, kind: .pass, updatedAt: date(2026, 12, 1)),
      Reaction(id: UUID(), listingID: cleared.id, kind: .cleared, updatedAt: date(2026, 12, 1))
    ]
    let result = make(listings: [passed, cleared], sources: [source], reactions: reactions)

    #expect(result.candidates.isEmpty)
    #expect(!result.standsOut)
  }

  @Test func enteredStayAndFourteenDayGapAreExcluded() {
    let source = source(cadence: "weekly")
    let calendar = newYork
    let stay = Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 2, 1), departure: .booked(date(2027, 2, 8)))
    let listing = listing(source: source, title: "After stay", date: date(2027, 2, 22))
    let result = NextStayWindows.make(
      listings: [listing], sources: [source], reactions: [Reaction(id: UUID(), listingID: listing.id, kind: .booked)],
      tasteRecords: [], places: [], stays: [stay], today: date(2027, 1, 1), calendar: calendar
    )

    #expect(result.candidates.first?.start == date(2027, 2, 22))
  }

  @Test func unscreenedListingNeedsThreeDecisionsOfEvidence() {
    let source = source(cadence: "weekly")
    let targets = (0..<4).map { _ in listing(source: source, title: "Learned show", date: date(2027, 2, 10)) }
    let records = (0..<3).map { index in
      TasteRecord(
        id: UUID(), householdID: UUID(), sourceRegistryID: source.registryID, sourceName: source.name,
        stableKey: "old-\(index)", title: "Learned show", performers: "[]", startsAt: date(2026, 10, index + 1),
        kind: index < 2 ? .kept : .cleared, firstDecidedAt: date(2026, 10, index + 1), updatedAt: date(2026, 10, index + 1)
      )
    }
    let result = make(listings: targets, sources: [source], tasteRecords: records)

    let included = Set(result.candidates.first?.items.map(\.id) ?? [])
    let expected = Set(targets.map(\.id))
    #expect(included == expected)
  }

  @Test func runOnlyCountsInItsLastChanceWindows() {
    let source = source(cadence: "weekly")
    let run = listing(source: source, title: "Invented run", date: date(2027, 1, 15), closesAt: date(2027, 2, 10))
    let reaction = Reaction(id: UUID(), listingID: run.id, kind: .interested, updatedAt: date(2026, 12, 1))
    let result = make(listings: [run], sources: [source], reactions: [reaction])

    #expect(result.candidates.first?.items.first?.reason == "Invented run, closes Feb 10")
  }

  @Test func seasonalPlaceUsesPriorityAndResolvedClosingDate() {
    let place = Place(
      id: UUID(), householdID: UUID(), name: "Invented winter garden", latitude: 0, longitude: 0,
      standing: .toTry(.high), when: .once(from: date(2027, 2, 1), to: date(2027, 2, 20))
    )
    let result = make(listings: [], sources: [], places: [place])

    let item = result.candidates.first?.items.first
    #expect(item?.id == place.id)
    #expect(item?.weight == 3)
    #expect(item?.reason == "Invented winter garden, until Feb 20")
  }

  @Test func returnsThreeNonOverlappingWeeksAndBreaksTiesEarlier() {
    let source = source(cadence: "weekly")
    let events = [date(2027, 2, 10), date(2027, 3, 10), date(2027, 4, 10)].map {
      listing(source: source, title: "Invented event", date: $0)
    }
    let reactions = events.map { Reaction(id: UUID(), listingID: $0.id, kind: .kept, updatedAt: date(2026, 12, 1)) }
    let result = make(listings: events, sources: [source], reactions: reactions)

    #expect(result.candidates.count == 3)
    #expect(result.candidates.map(\.start) == [date(2027, 2, 3), date(2027, 3, 3), date(2027, 4, 3)])
    #expect(zip(result.candidates, result.candidates.dropFirst()).allSatisfy { $0.end < $1.start })
  }

  @Test func offersAtMostThreeWeeksAndGivesEachItsReasons() {
    let source = source(cadence: "weekly")
    let events = [date(2027, 2, 10), date(2027, 3, 10), date(2027, 4, 10), date(2027, 4, 25)].map {
      listing(source: source, title: "Invented event", date: $0)
    }
    let reactions = events.map { Reaction(id: UUID(), listingID: $0.id, kind: .kept, updatedAt: date(2026, 12, 1)) }
    let result = make(listings: events, sources: [source], reactions: reactions)

    #expect(result.candidates.count == 3)
    #expect(result.candidates.allSatisfy { !$0.items.isEmpty && $0.items.allSatisfy { !$0.reason.isEmpty } })
  }

  @Test func stretchMentionsAnExtraDayAndTheItemItAdds() {
    let source = source(cadence: "weekly")
    let dates = [date(2027, 2, 10), date(2027, 2, 17), date(2027, 2, 18)]
    let events = dates.enumerated().map { index, day in listing(source: source, title: "Event \(index + 1)", date: day) }
    let reactions = events.map { Reaction(id: UUID(), listingID: $0.id, kind: .kept, updatedAt: date(2026, 12, 1)) }
    let result = make(listings: events, sources: [source], reactions: reactions)

    #expect(result.candidates.first?.items.map(\.id) == [events[0].id, events[1].id])
    #expect(result.candidates.first?.stretch == "Through the 18th adds Event 3")
  }

  @Test func medianStayLengthAndDefaultWeekLengthAreApplied() {
    let source = source(cadence: "weekly")
    let event = listing(source: source, title: "After stays", date: date(2027, 1, 24))
    let stays = [
      Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2026, 12, 1), departure: .booked(date(2026, 12, 6))),
      Stay(id: UUID(), householdID: UUID(), arrivesOn: date(2027, 1, 1), departure: .tentative(date(2027, 1, 10)))
    ]
    let reaction = Reaction(id: UUID(), listingID: event.id, kind: .booked, updatedAt: date(2026, 12, 1))
    let medianResult = NextStayWindows.make(
      listings: [event], sources: [source], reactions: [reaction], tasteRecords: [], places: [], stays: stays,
      today: date(2027, 1, 1), calendar: newYork
    )
    let defaultResult = make(listings: [event], sources: [source], reactions: [reaction])

    #expect(medianResult.candidates.first?.start == date(2027, 1, 24))
    #expect(medianResult.candidates.first?.end == date(2027, 1, 31))
    #expect(defaultResult.candidates.first?.end == defaultResult.candidates.first.flatMap {
      newYork.date(byAdding: .day, value: 7, to: $0.start)
    })
  }

  @Test func unscreenedListingAtTheSourceBaseRateDoesNotCount() {
    let source = source(cadence: "weekly")
    let learned = (0..<3).map { _ in listing(source: source, title: "Learned show", date: date(2027, 2, 10)) }
    let unknown = listing(source: source, title: "Unknown show", date: date(2027, 2, 11))
    let records = (0..<3).map { index in
      TasteRecord(
        id: UUID(), householdID: UUID(), sourceRegistryID: source.registryID, sourceName: source.name,
        stableKey: "old-\(index)", title: "Learned show", performers: "[]", startsAt: date(2026, 10, index + 1),
        kind: .kept, firstDecidedAt: date(2026, 10, index + 1), updatedAt: date(2026, 10, index + 1)
      )
    }
    let result = make(listings: learned + [unknown], sources: [source], tasteRecords: records)

    let titles = Set(result.candidates.flatMap(\.items).map(\.reason))
    #expect(titles == ["Learned show, Feb 10 · only then"])
  }

  @Test func reactedNightlyListingIsOnlyThen() {
    let source = source(cadence: "nightly")
    let picked = listing(source: source, title: "Picked nightly show", date: date(2027, 2, 11))
    let reaction = Reaction(id: UUID(), listingID: picked.id, kind: .interested, updatedAt: date(2026, 12, 1))
    let result = make(listings: [picked], sources: [source], reactions: [reaction])

    #expect(result.candidates.first?.items.first?.reason == "Picked nightly show, Feb 11 · only then")
  }

  @Test func runDoesNotCountInAWeekBeforeItsLastChance() {
    let source = source(cadence: "weekly")
    let run = listing(source: source, title: "Invented long run", date: date(2027, 1, 1), closesAt: date(2027, 5, 30))
    let reaction = Reaction(id: UUID(), listingID: run.id, kind: .interested, updatedAt: date(2026, 12, 1))
    let result = make(listings: [run], sources: [source], reactions: [reaction])

    // A window counts it only when it ends after May 2 (May 30 is within 28 days), so the earliest starts Apr 26.
    #expect(result.candidates.first?.start == date(2027, 4, 26))
    #expect(result.candidates.first?.summary == "1 we'd want · 1 closing")
  }

  @Test func seasonalPlacesWeighByPriorityAndSomedayCountsZero() {
    let season = PlaceWhen.once(from: date(2027, 2, 1), to: date(2027, 2, 20))
    let places = [(Priority.high, "High"), (.normal, "Normal"), (.someday, "Someday")].map { priority, name in
      Place(id: UUID(), householdID: UUID(), name: name, latitude: 0, longitude: 0, standing: .toTry(priority), when: season)
    }
    let result = make(listings: [], sources: [], places: places)

    #expect(result.candidates.first?.items.map(\.weight) == [3, 1])
    #expect(result.candidates.first?.summary == "2 closing")
  }

  @Test func stretchArrivingEarlierNamesOneAndCountsTheRest() {
    let source = source(cadence: "weekly")
    let anchors = (0..<2).map { _ in listing(source: source, title: "Anchor", date: date(2027, 2, 10)) }
    let early = ["Early 1", "Early 2"].map { listing(source: source, title: $0, date: date(2027, 2, 2)) }
    let reactions = anchors.map { Reaction(id: UUID(), listingID: $0.id, kind: .booked, updatedAt: date(2026, 12, 1)) } + [
      Reaction(id: UUID(), listingID: early[0].id, kind: .interested, updatedAt: date(2026, 12, 1)),
      Reaction(id: UUID(), listingID: early[1].id, kind: .kept, updatedAt: date(2026, 12, 1))
    ]
    let result = make(listings: anchors + early, sources: [source], reactions: reactions)

    #expect(result.candidates.first?.start == date(2027, 2, 3))
    #expect(result.candidates.first?.stretch == "Arriving the 2nd adds Early 1 and 1 more")
  }

  @Test func stretchDoesNotCreditARunThatIsOnAllWeek() {
    let source = source(cadence: "weekly")
    let anchors = [date(2027, 2, 3), date(2027, 2, 10)].map { listing(source: source, title: "Anchor", date: $0) }
    let run = listing(source: source, title: "Invented play", date: date(2027, 1, 1), closesAt: date(2027, 3, 10))
    let reactions = anchors.map { Reaction(id: UUID(), listingID: $0.id, kind: .booked, updatedAt: date(2026, 12, 1)) }
      + [Reaction(id: UUID(), listingID: run.id, kind: .interested, updatedAt: date(2026, 12, 1))]
    let result = make(listings: anchors + [run], sources: [source], reactions: reactions)

    // Feb 3–10's last chance is before Mar 10, so the play isn't counted; it's on all week, so the 11th doesn't add it.
    #expect(result.candidates.first?.start == date(2027, 2, 3))
    #expect(result.candidates.first?.items.map(\.id) == anchors.map(\.id))
    #expect(result.candidates.first?.stretch == nil)
  }

  @Test func aBookedRunWithANightCountsOnlyOnThatNight() {
    let source = source(cadence: "weekly")
    let run = listing(source: source, title: "Invented run", date: date(2027, 2, 1), closesAt: date(2027, 3, 20))
    let reaction = Reaction(id: UUID(), listingID: run.id, kind: .booked, updatedAt: date(2026, 12, 1),
      attendsAt: date(2027, 2, 11))
    let result = make(listings: [run], sources: [source], reactions: [reaction])

    #expect(!result.candidates.isEmpty)
    #expect(result.candidates.allSatisfy { $0.start <= date(2027, 2, 11) && $0.end >= date(2027, 2, 11) })
    #expect(result.candidates.first?.items.first?.reason == "Invented run, Feb 11 · only then")
    #expect(result.candidates.first?.items.first?.isClosing == false)
  }

  private func make(
    listings: [Listing], sources: [Source], reactions: [Reaction] = [], tasteRecords: [TasteRecord] = [], places: [Place] = []
  ) -> NextStayWindows {
    NextStayWindows.make(
      listings: listings, sources: sources, reactions: reactions, tasteRecords: tasteRecords,
      places: places, stays: [], today: date(2027, 1, 1), calendar: newYork
    )
  }

  private func source(cadence: String) -> Source {
    Source(
      id: UUID(), householdID: UUID(), registryID: "invented", name: "Invented venue", type: "venue",
      priority: "normal", area: "Brooklyn", mode: .automated, method: "test", listingURL: "https://example.invalid",
      registeredHosts: "[]", cadence: cadence
    )
  }

  private func listing(source: Source, title: String, date: Date, closesAt: Date? = nil) -> Listing {
    Listing(
      id: UUID(), sourceID: source.id, stableKey: UUID().uuidString, title: title, startsAt: date,
      closesAt: closesAt, rung: .model, capturedBy: .mac
    )
  }

  private var newYork: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
    newYork.date(from: DateComponents(year: year, month: month, day: day))!
  }
}
