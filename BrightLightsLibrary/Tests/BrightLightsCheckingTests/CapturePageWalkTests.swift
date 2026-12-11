import BrightLightsChecking
import Testing

@Suite
struct CapturePageWalkTests {
  @Test func stopsAfterTwoUnchangedSamples() {
    #expect(!CapturePageWalk.shouldStop(heights: [100, 200, 200], scrolls: 3))
    #expect(CapturePageWalk.shouldStop(heights: [100, 200, 200, 200], scrolls: 4))
  }

  @Test func stopsAtScrollLimitWhenPageKeepsGrowing() {
    let heights = Array(0..<CapturePageWalk.maximumScrolls).map { $0 * 100 }
    #expect(CapturePageWalk.shouldStop(heights: heights, scrolls: CapturePageWalk.maximumScrolls))
  }

  @Test func unchangedPageSettlesAfterTwoScrollsAndThreeSamples() {
    #expect(!CapturePageWalk.shouldStop(heights: [100, 100], scrolls: 1))
    #expect(CapturePageWalk.shouldStop(heights: [100, 100, 100], scrolls: 2))
  }
}
