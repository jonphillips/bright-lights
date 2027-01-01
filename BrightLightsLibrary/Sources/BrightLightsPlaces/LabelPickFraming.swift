import Foundation

/// Remembers which label pick the map has been framed for, so a pick frames once and a later load of the
/// same pick (a place given that label) never moves the map. A pick that was turned off and on again is new.
public struct LabelPickFraming: Equatable, Sendable {
  private var framedPick: Set<UUID>?

  public init() {}

  /// Whether this load is the first for `pick`, and so should frame the map. An empty pick never frames.
  public mutating func loaded(for pick: Set<UUID>) -> Bool {
    guard !pick.isEmpty, framedPick != pick else { return false }
    framedPick = pick
    return true
  }

  /// The labels were cleared: the next pick frames, even if it's the same one.
  public mutating func reset() { framedPick = nil }
}
