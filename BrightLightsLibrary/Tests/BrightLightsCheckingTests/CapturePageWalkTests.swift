import BrightLightsChecking
import Testing

/// Each sequence starts with the height read before the first scroll, then one height per scroll.
@Suite
struct CapturePageWalkTests {
  @Test func growsThenHoldsTwiceStops() {
    #expect(!CapturePageWalk.shouldStop(heights: [100, 200, 300], scrolls: 2))
    #expect(!CapturePageWalk.shouldStop(heights: [100, 200, 300, 300], scrolls: 3))
    #expect(CapturePageWalk.shouldStop(heights: [100, 200, 300, 300, 300], scrolls: 4))
  }

  @Test func neverHoldingStopsAtTwelveScrolls() {
    let heights = Array(0...CapturePageWalk.maximumScrolls).map { $0 * 100 }
    #expect(!CapturePageWalk.shouldStop(heights: Array(heights.dropLast()), scrolls: CapturePageWalk.maximumScrolls - 1))
    #expect(CapturePageWalk.shouldStop(heights: heights, scrolls: CapturePageWalk.maximumScrolls))
  }

  @Test func holdingImmediatelyStopsAfterTwoReads() {
    #expect(!CapturePageWalk.shouldStop(heights: [100, 100], scrolls: 1))
    #expect(CapturePageWalk.shouldStop(heights: [100, 100, 100], scrolls: 2))
  }
}
