import BrightLightsPlaces
import BrightLightsSchema
import SwiftUI

struct StayGlanceCard: View {
  let stay: Stay
  let days: [StayGlance.Day]
  let summary: StayGlance.Summary
  let today: Date
  let calendar: Calendar
  let onEdit: () -> Void
  let onDelete: () -> Void

  var body: some View {
    NavigationLink {
      StayPlanView(stay: stay)
    } label: {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .firstTextBaseline) {
          Text(StayWindows.title(stay, calendar: calendar)).font(.headline)
          Text(departureLabel).font(.subheadline).foregroundStyle(.secondary)
        }
        if !summary.isEmpty {
          Text(summaryText).font(.subheadline).foregroundStyle(.secondary)
            .accessibilityIdentifier("stay-summary-\(stay.id.uuidString)")
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], alignment: .leading, spacing: 8) {
          ForEach(days) { day in
            StayDayBox(
              day: day, isToday: day.date == today, isFirst: day.id == days.first?.id,
              format: GlanceFormat(calendar: calendar)
            )
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
      .padding(.vertical, 4)
    }
    .accessibilityIdentifier("stay-card-\(stay.id.uuidString)")
    .buttonStyle(.plain)
    .contextMenu {
      Button("Edit stay", systemImage: "pencil", action: onEdit)
      Button("Delete stay", systemImage: "trash", role: .destructive, action: onDelete)
    }
  }

  private var summaryText: String {
    var parts: [String] = []
    if summary.booked > 0 { parts.append("\(summary.booked) booked") }
    if summary.options > 0 { parts.append("\(summary.options) \(summary.options == 1 ? "option" : "options")") }
    if summary.places > 0 { parts.append("\(summary.places) \(summary.places == 1 ? "place" : "places")") }
    return parts.joined(separator: " · ")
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
  let format: GlanceFormat

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(format.dayHeading(day.date, first: isFirst))
        .font(.caption.weight(.semibold))
        .foregroundStyle(isToday ? Color.accentColor : Color.secondary)
      VStack(alignment: .leading, spacing: 2) {
        ForEach(Array(day.anchors.prefix(2).enumerated()), id: \.offset) { _, item in
          Text(format.line(item)).font(.caption).lineLimit(1).truncationMode(.tail)
        }
        if day.items.count > 2 {
          Text("+\(day.items.count - 2) more").font(.caption).foregroundStyle(.secondary)
        }
        if day.optionCount > 0 {
          Text(GlanceFormat.options(day.optionCount)).font(.caption).foregroundStyle(Color.accentColor)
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
    .accessibilityLabel(format.accessibilityDay(day))
    .accessibilityIdentifier("stay-glance-day-\(Int(day.date.timeIntervalSince1970))")
  }
}

struct AwayTripRow: View {
  let trip: AwayTrips.AwayTrip
  let calendar: Calendar

  var body: some View {
    HStack {
      Image(systemName: "suitcase")
      Text("\(StayWindows.rangeTitle(first: trip.firstDay, last: trip.lastDay, calendar: calendar)) · \(trip.title)")
        .lineLimit(1).truncationMode(.tail)
    }
    .font(.subheadline)
    .foregroundStyle(.secondary)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(GlanceFormat(calendar: calendar).accessibilityTrip(trip))
  }
}

private struct GlanceFormat {
  let calendar: Calendar

  private var style: Date.FormatStyle {
    Date.FormatStyle(
      date: .omitted, time: .omitted, locale: Locale(identifier: "en_US_POSIX"), timeZone: calendar.timeZone
    )
  }

  func dayHeading(_ day: Date, first: Bool) -> String {
    let weekday = day.formatted(style.weekday(.abbreviated))
    let month = first || calendar.component(.day, from: day) == 1 ? day.formatted(style.month(.abbreviated)) + " " : ""
    return "\(weekday) \(month)\(calendar.component(.day, from: day))"
  }

  func line(_ item: StayGlance.Item) -> String {
    switch item {
    case let .event(title, time): time.map { "\(shortTime($0)) \(title)" } ?? title
    case let .booking(title, time, badge):
      [time.map(shortTime), [badge, title].compactMap { $0 }.joined(separator: " · ")].compactMap { $0 }.joined(separator: " ")
    case let .place(name, _): name
    }
  }

  func shortTime(_ time: Date) -> String {
    let parts = time.formatted(style.hour().minute()).split(whereSeparator: \.isWhitespace)
    guard let clock = parts.first, parts.count == 2, let period = parts.last else {
      return time.formatted(style.hour().minute())
    }
    let digits = clock.hasSuffix(":00") ? String(clock.dropLast(3)) : String(clock)
    return digits + period.lowercased().prefix(1)
  }

  static func options(_ count: Int) -> String {
    "\(count) \(count == 1 ? "option" : "options")"
  }

  func accessibilityDay(_ day: StayGlance.Day) -> String {
    let weekday = day.date.formatted(style.weekday(.wide))
    let month = day.date.formatted(style.month(.wide))
    let heading = "\(weekday), \(month) \(calendar.component(.day, from: day.date))"
    let items = day.items.map { item in
      switch item {
      case let .event(title, time): time.map { "\($0.formatted(style.hour().minute())) \(title)" } ?? title
      case let .booking(title, time, badge):
        [time.map { $0.formatted(style.hour().minute()) }, [badge, title].compactMap { $0 }.joined(separator: " · ")]
          .compactMap { $0 }.joined(separator: " ")
      case let .place(name, _): name
      }
    }
    let options = day.optionCount > 0 ? "; \(Self.options(day.optionCount))" : ""
    return "\(heading): \(items.isEmpty ? "nothing planned" : items.joined(separator: ", "))\(options)"
  }

  func accessibilityTrip(_ trip: AwayTrips.AwayTrip) -> String {
    func monthDay(_ day: Date) -> String {
      "\(day.formatted(style.month(.wide))) \(calendar.component(.day, from: day))"
    }
    let first = monthDay(trip.firstDay)
    let last = calendar.isDate(trip.firstDay, equalTo: trip.lastDay, toGranularity: .month)
      ? String(calendar.component(.day, from: trip.lastDay)) : monthDay(trip.lastDay)
    return "Away, \(first) to \(last), \(trip.title)"
  }
}
