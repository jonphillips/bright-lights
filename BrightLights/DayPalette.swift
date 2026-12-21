import SwiftUI

enum DayPalette {
  static let colors: [Color] = [.red, .blue, .orange, .purple, .green, .cyan, .brown, .pink, .indigo, .yellow]
  static func color(forDay day: Int) -> Color {
    colors[(max(1, day) - 1) % colors.count]
  }
  static func foreground(forDay day: Int) -> Color {
    switch (max(1, day) - 1) % colors.count {
    case 2, 4, 5, 9: .black
    default: .white
    }
  }
}
