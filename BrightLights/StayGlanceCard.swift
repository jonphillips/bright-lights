import BrightLightsPlaces
import BrightLightsSchema
import SwiftUI

/// One stay on All Visits: its title and line, then a row of its days with everything scheduled on each.
struct StayGlanceCard: View {
  let stay: Stay
  let days: [StayGlance.Day]
  let running: [String]
  let extraDay: (date: Date, titles: [String])?
  /// What follows the title: tentative, how far off, the nights, options and places.
  let line: String
  let today: Date
  let calendar: Calendar
  let onEdit: () -> Void
  let onDelete: () -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .body) private var minimumDayHeight = 92.0

  var body: some View {
    NavigationLink {
      StayPlanView(stay: stay)
    } label: {
      VStack(alignment: .leading, spacing: 12) {
        header
        StayDaysLayout(minimumHeight: minimumDayHeight, stacks: dynamicTypeSize.isAccessibilitySize) {
          ForEach(days) { day in
            StayDayCell(
              day: day, isToday: day.date == today, isFirst: day.id == days.first?.id,
              format: GlanceFormat(calendar: calendar)
            )
          }
        }
        if !running.isEmpty {
          Text("On all week: \(running.joined(separator: ", "))")
            .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
        }
        if let extraDay, !extraDay.titles.isEmpty {
          Text("If you stay through \(GlanceFormat(calendar: calendar).extraDay(extraDay.date)): \(extraDay.titles.joined(separator: ", "))")
            .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
      .padding(.vertical, 4)
    }
    .navigationLinkIndicatorVisibility(.hidden)
    .accessibilityIdentifier("stay-card-\(stay.id.uuidString)")
    .buttonStyle(.plain)
    .contextMenu {
      Button("Edit stay", systemImage: "pencil", action: onEdit)
      Button("Delete stay", systemImage: "trash", role: .destructive, action: onDelete)
    }
  }

  /// The line sits at the title's trailing end, or under it when it doesn't fit there.
  @ViewBuilder private var header: some View {
    if dynamicTypeSize.isAccessibilitySize {
      stacked
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
          title.lineLimit(1)
          Spacer(minLength: 16)
          summary.lineLimit(1)
        }
        stacked
      }
    }
  }

  private var stacked: some View {
    VStack(alignment: .leading, spacing: 4) {
      title
      summary
    }
  }

  private var title: some View {
    Text(StayWindows.title(stay, calendar: calendar)).font(.title2.bold())
  }

  @ViewBuilder private var summary: some View {
    if !line.isEmpty {
      Text(line).font(.subheadline).foregroundStyle(.secondary)
        .accessibilityIdentifier("stay-summary-\(stay.id.uuidString)")
    }
  }
}

/// Days in equal columns. The cells of a row are as tall as the fullest one, and never shorter than the minimum.
private struct StayDaysLayout: Layout {
  let minimumHeight: Double
  /// At accessibility text sizes the days go one to a row.
  let stacks: Bool

  private struct Rows {
    var cellWidth: Double
    var columns: Int
    var heights: [Double]
  }

  private func rows(width: Double, subviews: Subviews) -> Rows {
    let columns = stacks ? 1 : StayDayGrid.columns(width: width, days: subviews.count)
    let cellWidth = max(0, (width - StayDayGrid.spacing * Double(columns - 1)) / Double(columns))
    let heights = stride(from: 0, to: subviews.count, by: columns).map { start in
      subviews[start..<min(start + columns, subviews.count)].reduce(minimumHeight) { height, cell in
        max(height, cell.sizeThatFits(ProposedViewSize(width: cellWidth, height: nil)).height)
      }
    }
    return Rows(cellWidth: cellWidth, columns: columns, heights: heights)
  }

  private func width(_ proposal: ProposedViewSize, days: Int) -> Double {
    if let width = proposal.width, width.isFinite { return width }
    return StayDayGrid.minimumColumn * Double(days) + StayDayGrid.spacing * Double(max(0, days - 1))
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = width(proposal, days: subviews.count)
    let rows = rows(width: width, subviews: subviews)
    let height = rows.heights.reduce(0, +) + StayDayGrid.spacing * Double(max(0, rows.heights.count - 1))
    return CGSize(width: width, height: height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let rows = rows(width: bounds.width, subviews: subviews)
    var y = bounds.minY
    for (row, height) in rows.heights.enumerated() {
      let start = row * rows.columns
      for (column, index) in (start..<min(start + rows.columns, subviews.count)).enumerated() {
        let x = bounds.minX + Double(column) * (rows.cellWidth + StayDayGrid.spacing)
        subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: rows.cellWidth, height: height))
      }
      y += height + StayDayGrid.spacing
    }
  }
}

private struct StayDayCell: View {
  let day: StayGlance.Day
  let isToday: Bool
  let isFirst: Bool
  let format: GlanceFormat

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    VStack(alignment: .leading, spacing: 6) {
      heading
      ForEach(Array(day.items.enumerated()), id: \.offset) { _, item in
        row(item)
      }
      if !day.options.isEmpty {
        Text(GlanceFormat.options(day.options.count)).font(.caption.weight(.semibold))
          .foregroundStyle(day.isLit ? Theme.onLit : Color.accentColor)
        ForEach(Array(day.options.enumerated()), id: \.offset) { _, option in
          Text("\(option.time.map(TripText.time).map { "\($0) " } ?? "")\(option.badge.map { "\($0) · " } ?? "")\(option.title)")
            .font(.subheadline).fontWeight(.regular).lineLimit(2)
            .foregroundStyle(day.isLit ? Theme.onLit : Color.primary)
        }
      }
    }
    .padding(8)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .foregroundStyle(day.isLit ? Theme.onLit : Color.primary)
    .background {
      if day.isLit { shape.fill(Theme.lit) } else { shape.fill(.fill.quaternary) }
    }
    .overlay {
      if isToday { shape.strokeBorder(Color.accentColor, lineWidth: 2) }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(format.accessibilityDay(day))
    .accessibilityIdentifier("stay-glance-day-\(Int(day.date.timeIntervalSince1970))")
  }

  /// The date with a small weekday after it, under it when the column is too narrow for both.
  private var heading: some View {
    let date = Text(format.date(day.date, first: isFirst)).font(.title3.weight(.semibold))
    let weekday = Text(format.weekday(day.date)).font(.caption).foregroundStyle(.secondary)
    return ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: 3) {
        date.lineLimit(1)
        weekday.lineLimit(1)
      }
      VStack(alignment: .leading, spacing: 0) {
        date
        weekday
      }
    }
  }

  @ViewBuilder private func row(_ item: StayGlance.Item) -> some View {
    switch item {
    case let .event(title, time: nil, lights):
      Text(title).font(.caption.weight(lights ? .semibold : .regular)).foregroundStyle(lights ? .primary : .secondary)
        .lineLimit(1)
    case let .event(title, time: time?, lights):
      timed(title, time: time, lights: lights)
    case let .booking(title, time, badge, lights):
      timed([badge, title].compactMap { $0 }.joined(separator: " · "), time: time, lights: lights)
    case let .place(name, _, lights):
      timed(name, time: nil, lights: lights)
    }
  }

  private func timed(_ name: String, time: Date?, lights: Bool) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      if let time { Text(TripText.time(time)).font(.caption).foregroundStyle(.secondary) }
      Text(name).font(.subheadline.weight(lights ? .semibold : .regular)).lineLimit(2)
    }
  }
}

/// One Monday-based week between visits, with the seven day states aligned across rows.
struct WeekBetweenRow: View {
  let week: WeeksBetween.Week
  let calendar: Calendar
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .body) private var dateWidth = 66.0

  var body: some View {
    let accessible = dynamicTypeSize.isAccessibilitySize
    Group {
      if accessible {
        VStack(alignment: .leading, spacing: 2) {
          Text(dateRange)
          words
        }
      } else {
        HStack(alignment: .top, spacing: 10) {
          Text(dateRange).frame(width: dateWidth, alignment: .leading)
          HStack(spacing: 5) {
            ForEach(Array(week.slots.enumerated()), id: \.offset) { _, slot in dot(slot) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          words
        }
      }
    }
    .font(.subheadline)
    .padding(.vertical, 2)
    .frame(minHeight: 28, alignment: .topLeading)
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityLabel)
    .accessibilityIdentifier("weeks-between-week-\(Int(week.firstDay.timeIntervalSince1970))")
  }

  private var words: some View {
    VStack(alignment: .leading, spacing: 1) {
      if week.homeDays > 0 { Text("Home").foregroundStyle(.primary) }
      if !week.trips.isEmpty {
        Text(week.trips.map(tripTitle).joined(separator: " · "))
          .foregroundStyle(.secondary).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func dot(_ slot: WeeksBetween.Slot) -> some View {
    Circle()
      .fill(slot == .home ? Color.accentColor : Color.clear)
      .overlay { Circle().strokeBorder(slot == .away ? Color.secondary : Color.clear, lineWidth: 1) }
      .frame(width: 6, height: 6)
      .opacity(slot == .outsideGap ? 0 : 1)
  }

  private var dateRange: String {
    let first = week.firstDay.formatted(Date.FormatStyle(locale: Locale(identifier: "en_US"), timeZone: calendar.timeZone).month(.abbreviated).day())
    let last = week.lastDay.formatted(Date.FormatStyle(locale: Locale(identifier: "en_US"), timeZone: calendar.timeZone).month(.abbreviated).day())
    if calendar.isDate(week.firstDay, equalTo: week.lastDay, toGranularity: .month) {
      return "\(first)–\(calendar.component(.day, from: week.lastDay))"
    }
    return "\(first)–\(last)"
  }

  private func tripTitle(_ trip: WeeksBetween.Trip) -> String {
    let days = trip.dayCount == 7 ? "" : ", \(weekdayRange(first: trip.firstDay, last: trip.lastDay))"
    return "\(trip.title)\(days)"
  }

  private func weekdayRange(first: Date, last: Date) -> String {
    let style = Date.FormatStyle(locale: Locale(identifier: "en_US"), timeZone: calendar.timeZone).weekday(.abbreviated)
    let start = first.formatted(style)
    let end = calendar.isDate(first, inSameDayAs: last) ? "" : last.formatted(style)
    return end.isEmpty ? start : "\(start)–\(end)"
  }

  private var accessibilityLabel: String {
    let style = Date.FormatStyle(locale: Locale(identifier: "en_US"), timeZone: calendar.timeZone).weekday(.wide).month(.wide).day()
    let first = week.firstDay.formatted(style)
    let last = week.lastDay.formatted(style)
    let range = calendar.isDate(week.firstDay, equalTo: week.lastDay, toGranularity: .month)
      ? "\(first) to \(calendar.component(.day, from: week.lastDay))" : "\(first) to \(last)"
    let trips = week.trips.map { trip in
      let days = trip.dayCount == 7 ? "" : ", \(weekdayRange(first: trip.firstDay, last: trip.lastDay).replacingOccurrences(of: "–", with: " to "))"
      return "\(trip.title)\(days)"
    }
    let home = "\(week.homeDays) day\(week.homeDays == 1 ? "" : "s") at home"
    if trips.isEmpty { return "\(range), home" }
    return ([range] + trips + (week.homeDays > 0 ? [home] : [])).joined(separator: ", ")
  }
}

private struct GlanceFormat {
  let calendar: Calendar

  private var style: Date.FormatStyle {
    Date.FormatStyle(
      date: .omitted, time: .omitted, locale: Locale(identifier: "en_US_POSIX"), timeZone: calendar.timeZone
    )
  }

  /// The day of the month, with the month only on the stay's first day and on the 1st.
  func date(_ day: Date, first: Bool) -> String {
    let number = calendar.component(.day, from: day)
    return first || number == 1 ? "\(day.formatted(style.month(.abbreviated))) \(number)" : "\(number)"
  }

  func weekday(_ day: Date) -> String {
    day.formatted(style.weekday(.abbreviated))
  }

  static func options(_ count: Int) -> String {
    "\(count) \(count == 1 ? "option" : "options")"
  }

  func extraDay(_ day: Date) -> String {
    day.formatted(Date.FormatStyle(locale: Locale(identifier: "en_US"), timeZone: calendar.timeZone)
      .weekday(.abbreviated).month(.abbreviated).day())
  }

  func accessibilityDay(_ day: StayGlance.Day) -> String {
    let weekday = day.date.formatted(style.weekday(.wide))
    let month = day.date.formatted(style.month(.wide))
    // The words are there too, so the amber is never the only sign (ADR-0026 D2).
    let booked = day.isLit ? ", booked" : ""
    let heading = "\(weekday), \(month) \(calendar.component(.day, from: day.date))\(booked)"
    let items = day.items.map { item in
      switch item {
      case let .event(title, time, _): time.map { "\($0.formatted(style.hour().minute())) \(title)" } ?? title
      case let .booking(title, time, badge, _):
        [time.map { $0.formatted(style.hour().minute()) }, [badge, title].compactMap { $0 }.joined(separator: " · ")]
          .compactMap { $0 }.joined(separator: " ")
      case let .place(name, _, _): name
      }
    }
    let options = day.options.isEmpty ? "" : "; \(Self.options(day.options.count)): " + day.options.map {
      "\($0.time.map(TripText.time).map { "\($0) " } ?? "")\($0.badge.map { "\($0) · " } ?? "")\($0.title)"
    }.joined(separator: ", ")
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
