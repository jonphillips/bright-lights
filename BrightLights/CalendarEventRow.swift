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
  let places: [Place]
  let openEvent: () -> Void
  var openInCalendar: (() -> Void)? = nil
  var markBooked: ((UUID) -> Void)? = nil
  var pinPlace: ((UUID, Date, Meal?) -> Void)? = nil
  var dismiss: (() -> Void)? = nil

  var body: some View {
    HStack(spacing: 10) {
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
      }
      .buttonStyle(.plain)
      if let openInCalendar {
        Button("Open in Calendar", systemImage: "info.circle", action: openInCalendar)
          .labelStyle(.iconOnly).buttonStyle(.borderless)
      }
      if let offer = row.offer, markBooked != nil || pinPlace != nil {
        switch offer {
        case let .markBooked(listingID):
          if let markBooked {
            Button("Mark booked") { markBooked(listingID) }.buttonStyle(.bordered)
          }
        case let .pinPlace(placeID, day, meal):
          if let place = places.first(where: { $0.id == placeID }), let pinPlace {
            Button("Put \(place.name) on \(day.formatted(Date.FormatStyle(date: .complete, time: .omitted, timeZone: Self.newYork.timeZone).weekday(.wide)))\(meal.map { ", \($0.title.lowercased())" } ?? "")") {
              pinPlace(placeID, day, meal)
            }.buttonStyle(.bordered)
          }
        }
      }
    }
    .contextMenu {
      if row.offer != nil, let dismiss { Button("Not this", systemImage: "xmark", action: dismiss) }
      Button("Open in Calendar", systemImage: "arrow.up.forward.app", action: openInCalendar ?? openEvent)
    }
  }
}
