import SwiftUI

extension Color {
  init?(hexRGB: String?) {
    guard let hexRGB, hexRGB.count == 7, hexRGB.first == "#",
      let value = UInt32(hexRGB.dropFirst(), radix: 16) else { return nil }
    self.init(
      .sRGB,
      red: Double((value >> 16) & 0xff) / 255,
      green: Double((value >> 8) & 0xff) / 255,
      blue: Double(value & 0xff) / 255,
      opacity: 1
    )
  }
}
