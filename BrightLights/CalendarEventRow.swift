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
  var markBooked: ((UUID) -> Void)? = nil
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
        .padding(.leading, 16)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      if let openInCalendar {
        Button(action: openInCalendar) {
          Image(systemName: "info.circle").frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open in Calendar")
      }
      if let offer = row.offer {
        switch offer {
        case let .markBooked(listingID):
          if let markBooked {
            Button("Mark booked") { markBooked(listingID) }.buttonStyle(.bordered)
          }
        case let .addPlace(venue):
          if let addPlace { Button("Add \(venue)") { addPlace(venue) }.buttonStyle(.bordered) }
        }
      }
      VisitRowEdge(action: openEvent)
    }
    .contextMenu {
      if row.offer != nil, let dismiss { Button("Not this", systemImage: "xmark", action: dismiss) }
      Button("Open in Calendar", systemImage: "arrow.up.forward.app", action: openInCalendar ?? openEvent)
    }
  }
}

/// The trailing inset belongs to the row's primary action.
struct VisitRowEdge: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Color.clear.frame(width: 16, height: 44).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityHidden(true)
  }
}
