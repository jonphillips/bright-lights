import SwiftUI

enum DayPalette {
  static let colors: [Color] = [.red, .blue, .orange, .purple, .green, .cyan, .brown, .pink, .indigo, .yellow]
  static func color(forDay day: Int) -> Color {
    colors[(max(1, day) - 1) % colors.count]
  }
}
