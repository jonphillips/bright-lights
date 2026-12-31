/// How All Visits lays out a stay's days: one row when each day gets a readable column, else a wrapping grid.
public enum StayDayGrid {
  /// The narrowest column that still holds the whole stay on one row.
  public static let minimumColumn = 96.0
  /// The narrowest column once the days wrap.
  public static let wrappedColumn = 112.0
  public static let spacing = 6.0

  public static func columns(width: Double, days: Int) -> Int {
    guard days > 0 else { return 1 }
    if (width - spacing * Double(days - 1)) / Double(days) >= minimumColumn { return days }
    return max(1, min(days, Int((width + spacing) / (wrappedColumn + spacing))))
  }
}
