import Foundation

public enum CapturePageWalk {
  /// OMR returns 50 listings per batch; two unchanged post-scroll samples mean its
  /// lazy loader has settled. Twelve scrolls bounds a stalled or unusually long page.
  public static let maximumScrolls = 12
  public static let unchangedSamplesToStop = 2

  public static func shouldStop(heights: [Int], scrolls: Int) -> Bool {
    if scrolls >= maximumScrolls { return true }
    guard heights.count > unchangedSamplesToStop else { return false }
    let recent = heights.suffix(unchangedSamplesToStop + 1)
    return Set(recent).count == 1
  }
}
