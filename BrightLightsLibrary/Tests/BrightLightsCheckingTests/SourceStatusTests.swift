@testable import BrightLightsChecking
import BrightLightsSchema
import Foundation
import Testing

struct SourceStatusTests {
  private let now = Date(timeIntervalSince1970: 1_900_000_000)

  @Test func manualSourcesFollowTheRoundsCadence() {
    let never = source(mode: .manual)
    #expect(SourceStatus(source: never, stays: [], now: now) == .due(lastCapturedAt: nil))
    let checked = now.addingTimeInterval(-SourceCadence.weeklyInterval)
    let current = source(mode: .manual, checked: checked)
    #expect(SourceStatus(source: current, stays: [], now: now)
      == .upToDate(lastCapturedAt: checked, nextDueAt: now))
    #expect(SourceStatus(source: current, stays: [], now: now.addingTimeInterval(1)) == .due(lastCapturedAt: checked))
    #expect(SourceStatus(source: never, stays: [], now: now)
      .statusLine(source: never, stays: [], now: now) == .init(text: "Due · never captured", tone: .warning))
  }

  @Test func automatedStatusUsesFailureStalenessRetryAndEmptyPrecedence() {
    var item = source(checked: now.addingTimeInterval(-41 * 3_600), cadence: "nightly")
    item.consecutiveFailures = 3
    item.lastCheckNote = "The full failure note"
    #expect(SourceStatus(source: item, stays: [], now: now) == .failing(failures: 3, note: item.lastCheckNote))
    #expect(SourceStatus(source: item, stays: [], now: now).statusLine(source: item, stays: [], now: now)
      == .init(text: "The mini can't read this · failed 3 times\nThe full failure note", tone: .warning))
    item.consecutiveFailures = 1
    #expect(SourceStatus(source: item, stays: [], now: now) == .behind(lastReadAt: item.lastCheckedAt))
    item.lastCheckedAt = now.addingTimeInterval(-39 * 3_600)
    #expect(SourceStatus(source: item, stays: [], now: now) == .retrying(failures: 1, note: item.lastCheckNote))
    item.consecutiveFailures = 0
    item.lastCheckOutcome = .succeeded
    item.lastListingCount = 0
    #expect(SourceStatus(source: item, stays: [], now: now) == .empty(lastReadAt: item.lastCheckedAt!))
    #expect(SourceStatus(source: item, stays: [], now: now)
      .statusLine(source: item, stays: [], now: now).tone == .warning)
    item.lastListingCount = 4
    #expect(SourceStatus(source: item, stays: [], now: now) == .reading(lastReadAt: item.lastCheckedAt!))
    #expect(SourceStatus(source: item, stays: [], now: now)
      .statusLine(source: item, stays: [], now: now) == .init(text: "✓ The mini reads this · nightly", tone: .normal))
    item.lastCheckedAt = nil
    #expect(SourceStatus(source: item, stays: [], now: now) == .behind(lastReadAt: nil))
    #expect(SourceStatus(source: item, stays: [], now: now)
      .statusLine(source: item, stays: [], now: now) == .init(text: "Not read yet", tone: .warning))
  }

  @Test func behindThresholdUsesEffectiveCadenceDuringStays() {
    var weekly = source(checked: now.addingTimeInterval(-(13 * 24 + 16) * 3_600 + 1))
    #expect(SourceStatus(source: weekly, stays: [], now: now) == .reading(lastReadAt: weekly.lastCheckedAt!))
    weekly.lastCheckedAt = now.addingTimeInterval(-(13 * 24 + 16) * 3_600 - 1)
    #expect(SourceStatus(source: weekly, stays: [], now: now) == .behind(lastReadAt: weekly.lastCheckedAt))
    weekly.lastCheckedAt = now.addingTimeInterval(-41 * 3_600)
    let stay = Stay(id: UUID(), householdID: weekly.householdID, arrivesOn: now, departure: .open)
    #expect(SourceStatus(source: weekly, stays: [stay], now: now) == .behind(lastReadAt: weekly.lastCheckedAt))
    #expect(SourceStatus(source: weekly, stays: [], now: now)
      .statusLine(source: weekly, stays: [], now: now) == .init(text: "✓ The mini reads this · weekly", tone: .normal))
  }

  @Test func statusLinesDescribeDatesAndRetryingAndEmptyStates() {
    let recent = now.addingTimeInterval(-3 * 3_600)
    let item = source(checked: recent, cadence: "nightly")
    #expect(SourceStatus.due(lastCapturedAt: recent).statusLine(source: item, stays: [], now: now)
      == .init(text: "Due · last captured 3 hours ago", tone: .warning))
    #expect(SourceStatus.behind(lastReadAt: recent).statusLine(source: item, stays: [], now: now)
      == .init(text: "Not read in 3 hours · it checks nightly", tone: .warning))
    #expect(SourceStatus.retrying(failures: 2, note: "bad page").statusLine(source: item, stays: [], now: now)
      == .init(text: "Last read failed · trying again", tone: .normal))
    #expect(SourceStatus.empty(lastReadAt: recent).statusLine(source: item, stays: [], now: now)
      == .init(text: "Read 3 hours ago, but no shows were on the page", tone: .warning))
    // `now` is Sun Mar 17 2030, 1:46 PM in New York: within a week the weekday, else the date.
    #expect(SourceStatus.upToDate(lastCapturedAt: recent, nextDueAt: now.addingTimeInterval(3 * 86_400))
      .statusLine(source: item, stays: [], now: now) == .init(text: "Up to date · next due Wed", tone: .normal))
    #expect(SourceStatus.upToDate(lastCapturedAt: recent, nextDueAt: now.addingTimeInterval(8 * 86_400))
      .statusLine(source: item, stays: [], now: now) == .init(text: "Up to date · next due Mar 25", tone: .normal))
  }

  @Test func roundsIncludeAutomatedSourcesWithoutChangingNextOrBadge() {
    let due = source(mode: .manual)
    let current = source(mode: .manual, checked: now)
    let reading = source(checked: now, count: 2)
    let empty = source(checked: now.addingTimeInterval(-60), count: 0)
    let behind = source()
    var retrying = source(checked: now.addingTimeInterval(-120))
    retrying.consecutiveFailures = 1
    var failing = source(checked: now.addingTimeInterval(60))
    failing.consecutiveFailures = 3
    var retired = source(checked: now.addingTimeInterval(120))
    retired.retiredAt = now
    let projection = RoundsProjection(sources: [due, current, reading, empty, behind, retrying, failing, retired],
      stays: [], now: now)
    #expect(Set(projection.miniReads.map(\.id)) == Set([reading.id, empty.id, behind.id, retrying.id]))
    #expect(projection.lastMiniRead == failing.lastCheckedAt)
    #expect(projection.badgeCount == 2)
    #expect(projection.next(after: due.id, opened: [due.id])?.id == failing.id)
    #expect(projection.miniHeader(now: now)
      == .init(text: "The mini reads these · 4 · last read 1:47 PM", tone: .normal))
    let stale = RoundsProjection(sources: [source(checked: now.addingTimeInterval(-48 * 3_600 - 1))], stays: [], now: now)
    #expect(stale.miniHeader(now: now)
      == .init(text: "Nothing read since Fri 1:46 PM. Is the mini running?", tone: .warning))
    #expect(RoundsProjection(sources: [behind], stays: [], now: now).miniHeader(now: now)
      == .init(text: "The mini hasn't read anything yet", tone: .warning))
  }

  private func source(
    mode: SourceMode = .automated, checked: Date? = nil, cadence: String = "weekly", count: Int? = nil
  ) -> Source {
    Source(id: UUID(), householdID: UUID(), registryID: "invented", name: "Invented Hall",
      type: "venue", priority: "core", area: "NYC", mode: mode, method: "fixture",
      listingURL: "https://hall.example", registeredHosts: "[]", cadence: cadence,
      lastCheckedAt: checked, lastCheckOutcome: checked == nil ? .never : .succeeded,
      lastListingCount: count, createdAt: now)
  }
}
