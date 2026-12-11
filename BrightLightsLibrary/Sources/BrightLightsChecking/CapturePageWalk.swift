import Foundation

public enum CapturePageWalk {
  /// The walk reads `document.body.scrollHeight` once before the first scroll and once after each scroll, so
  /// `heights` holds `scrolls + 1` samples. It stops when the height is unchanged twice in a row (the last three
  /// samples match), or after twelve scrolls, which bounds a stalled or unusually long page.
  public static let maximumScrolls = 12
  public static let unchangedSamplesToStop = 2

  public static func shouldStop(heights: [Int], scrolls: Int) -> Bool {
    if scrolls >= maximumScrolls { return true }
    guard heights.count > unchangedSamplesToStop else { return false }
    let recent = heights.suffix(unchangedSamplesToStop + 1)
    return Set(recent).count == 1
  }
}
