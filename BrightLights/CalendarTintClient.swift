import Dependencies
import EventKit
import Foundation
import CoreGraphics
import SwiftUI

struct CalendarTintClient: Sendable {
  var colorHex: @Sendable (String) -> String?
}

private final class CalendarTintEventStore: @unchecked Sendable {
  let store = EKEventStore()
}

extension CalendarTintClient: DependencyKey {
  static var liveValue: CalendarTintClient {
    #if os(iOS)
      let box = CalendarTintEventStore()
      return CalendarTintClient(colorHex: { identifier in
        guard let color = box.store.calendar(withIdentifier: identifier)?.cgColor,
          let converted = color.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil),
          let components = converted.components, components.count >= 3 else { return nil }
        return String(format: "#%02X%02X%02X", Int(components[0] * 255), Int(components[1] * 255), Int(components[2] * 255))
      })
    #else
      testValue
    #endif
  }

  static let testValue = CalendarTintClient(colorHex: { _ in nil })
}

extension DependencyValues {
  var calendarTintClient: CalendarTintClient {
    get { self[CalendarTintClient.self] }
    set { self[CalendarTintClient.self] = newValue }
  }
}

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
