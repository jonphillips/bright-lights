import SwiftUI

/// The date a Possible Bookings row leads with: when it opens, goes on sale or closes, in New York.
enum BookingTileDate: Equatable {
  case now
  case on(Date)
}

/// A row of Possible Bookings: a date tile, the name over one line of detail, and one control. Tapping the row
/// opens what it names; the control and the answers under the detail are their own buttons.
struct BookingRow<Answers: View, Control: View>: View {
  let tile: BookingTileDate
  let name: String
  let detail: String
  let open: () -> Void
  @ViewBuilder let answers: Answers
  @ViewBuilder let control: Control
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let stacks = dynamicTypeSize.isAccessibilitySize
    let layout = stacks
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
    layout {
      VStack(alignment: .leading, spacing: 8) {
        Button(action: open) { words(stacks: stacks) }
          .buttonStyle(.plain)
        answers
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      control
    }
    .padding(.vertical, 4)
  }

  private func words(stacks: Bool) -> some View {
    let layout = stacks
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
    return layout {
      // The tile grows with the text only up to the accessibility sizes.
      DateTile(date: tile).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
      VStack(alignment: .leading, spacing: 2) {
        Text(name).font(.headline)
        Text(detail).font(.subheadline).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle())
  }
}

private struct DateTile: View {
  let date: BookingTileDate
  @ScaledMetric(relativeTo: .body) private var side = 52.0

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    Group {
      switch date {
      case .now:
        Text("Now").font(.headline).foregroundStyle(.white)
          .frame(width: side, height: side)
          .background(Color.accentColor, in: shape)
          .accessibilityLabel("Now")
      case let .on(date):
        VStack(spacing: 0) {
          Text(date.formatted(style.month(.abbreviated))).textCase(.uppercase)
            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
          Text(date.formatted(style.day())).font(.title3.weight(.bold))
        }
        .frame(width: side, height: side)
        .background(.fill.quaternary, in: shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(date.formatted(style.month(.abbreviated).day()))
      }
    }
    .lineLimit(1)
    .minimumScaleFactor(0.8)
  }

  private var style: Date.FormatStyle {
    Date.FormatStyle(locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "America/New_York")!)
  }
}
