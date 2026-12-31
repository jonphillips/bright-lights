import SwiftUI

/// The trip's card: a night sky with the stay's days as lit or unlit tiles. It's the one showpiece (ADR-0026 D5).
struct StayCard: View {
  struct Tile: Identifiable, Equatable {
    let date: Date
    let isLit: Bool
    let isToday: Bool
    var id: Date { date }
  }

  /// Nil above the iPhone's map, where the card is the tiles alone.
  var title: String?
  var line = ""
  /// Names the title and line for the screen that shows the next stay.
  var titleIdentifier: String?
  let tiles: [Tile]
  let selectedDay: Int?
  let select: (Int?) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if title != nil || selectedDay != nil {
        HStack(alignment: .top, spacing: 8) {
          if let title {
            VStack(alignment: .leading, spacing: 2) {
              Text(title).font(.largeTitle.bold())
              if !line.isEmpty { Text(line).font(.subheadline).opacity(0.8) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(titleIdentifier ?? "stay-card-title")
          }
          Spacer(minLength: 0)
          if selectedDay != nil {
            Button("All days") { select(nil) }
              .font(.subheadline.weight(.semibold))
              .buttonStyle(.plain)
              .padding(.top, 8)
          }
        }
      }
      days
    }
    .foregroundStyle(.white)
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background {
      ZStack {
        LinearGradient(colors: [Theme.Card.skyTop, Theme.Card.skyBottom], startPoint: .top, endPoint: .bottom)
        // Centered just outside the bottom leading corner.
        RadialGradient(colors: [Theme.Card.glow.opacity(0.75), Theme.Card.glow.opacity(0)],
          center: UnitPoint(x: -0.02, y: 1.05), startRadius: 0, endRadius: 210)
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
  }

  /// Equal widths; past eight days, or when a tile would be too narrow, the row scrolls.
  private var days: some View {
    ViewThatFits(in: .horizontal) {
      if tiles.count <= 8 {
        HStack(spacing: 6) {
          ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
            button(tile, at: index).frame(minWidth: 40, maxWidth: .infinity)
          }
        }
      }
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
          ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
            button(tile, at: index).frame(minWidth: 46)
          }
        }
        .padding(2)
      }
      // The card clips the row, so a lit tile keeps its glow.
      .scrollClipDisabled()
    }
  }

  private func button(_ tile: Tile, at index: Int) -> some View {
    let newYork = TimeZone(identifier: "America/New_York")!
    let style = Date.FormatStyle(locale: Locale(identifier: "en_US"), timeZone: newYork)
    let fullDate = tile.date.formatted(style.weekday(.wide).month(.wide).day())
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    return Button {
      select(selectedDay == index ? nil : index)
    } label: {
      VStack(spacing: 2) {
        Text(tile.date.formatted(style.weekday(.abbreviated))).font(.caption2.weight(.semibold)).opacity(0.75)
        Text(tile.date.formatted(style.day())).font(.title3.weight(.bold))
      }
      .lineLimit(1)
      .foregroundStyle(tile.isLit ? Theme.Card.litText : Color.white)
      .padding(.vertical, 8)
      .frame(maxWidth: .infinity)
      .background {
        if tile.isLit {
          shape.fill(LinearGradient(colors: [Theme.Card.litTop, Theme.Card.litBottom],
            startPoint: .top, endPoint: .bottom))
            .shadow(color: Theme.Card.litBottom.opacity(0.45), radius: 7)
        } else {
          shape.fill(Theme.Card.unlitFill)
        }
      }
      .overlay {
        if tile.isToday { shape.strokeBorder(.white, lineWidth: 2) }
      }
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .opacity(selectedDay == nil || selectedDay == index ? 1 : 0.4)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(tile.isLit ? "\(fullDate), booked" : fullDate)
    .accessibilityAddTraits(selectedDay == index ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { select(selectedDay == index ? nil : index) }
    .accessibilityIdentifier("stay-card-day-\(Int(tile.date.timeIntervalSince1970))")
  }
}
