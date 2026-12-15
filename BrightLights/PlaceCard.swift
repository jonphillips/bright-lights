import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import SQLiteData
import Sharing
import SwiftUI

struct PlaceActionRow: View {
  let place: Place
  let onSetStanding: (PlaceStanding) -> Void
  let onLogVisit: () -> Void
  let onAddToStay: () -> Void
  let onMaps: () -> Void
  let onWebsite: (() -> Void)?

  private var standingTitle: String {
    switch place.standing {
    case .toTry(.high): "High priority"
    case .toTry(.normal): "To try"
    case .toTry(.someday): "Someday"
    case .notForUs: "Not for us"
    case .tried(nil): "Tried"
    case .tried(.ourPlace): "Our place"
    case .tried(.wouldReturn): "Would return"
    case .tried(.onceWasEnough): "Once was enough"
    }
  }

  private var standingSymbol: String {
    switch place.standing {
    case .toTry(.high): "exclamationmark.circle"
    case .toTry(.normal): "bookmark"
    case .toTry(.someday): "clock"
    case .notForUs: "xmark.circle"
    case .tried(nil): "checkmark"
    case .tried(.ourPlace): "heart"
    case .tried(.wouldReturn): "arrow.uturn.backward"
    case .tried(.onceWasEnough): "hand.thumbsdown"
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Menu {
          Section("Interest") {
            standingButton("High priority", symbol: "exclamationmark.circle", value: .toTry(.high))
            standingButton("To try", symbol: "bookmark", value: .toTry(.normal))
            standingButton("Someday", symbol: "clock", value: .toTry(.someday))
            standingButton("Not for us", symbol: "xmark.circle", value: .notForUs)
          }
          Section("Evaluate") {
            standingButton("Tried", symbol: "checkmark", value: .tried(nil))
            standingButton("Our place", symbol: "heart", value: .tried(.ourPlace))
            standingButton("Would return", symbol: "arrow.uturn.backward", value: .tried(.wouldReturn))
            standingButton("Once was enough", symbol: "hand.thumbsdown", value: .tried(.onceWasEnough))
          }
        } label: {
          HStack(spacing: 4) {
            Image(systemName: standingSymbol)
            Text(standingTitle).lineLimit(1)
            Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
          }
            // The chip keeps its full title; the icon buttons share what's left and scale their captions.
            .fixedSize()
            .font(.caption.weight(.medium))
            .padding(.horizontal, 9).padding(.vertical, 7)
            .background(.quaternary, in: Capsule())
        }
        .accessibilityIdentifier("place-standing-menu")
        action("Add to stay", symbol: "calendar.badge.plus", action: onAddToStay)
        action("Log visit", symbol: "checkmark.circle", action: onLogVisit)
      }
      HStack(spacing: 16) {
        link("Maps", symbol: "map", action: onMaps)
        if let onWebsite { link("Website", symbol: "safari", action: onWebsite) }
      }
    }
  }

  private func standingButton(_ title: String, symbol: String, value: PlaceStanding) -> some View {
    Button { onSetStanding(value) } label: {
      if place.standing == value { Label(title, systemImage: "checkmark") }
      else { Label(title, systemImage: symbol) }
    }
  }

  private func action(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 3) {
        Image(systemName: symbol)
        Text(title).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
      }
      .frame(maxWidth: .infinity)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
  }

  private func link(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
    }
    .buttonStyle(.borderless)
    .accessibilityLabel(title)
  }
}
