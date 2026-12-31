import SwiftUI

/// ADR-0026's values. Views name these, never a hex.
enum Theme {
  /// A lit day's fill, on a list's background.
  static let lit = Color(.lit)
  /// Text on `lit`.
  static let onLit = Color(.onLit)
  /// The booked glyph. Text is never drawn in it.
  static let bulb = Color(.bulb)
  /// Map pins, with white text on it in both appearances.
  static let night = Color(.night)

  /// The trip's card, a night sky that looks the same in both appearances.
  enum Card {
    static let skyTop = fixed(0x00123D)
    static let skyBottom = fixed(0x0A3380)
    static let glow = fixed(0xFF8C33)
    static let litTop = fixed(0xFFDE99)
    static let litBottom = fixed(0xFFB854)
    static let litText = fixed(0x331C00)
    static let unlitFill = Color.white.opacity(0.12)

    private static func fixed(_ hex: UInt32) -> Color {
      Color(.sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255,
        blue: Double(hex & 0xff) / 255, opacity: 1)
    }
  }
}

/// A warning is words and a symbol (ADR-0026 D4).
struct StatusNote: View {
  enum Tone {
    /// A note to read: No longer listed, Due.
    case quiet
    /// One that asks for something: Choose a match.
    case asks
  }

  let tone: Tone
  let text: String
  let symbol: String

  /// A flag keeps `flag.fill`; everything else is `exclamationmark.circle`.
  init(_ tone: Tone, _ text: String, symbol: String = "exclamationmark.circle") {
    self.tone = tone
    self.text = text
    self.symbol = symbol
  }

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 4) {
      Image(systemName: symbol).accessibilityHidden(true)
      Text(text)
    }
    .foregroundStyle(tone == .quiet ? HierarchicalShapeStyle.secondary : .primary)
  }
}
