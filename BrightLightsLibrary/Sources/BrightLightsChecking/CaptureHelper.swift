import Foundation

struct CaptureHelperReport: Decodable, Sendable, Equatable {
  enum Stop: String, Decodable, Sendable {
    case done, noGrowth, limit, challenge, noControl
  }

  var stop: Stop
  var steps: Int
  var items: Int

  init?(json: String?) {
    guard let json, let report = try? JSONDecoder().decode(Self.self, from: Data(json.utf8)),
      report.steps >= 0, report.steps <= CaptureHelper.maximumSteps, report.items >= 0
    else { return nil }
    self = report
  }
}

enum CaptureHelper {
  // Eight loads cover Union Hall’s observed 78 cards.
  static let maximumSteps = 8

  static func script(named name: String, maxSteps: Int?) -> String? {
    guard name == "spacecraftScroll",
      let url = Bundle.module.url(forResource: name, withExtension: "js"),
      let script = try? String(contentsOf: url, encoding: .utf8)
    else { return nil }
    let steps = min(max(maxSteps ?? maximumSteps, 0), maximumSteps)
    return script.replacingOccurrences(of: "__MAX_STEPS__", with: String(steps))
  }
}
