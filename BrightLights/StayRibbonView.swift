import BrightLightsSchema
import Dependencies
import SwiftUI

struct StayRibbonView: View {
  let stays: [Stay]
  var onOpen: (() -> Void)? = nil

  @Dependency(\.date.now) private var now

  var body: some View {
    if let onOpen {
      Button(action: onOpen) { label }
        .buttonStyle(.plain)
    } else {
      label
    }
  }

  private var label: some View {
    let ribbon = StayWindows.ribbon(stays: stays, now: now, calendar: .current)
    return Group {
      if let current = ribbon.current {
        let next = ribbon.upcoming.map { StayWindows.title($0, calendar: .current) }.joined(separator: " · ")
        Text("\(Text("Here now").foregroundStyle(Color.accentColor)) · \(StayWindows.title(current, calendar: .current))\(next.isEmpty ? "" : " · Next · " + next)")
      } else if !ribbon.upcoming.isEmpty {
        Text("\(Text("Next").foregroundStyle(Color.accentColor)) · \(ribbon.upcoming.map { StayWindows.title($0, calendar: .current) }.joined(separator: " · "))")
      } else if onOpen != nil {
        HStack {
          Text("No stay planned").foregroundStyle(.secondary)
          Text("Add a stay").foregroundStyle(Color.accentColor)
        }
      } else {
        Text("No stay planned").foregroundStyle(.secondary)
      }
    }
    .font(.subheadline)
    .lineLimit(2)
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(.rect)
  }
}
