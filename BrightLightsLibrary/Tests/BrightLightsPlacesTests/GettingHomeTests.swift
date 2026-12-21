import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import Testing

struct GettingHomeTests {
  @Test func departureAndText() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let day = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 20))!
    var listing = Listing(id: UUID(), sourceID: UUID(), stableKey: "test", title: "Test", startsAt: day,
      rung: .adapter, capturedBy: .browser)
    #expect(GettingHome.departure(for: listing) == calendar.date(byAdding: .hour, value: 2, to: day))
    listing.closesAt = day.addingTimeInterval(3600)
    #expect(GettingHome.departure(for: listing) == nil)
    listing.closesAt = nil
    listing.startsAt = calendar.date(bySettingHour: 14, minute: 0, second: 0, of: day)!
    #expect(GettingHome.departure(for: listing) == nil)
    #expect(GettingHome.rowText(walk: 20, transit: 22) == "20 min walk home")
    #expect(GettingHome.rowText(walk: 21, transit: 22) == "22 min home by transit")
    #expect(GettingHome.rowText(walk: 45, transit: nil) == nil)
    #expect(GettingHome.detailText(walk: 14, transit: 22) == "Walk 14 min · Transit 22 min")
    #expect(GettingHome.detailText(walk: nil, transit: 22) == "Transit 22 min")
    #expect(GettingHome.detailText(walk: 14, transit: nil) == "Walk 14 min")
    #expect(GettingHome.detailText(walk: nil, transit: nil) == nil)
  }
}

private actor Counter {
  var calls = 0
  func next() -> Int { calls += 1; return calls }
}

private actor RequestTracker {
  var active = 0
  var maxActive = 0
  var calls = 0

  func begin() {
    active += 1
    calls += 1
    maxActive = max(maxActive, active)
  }

  func end() { active -= 1 }
}

private actor RequestGate {
  var continuation: CheckedContinuation<Void, Never>?
  func wait(signal: AsyncStream<Void>.Continuation) async {
    await withCheckedContinuation { continuation in
      self.continuation = continuation
      signal.yield(())
    }
  }
  func release() { continuation?.resume(); continuation = nil }
}

struct TravelTimesTests {
  @Test func sharesInFlightRequest() async {
    let gate = RequestGate()
    let counter = Counter()
    let (started, signal) = AsyncStream<Void>.makeStream()
    let cache = TravelTimes(client: TravelTimeClient { _, _, _, _ in
      let call = await counter.next()
      if call == 1 {
        await gate.wait(signal: signal)
      }
      return 14
    })
    let from = Coordinate(latitude: 40.7, longitude: -73.9)
    let to = Coordinate(latitude: 40.8, longitude: -74.0)
    let first = Task { await cache.minutes(from: from, to: to, mode: .walking, departingAt: nil) }
    var iterator = started.makeAsyncIterator()
    _ = await iterator.next()
    let second = Task { await cache.minutes(from: from, to: to, mode: .walking, departingAt: nil) }
    for _ in 0..<100 { await Task.yield() }
    await gate.release()
    #expect(await first.value == 14)
    #expect(await second.value == 14)
    #expect(await counter.calls == 1)
  }

  @Test func differentKeysNeverOverlap() async {
    let tracker = RequestTracker()
    let cache = TravelTimes(client: TravelTimeClient { _, _, _, _ in
      await tracker.begin()
      for _ in 0..<100 { await Task.yield() }
      await tracker.end()
      return 14
    })
    let from = Coordinate(latitude: 40.7, longitude: -73.9)
    let to = Coordinate(latitude: 40.8, longitude: -74.0)
    async let walking = cache.minutes(from: from, to: to, mode: .walking, departingAt: nil)
    async let transit = cache.minutes(from: from, to: to, mode: .transit, departingAt: nil)
    let results = await (walking, transit)
    #expect(results.0 == 14 && results.1 == 14)
    #expect(await tracker.calls == 2)
    #expect(await tracker.maxActive == 1)
  }

  @Test func cachesAndRetriesNil() async {
    let counter = Counter()
    let cache = TravelTimes(client: TravelTimeClient { _, _, mode, _ in
      let call = await counter.next()
      return mode == .transit && call == 3 ? nil : 14
    })
    let from = Coordinate(latitude: 40.7, longitude: -73.9)
    let to = Coordinate(latitude: 40.8, longitude: -74.0)
    let time = Date(timeIntervalSince1970: 3600 * 100)
    async let first = cache.minutes(from: from, to: to, mode: .walking, departingAt: time)
    async let second = cache.minutes(from: from, to: to, mode: .walking, departingAt: time)
    let values = await (first, second)
    #expect(values.0 == 14 && values.1 == 14)
    #expect(await counter.calls == 1)
    #expect(await cache.minutes(from: from, to: to, mode: .walking, departingAt: time.addingTimeInterval(3599)) == 14)
    #expect(await counter.calls == 1)
    #expect(await cache.minutes(from: from, to: to, mode: .walking, departingAt: time.addingTimeInterval(3600)) == 14)
    #expect(await counter.calls == 2)
    #expect(await cache.minutes(from: from, to: to, mode: .transit, departingAt: time) == nil)
    #expect(await cache.minutes(from: from, to: to, mode: .transit, departingAt: time) == 14)
    #expect(await counter.calls == 4)
  }
}
