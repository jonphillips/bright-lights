import BrightLightsPlaces
import BrightLightsSchema
import SwiftUI

struct CalendarEventRow: View {
  private static let newYork: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }()

  let row: StayCalendarProjection.Row
  let tintHex: String?
  let openEvent: () -> Void
  var openInCalendar: (() -> Void)? = nil
  var markBooked: ((UUID, Date?) -> Void)? = nil
  var addPlace: ((String) -> Void)? = nil
  var dismiss: (() -> Void)? = nil

  var body: some View {
    HStack(spacing: 0) {
      Button(action: openEvent) {
        HStack(alignment: .top, spacing: 8) {
          Image(systemName: "calendar").foregroundStyle(Color(hexRGB: tintHex) ?? .secondary)
          VStack(alignment: .leading, spacing: 3) {
            Text(row.event.title)
            if !row.isAllDay, let start = row.start {
              Text(start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: Self.newYork.timeZone)))
                .font(.caption).foregroundStyle(.secondary)
            } else {
              Text("All day").font(.caption).foregroundStyle(.secondary)
            }
            if let location = row.event.location, !location.isEmpty {
              Text(location).font(.caption).foregroundStyle(.secondary)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      if let openInCalendar {
        VisitRowInfoButton(label: "Open in Calendar", action: openInCalendar)
      }
      if let offer = row.offer {
        switch offer {
        case let .markBooked(listingID):
          if let markBooked {
            Button("Link to \(row.linkedListingTitle ?? "show")") { markBooked(listingID, row.start) }.buttonStyle(.bordered)
          }
        case let .addPlace(venue):
          if let addPlace { Button("Add \(venue)") { addPlace(venue) }.buttonStyle(.bordered) }
        }
      }
    }
    .visitRow(action: openEvent)
    .contextMenu {
      if row.offer != nil, let dismiss { Button("Not this", systemImage: "xmark", action: dismiss) }
      Button("Open in Calendar", systemImage: "arrow.up.forward.app", action: openInCalendar ?? openEvent)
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
