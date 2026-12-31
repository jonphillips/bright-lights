import BrightLightsPlaces
import BrightLightsSchema
import SwiftUI

struct CalendarEventRow: View {
  let row: StayCalendarProjection.Row
  let tintHex: String?
  var isBooked = false
  let openEvent: () -> Void
  var openInCalendar: (() -> Void)? = nil
  var markBooked: ((UUID, Date?) -> Void)? = nil
  var addPlace: ((String) -> Void)? = nil
  var dismiss: (() -> Void)? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 0) {
        Button(action: openEvent) {
          TripRow(
            time: row.isAllDay ? nil : row.start.map(TripText.time), title: row.event.title, isBooked: isBooked,
            calendarTint: Color(hexRGB: tintHex) ?? .secondary,
            detail: TripText.firstLine(row.event.location) ?? row.event.calendarTitle
          )
        }
        .buttonStyle(.plain)
        if let openInCalendar {
          VisitRowInfoButton(label: "Open in Calendar", action: openInCalendar)
        }
      }
      offerButton
    }
    .visitRow(action: openEvent)
    .contextMenu {
      if row.offer != nil, let dismiss { Button("Not this", systemImage: "xmark", action: dismiss) }
      Button("Open in Calendar", systemImage: "arrow.up.forward.app", action: openInCalendar ?? openEvent)
    }
  }

  /// Under the row's words, in the column the title is in.
  @ViewBuilder private var offerButton: some View {
    switch row.offer {
    case let .markBooked(listingID):
      if let markBooked {
        offer("Link to \(row.linkedListingTitle ?? "show")") { markBooked(listingID, row.start) }
      }
    case let .addPlace(venue):
      if let addPlace { offer("Add \(venue)") { addPlace(venue) } }
    case nil:
      EmptyView()
    }
  }

  private func offer(_ title: String, action: @escaping () -> Void) -> some View {
    HStack(spacing: 12) {
      TripTimeColumn()
      Button(title, action: action).buttonStyle(.bordered)
    }
  }
}

/// A visit row's second target, beside its primary action.
struct VisitRowInfoButton: View {
  let label: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: "info.circle").frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .accessibilityLabel(label)
  }
}

extension View {
  /// Pads a visit row out to its cell and gives everything outside its own controls, the padding
  /// included, to `action`. 20 points across line the text up with the list's other rows.
  func visitRow(action: @escaping () -> Void) -> some View {
    padding(.horizontal, 20)
      .padding(.vertical, 12)
      .background {
        Button(action: action) { Color.clear.contentShape(Rectangle()) }
          .buttonStyle(.plain)
          .accessibilityHidden(true)
      }
      .listRowInsets(EdgeInsets())
  }
}
