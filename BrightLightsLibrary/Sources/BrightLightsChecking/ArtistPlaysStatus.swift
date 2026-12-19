import Foundation

public enum ArtistPlaysStatus: Equatable, Sendable {
  case matched(count: Int, generatedAt: Date)
  case missing
  case newerVersion
  case invalid

  public var message: String {
    switch self {
    case let .matched(count, generatedAt):
      var style = Date.FormatStyle().month(.abbreviated).day()
      style.locale = Locale(identifier: "en_US_POSIX")
      style.timeZone = TimeZone(identifier: "America/New_York")!
      return "Vinyl Fever: \(count) artists matched, from \(generatedAt.formatted(style))"
    case .missing: return "Vinyl Fever: no artist file"
    case .newerVersion: return "Vinyl Fever: artist file is a newer version"
    case .invalid: return "Vinyl Fever: artist file can't be read"
    }
  }
}
