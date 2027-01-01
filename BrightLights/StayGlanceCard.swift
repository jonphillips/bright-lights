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
        Text(day.options.count == 1 ? "Option" : "Options").font(.caption.weight(.semibold))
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

/// The weeks between two visits: how much of it is at home, then a small row for each week. They share one list row,
/// since a list won't draw a row as short as these.
struct WeeksBetweenView: View {
  let gap: WeeksBetween.Gap
  let calendar: Calendar
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(alignment: .leading, spacing: dynamicTypeSize.isAccessibilitySize ? 12 : 8) {
      Text("\(gap.homeDays) of \(gap.totalDays) \(gap.totalDays == 1 ? "day" : "days") at home").fontWeight(.medium)
      ForEach(gap.weeks) { WeekBetweenRow(week: $0, calendar: calendar) }
    }
    .font(.subheadline)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// One week, Monday to Sunday: its dates, a dot for each day, filled at home and hollow away, then Home or its trip.
/// A day that's part of a visit leaves a gap, so the days line up from week to week.
private struct WeekBetweenRow: View {
  let week: WeeksBetween.Week
  let calendar: Calendar
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  /// Wide enough for "Mar 29–Apr 4".
  @ScaledMetric(relativeTo: .subheadline) private var dateWidth = 100.0
  @ScaledMetric(relativeTo: .subheadline) private var dotSize = 8.0

  var body: some View {
    Group {
      if dynamicTypeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 2) {
          dates
          words
        }
      } else {
        HStack(spacing: 12) {
          dates.lineLimit(1).frame(width: dateWidth, alignment: .leading)
          HStack(spacing: 5) {
            ForEach(Array(week.slots.enumerated()), id: \.offset) { _, slot in dot(slot) }
          }
          words.lineLimit(1)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(week.spoken(calendar: calendar))
    .accessibilityIdentifier("weeks-between-week-\(Int(week.firstDay.timeIntervalSince1970))")
  }

  private var dates: some View {
    Text(week.dates(calendar: calendar)).monospacedDigit().foregroundStyle(.secondary)
  }

  @ViewBuilder private var words: some View {
    if let trip = week.tripText(calendar: calendar) {
      Text(trip).foregroundStyle(.secondary)
    } else {
      Text("Home")
    }
  }

  @ViewBuilder private func dot(_ slot: WeeksBetween.Slot) -> some View {
    Group {
      switch slot {
      case .home: Circle().fill(Color.accentColor)
      case .away: Circle().strokeBorder(Color.secondary, lineWidth: 1)
      case .outsideGap: Color.clear
      }
    }
    .frame(width: dotSize, height: dotSize)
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
}
