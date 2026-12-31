import Foundation

/// The words a trip row and its day headers are written in. Days and times are New York's.
public enum TripText {
  /// "7 PM", "12:30 PM".
  public static func time(_ date: Date) -> String {
    formatted(date, "h:mm a").replacingOccurrences(of: ":00", with: "")
  }

  /// "Monday 12", or "Today · Monday 12". The month is named only on the stay's first day and on the 1st.
  public static func dayHeading(_ day: Date, isFirst: Bool, isToday: Bool) -> String {
    let namesMonth = isFirst || BookingOpening.newYorkCalendar.component(.day, from: day) == 1
    let heading = formatted(day, namesMonth ? "EEEE, MMM d" : "EEEE d")
    return isToday ? "Today · \(heading)" : heading
  }

  /// A location's first line, without the address that follows it. A location written on one line is cut
  /// at its first comma.
  public static func firstLine(_ location: String?) -> String? {
    let lines = (location ?? "").split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    guard let first = lines.first else { return nil }
    if lines.count > 1 { return first }
    let venue = first.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) }
    return venue?.isEmpty == false ? venue : nil
  }

  public struct SoldOutTitle: Equatable, Sendable {
    public let title: String
    public let isSoldOut: Bool

    public init(title: String, isSoldOut: Bool) {
      self.title = title
      self.isSoldOut = isSoldOut
    }
  }

  /// Takes a source's "SOLD OUT - " off the front of a title. A title that only has the words in it is left alone.
  public static func soldOut(_ title: String) -> SoldOutTitle {
    let marker = #"^\s*\*?\s*sold[\s-]?out\s*\*?\s*[-–—:|]\s*"#
    guard let range = title.range(of: marker, options: [.regularExpression, .caseInsensitive]),
      range.upperBound < title.endIndex
    else { return SoldOutTitle(title: title, isSoldOut: false) }
    return SoldOutTitle(title: String(title[range.upperBound...]), isSoldOut: true)
  }

  private static func formatted(_ date: Date, _ pattern: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = BookingOpening.newYorkCalendar
    formatter.timeZone = BookingOpening.newYorkCalendar.timeZone
    formatter.dateFormat = pattern
    return formatter.string(from: date)
  }
}
