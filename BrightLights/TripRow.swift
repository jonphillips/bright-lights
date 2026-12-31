import BrightLightsPlaces
import BrightLightsSchema
import SwiftUI

/// One row of the trip: when, then the name over one line of detail, then at most one status glyph (ADR-0026 D7).
struct TripRow: View {
  var time: String?
  /// A listing with no stated time: the column is empty, and VoiceOver says why.
  var saysTimeNotStated = false
  let title: String
  var isBooked = false
  /// The calendar's color, for a row read from one. It tells the two calendars apart (ADR-0019 Amendment 3).
  var calendarTint: Color?
  var detail: String?
  /// A show whose minutes home follow the detail.
  var listing: Listing?
  var note: String?
  /// Who's interested, on an option.
  var interested: String?
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    Group {
      if dynamicTypeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 4) {
          if let time { Text(time).font(.subheadline).foregroundStyle(timeStyle) }
          HStack(alignment: .firstTextBaseline) {
            words
            Spacer(minLength: 4)
            glyph
          }
        }
      } else {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
          TripTimeColumn(time: time, saysTimeNotStated: saysTimeNotStated)
            .foregroundStyle(timeStyle)
          words
          Spacer(minLength: 4)
          glyph
        }
      }
    }
    .padding(.trailing, 4)
    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    .contentShape(Rectangle())
  }

  private var timeStyle: HierarchicalShapeStyle { isBooked ? .primary : .secondary }

  private var words: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(isBooked ? .headline : .body)
      if calendarTint != nil || detail != nil {
        HStack(spacing: 4) {
          if let calendarTint {
            Image(systemName: "calendar").foregroundStyle(calendarTint).accessibilityHidden(true)
          }
          if let listing {
            Text(detail ?? "").lineLimit(1).modifier(ListingGettingHome(listing: listing, style: .inline))
          } else if let detail {
            Text(detail).lineLimit(1)
          }
        }
        .font(.subheadline).foregroundStyle(.secondary)
      }
      if let note { StatusNote(.quiet, note).font(.subheadline) }
    }
  }

  @ViewBuilder private var glyph: some View {
    if isBooked {
      Image(systemName: "ticket.fill").foregroundStyle(Theme.bulb).accessibilityLabel("Booked")
    } else if let interested {
      Image(systemName: "heart.fill").foregroundStyle(.secondary).accessibilityLabel(interested)
    }
  }
}

/// A trailing-aligned column as wide as "12:30 PM" at the current text size.
struct TripTimeColumn: View {
  var time: String?
  var saysTimeNotStated = false

  var body: some View {
    Text(verbatim: "12:30 PM").hidden()
      .overlay(alignment: .trailing) {
        if let time {
          Text(time).fixedSize()
        } else if saysTimeNotStated {
          Text(verbatim: " ").accessibilityLabel("Time not stated")
        }
      }
      .font(.subheadline.monospacedDigit())
  }
}

/// A booking or an option. A sold-out title says so in the detail instead.
struct TripListingRow: View {
  let item: WhatsOnItem
  let time: Date?
  var isBooked = false
  var calendarTint: Color?
  var interested: String?

  var body: some View {
    let soldOut = TripText.soldOut(item.listing.title)
    let isSoldOut = soldOut.isSoldOut || item.listing.status == .soldOut
    TripRow(
      time: time.map(TripText.time), saysTimeNotStated: time == nil, title: soldOut.title, isBooked: isBooked,
      calendarTint: calendarTint,
      detail: [isSoldOut ? "Sold out" : nil, item.sourceName].compactMap { $0 }.joined(separator: " · "),
      listing: item.listing, note: item.badge == "Sold out" ? nil : item.badge, interested: interested
    )
  }
}

/// The trip's section headers.
struct TripSectionHeader<Trailing: View>: View {
  let title: String
  var isQuiet = false
  @ViewBuilder let trailing: Trailing
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
    layout {
      Text(title).font(.title3.weight(.semibold))
        .foregroundStyle(isQuiet ? HierarchicalShapeStyle.secondary : .primary)
        .layoutPriority(1)
      if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
      trailing.font(.subheadline).foregroundStyle(.secondary)
    }
    .textCase(nil)
  }
}

extension TripSectionHeader where Trailing == EmptyView {
  init(_ title: String) {
    self.init(title: title) { EmptyView() }
  }
}

/// A day's all-day events, at the trailing end of its header. One opens; several open a menu.
struct TripAllDayEvents: View {
  let rows: [StayCalendarProjection.Row]
  let open: (StayCalendarProjection.Row) -> Void
  /// Whether `open` shows the calendar's own event, so the menu needn't offer it twice.
  let opensCalendar: (StayCalendarProjection.Row) -> Bool
  let openInCalendar: (StayCalendarProjection.Row) -> Void
  let logVisit: (StayCalendarProjection.Row) -> (() -> Void)?
  let markBooked: (UUID, Date?) -> Void
  let addPlace: (String) -> Void
  let dismiss: (StayCalendarProjection.Row) -> Void

  var body: some View {
    let titles = rows.map(\.event.title).joined(separator: ", ")
    if let row = rows.first, rows.count == 1 {
      Button { open(row) } label: { Text(titles).lineLimit(1) }
        .buttonStyle(.plain)
        .contextMenu { actions(row) }
    } else {
      Menu {
        ForEach(rows) { row in
          if row.offer == nil && opensCalendar(row) && logVisit(row) == nil {
            Button(row.event.title) { open(row) }
          } else {
            Menu(row.event.title) {
              Button("Open", systemImage: "arrow.forward") { open(row) }
              actions(row)
            }
          }
        }
      } label: {
        Text(titles).lineLimit(1)
      }
      .buttonStyle(.plain)
    }
  }

  @ViewBuilder private func actions(_ row: StayCalendarProjection.Row) -> some View {
    if let logVisit = logVisit(row) {
      Button("Log visit", systemImage: "checkmark.circle", action: logVisit)
    }
    switch row.offer {
    case let .markBooked(listingID):
      Button("Link to \(row.linkedListingTitle ?? "show")") { markBooked(listingID, row.start) }
    case let .addPlace(venue):
      Button("Add \(venue)") { addPlace(venue) }
    case nil:
      EmptyView()
    }
    if row.offer != nil || row.matchedPlaceID != nil {
      Button("Not this", systemImage: "xmark") { dismiss(row) }
    }
    Button("Open in Calendar", systemImage: "arrow.up.forward.app") { openInCalendar(row) }
  }
}
