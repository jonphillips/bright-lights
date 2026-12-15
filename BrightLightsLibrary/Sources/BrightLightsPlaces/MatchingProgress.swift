public enum MatchingProgress {
  /// The existing Maps pacing is 1.5 seconds per search; the estimate assumes one search remains per place.
  private static let secondsPerSearch = 1.5

  public static func text(done: Int, total: Int, toCheck: Int) -> String {
    guard done < total else {
      return toCheck == 0 ? "Matched \(done) of \(total)" : "Matched \(done) of \(total) · \(toCheck) to check"
    }
    let seconds = Double(total - done) * secondsPerSearch
    let minutes = Int((seconds / 60).rounded(.up))
    let remaining = seconds < 60 ? "under a minute" : "about \(minutes) min left"
    return "Matching \(done) of \(total) · \(remaining)"
  }

  public static func short(done: Int, total: Int, toCheck: Int) -> String {
    if done < total { return "Matching \(done) of \(total)" }
    return toCheck == 0 ? "All matched" : "\(toCheck) to check"
  }
}
