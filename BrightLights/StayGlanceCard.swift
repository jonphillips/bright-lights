import BrightLightsPlaces
import BrightLightsSchema
import SwiftUI

struct StayGlanceCard: View {
  let stay: Stay
  let days: [StayGlance.Day]
  let today: Date
  let onEdit: () -> Void
  let onDelete: () -> Void

  var body: some View {
    NavigationLink {
      StayPlanView(stay: stay)
    } label: {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .firstTextBaseline) {
          Text(StayWindows.title(stay, calendar: GlanceFormat.calendar)).font(.headline)
          Text(departureLabel).font(.subheadline).foregroundStyle(.secondary)
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], alignment: .leading, spacing: 8) {
          ForEach(days) { day in
            StayDayBox(day: day, isToday: day.date == today, isFirst: day.id == days.first?.id)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
      .padding(.vertical, 4)
    }
    .buttonStyle(.plain)
    .contextMenu {
      Button("Edit stay", systemImage: "pencil", action: onEdit)
      Button("Delete stay", systemImage: "trash", role: .destructive, action: onDelete)
    }
  }

  private var departureLabel: String {
    switch stay.departureKind {
    case .booked: "Booked"
    case .tentative: "Tentative"
    case .open: "Open departure"
    }
  }
}

private struct StayDayBox: View {
  let day: StayGlance.Day
  let isToday: Bool
  let isFirst: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(GlanceFormat.dayHeading(day.date, first: isFirst))
        .font(.caption.weight(.semibold))
        .foregroundStyle(isToday ? Color.accentColor : Color.secondary)
      VStack(alignment: .leading, spacing: 2) {
        ForEach(Array(day.items.prefix(4).enumerated()), id: \.offset) { _, item in
          Text(GlanceFormat.line(item)).font(.caption).lineLimit(1).truncationMode(.tail)
        }
        if day.items.count > 4 {
          Text("+\(day.items.count - 4) more").font(.caption).foregroundStyle(.secondary)
        }
      }
      .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
      .padding(6)
      .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
      .overlay {
        if isToday { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: 2) }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(GlanceFormat.accessibilityDay(day))
  }
}

struct AwayTripRow: View {
  let trip: AwayTrips.AwayTrip

  var body: some View {
    HStack {
      Image(systemName: "suitcase")
      Text("\(StayWindows.rangeTitle(first: trip.firstDay, last: trip.lastDay, calendar: GlanceFormat.calendar)) · \(trip.title)")
        .lineLimit(1).truncationMode(.tail)
    }
    .font(.subheadline)
    .foregroundStyle(.secondary)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(GlanceFormat.accessibilityTrip(trip))
  }
}

private enum GlanceFormat {
  static var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }

  static func date(_ date: Date, format: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = format
    return formatter.string(from: date)
  }

  static func dayHeading(_ day: Date, first: Bool) -> String {
    date(day, format: first || calendar.component(.day, from: day) == 1 ? "EEE MMM d" : "EEE d")
  }

  static func line(_ item: StayGlance.Item) -> String {
    switch item {
    case let .event(title, time): time.map { "\(shortTime($0)) \(title)" } ?? title
    case let .booking(title, time): "\(shortTime(time)) \(title)"
    case let .place(name, _): name
    }
  }

  static func shortTime(_ time: Date) -> String {
    let format = calendar.component(.minute, from: time) == 0 ? "ha" : "h:mma"
    return String(date(time, format: format).lowercased().dropLast())
  }

  static func accessibilityDay(_ day: StayGlance.Day) -> String {
    let heading = date(day.date, format: "EEEE, MMMM d")
    let items = day.items.map { item in
      switch item {
      case let .event(title, time): time.map { "\(date($0, format: "h:mm a")) \(title)" } ?? title
      case let .booking(title, time): "\(date(time, format: "h:mm a")) \(title)"
      case let .place(name, _): name
      }
    }
    return "\(heading): \(items.isEmpty ? "nothing planned" : items.joined(separator: ", "))"
  }

  static func accessibilityTrip(_ trip: AwayTrips.AwayTrip) -> String {
    let first = date(trip.firstDay, format: "MMMM d")
    let last = calendar.isDate(trip.firstDay, equalTo: trip.lastDay, toGranularity: .month)
      ? date(trip.lastDay, format: "d") : date(trip.lastDay, format: "MMMM d")
    return "Away, \(first) to \(last), \(trip.title)"
  }
}
