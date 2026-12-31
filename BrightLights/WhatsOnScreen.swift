import BrightLightsPlaces
import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Dependencies
import Sharing
import SQLiteData
import SwiftUI

private enum ComingUpDeadline: Identifiable {
  case onSale(WhatsOnItem)
  case booking(BookingOpening)
  case tableTry(TableTry, opensAt: Date)

  var id: String {
    switch self {
    case let .onSale(item): "sale:\(item.id)"
    case let .booking(opening): "booking:\(opening.id)"
    case let .tableTry(tableTry, _): "try:\(tableTry.id)"
    }
  }

  var date: Date {
    switch self {
    case let .onSale(item): item.listing.onSaleAt ?? .distantFuture
    case let .booking(opening): opening.opensAt
    case let .tableTry(_, opensAt): opensAt
    }
  }
}

struct WhatsOnScreen: View {
  @Binding var filter: WhatsOnFilter
  @FetchAll(Listing.none) private var listings: [Listing]
  @FetchAll(Listing.canonical.order(by: \.startsAt)) private var tripListings: [Listing]
  @FetchAll(Listing.canonical.where { $0.closesAt.isNot(nil) }) private var runs: [Listing]
  @FetchAll(Source.active.order(by: \.name)) private var sources
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays
  @FetchAll private var places: [Place]
  @FetchAll private var stayPlanItems: [StayPlanItem]
  @FetchAll private var tableOutcomes: [TableOutcome]
  @FetchAll private var reactions: [Reaction]
  @Dependency(\.date.now) private var dateNow
  @State private var tableModel = TableActionsModel()
  @State private var showEverything = false
  @State private var showingPassed = false
  @Environment(\.scenePhase) private var scenePhase
  @Dependency(\.calendarReader) private var calendarReader
  @State private var calendarEvents: [CalendarObservedEvent] = []
  @State private var bookingClock: Date
  #if os(iOS)
  @State private var selectedBookingEvent: AppEvent?
  #endif

  init(filter: Binding<WhatsOnFilter>, now: Date) {
    _filter = filter
    _bookingClock = State(initialValue: now)
    let calendar = Calendar.newYork
    let start = calendar.startOfDay(for: now)
    _listings = FetchAll(Listing.canonical.where { $0.startsAt.gte(start) }.order(by: \.startsAt))
  }

  private var projection: WhatsOnProjection {
    WhatsOnProjection(listings: allListings, sources: sources, stays: stays, reactions: reactions, places: places, now: dateNow, calendar: .current)
  }

  private var stayOpenings: StayOpenings {
    StayOpenings(places: places, stays: stays, planItems: stayPlanItems, outcomes: tableOutcomes, now: dateNow)
  }

  private var allListings: [Listing] {
    let calendar = Calendar.newYork
    let today = calendar.startOfDay(for: dateNow)
    let horizon = calendar.date(byAdding: .day, value: 60, to: today)!
    return Dictionary((listings.filter { $0.startsAt < horizon } + runs).map { ($0.id, $0) }, uniquingKeysWith: { current, _ in current })
      .values.sorted { $0.startsAt < $1.startsAt }
  }

  var body: some View {
    let projection = projection
    let openings = stayOpenings
    return comingUpContent(projection: projection, openings: openings)
      .navigationTitle("Possible Bookings")
      .toolbar {
        if showEverything {
          ToolbarItem(placement: .primaryAction) {
            Menu {
              Picker("Show", selection: $filter) {
                ForEach(WhatsOnFilter.allCases, id: \.self) { Text($0.title).tag($0) }
              }
            } label: { Label(filter.title, systemImage: "line.3.horizontal.decrease") }
          }
        }
      }
      .sheet(isPresented: $showingPassed) {
        NavigationStack { PassedListingsView(items: passedItems) }
      }
      .tableActionsPresentation(tableModel)
      .task(id: openings) {
        bookingClock = dateNow
        while !Task.isCancelled {
          let now = dateNow
          let times = stayOpenings.pinned.map(\.opensAt)
            + stayOpenings.tries.flatMap { table -> [Date] in
              guard case let .opens(nights) = table.booking else { return [] }
              return nights.map(\.opensAt)
            }
          guard let next = times.filter({ $0 > now }).min() else { return }
          do { try await Task.sleep(for: .seconds(next.timeIntervalSince(now))) } catch { return }
          bookingClock = dateNow
        }
      }
      .onAppear { readBookingEvents(ComingUpBookings(stayOpenings, now: bookingClock).waiting) }
      .onChange(of: ComingUpBookings(openings, now: bookingClock).waiting) { _, rows in readBookingEvents(rows) }
      .onChange(of: scenePhase) { _, phase in
        if phase == .active {
          bookingClock = dateNow
          readBookingEvents(ComingUpBookings(stayOpenings, now: bookingClock).waiting)
        }
      }
      #if os(iOS)
      .sheet(item: $selectedBookingEvent, onDismiss: {
        readBookingEvents(ComingUpBookings(stayOpenings, now: bookingClock).waiting)
      }) { event in BookingEventEditor(event: event) { selectedBookingEvent = nil } }
      #endif
  }

  private var passedItems: [WhatsOnItem] { projection.passedItems }

  private func mixedDeadlines(_ bookings: ComingUpBookings, projection: WhatsOnProjection) -> [ComingUpDeadline] {
    let sales = projection.deadlines.onSale.map { ComingUpDeadline.onSale($0) }
    let waiting = bookings.waiting.map { row -> ComingUpDeadline in
      switch row {
      case let .pin(pin): .booking(pin)
      case let .table(table, date): .tableTry(table, opensAt: date)
      }
    }
    let pins = bookings.openPins.map { ComingUpDeadline.booking($0) }
    return (sales + waiting + pins).sorted { $0.date < $1.date }
  }

  private func readBookingEvents(_ waiting: [ComingUpBookings.Waiting]) {
    guard calendarReader.hasFullAccess(), let last = waiting.map(\.opensAt).max() else {
      calendarEvents = []
      return
    }
    let interval = DateInterval(start: dateNow, end: max(dateNow, last).addingTimeInterval(1))
    let ids = Set(calendarReader.calendars().map(\.id))
    calendarEvents = ids.isEmpty ? [] : ((try? calendarReader.events(interval, ids)) ?? [])
  }

  @ViewBuilder
  private func bookingCalendarControl(_ event: AppEvent?) -> some View {
    if let event, event.start > dateNow {
      if ComingUpBookings.isOnCalendar(event, among: calendarEvents) {
        Label("On your calendar", systemImage: "calendar").font(.caption).foregroundStyle(.secondary)
      } else {
        #if os(iOS)
        Button { selectedBookingEvent = event } label: {
          Label("Add to Calendar", systemImage: "calendar.badge.plus")
        }
        .buttonStyle(.bordered)
        .font(.caption)
        #endif
      }
    }
  }

  @ViewBuilder
  private func bookingOpeningRow(_ opening: BookingOpening, waiting: Bool) -> some View {
    let label = opening.comingUpLabel()
    VStack(alignment: .leading, spacing: 6) {
      if let url = opening.place.facts.bookingURL.flatMap(URL.init(string:)) {
        Link(destination: url) { Text(label).frame(maxWidth: .infinity, alignment: .leading) }
      } else {
        NavigationLink { PlaceDetailView(place: opening.place) } label: { Text(label) }
      }
      if waiting { bookingCalendarControl(BookingCalendarPlan.event(for: opening)) }
    }
  }

  private func tableTryRow(_ tableTry: TableTry, opensAt: Date? = nil) -> some View {
    let pin = stayPlanItems.first { $0.stayID == tableTry.stay.id && $0.placeID == tableTry.place.id }
    return VStack(alignment: .leading, spacing: 6) {
      TableTryRow(tableTry: tableTry, now: bookingClock, showOnlyOpenDays: opensAt == nil && tableTry.nextOpening(now: bookingClock) != nil)
      // A Deadlines row keeps its answers in the swipe and the menu (ADR-0025 Amendment 1 D2).
      if let opensAt {
        bookingCalendarControl(BookingCalendarPlan.event(for: tableTry, opensAt: opensAt, now: bookingClock))
      } else {
        ComingUpTableActions(table: tableTry, pin: pin, model: tableModel)
      }
    }
    .tableActions(place: tableTry.place, stay: tableTry.stay, pin: pin, model: tableModel)
  }

  private func comingUpContent(projection: WhatsOnProjection, openings: StayOpenings) -> some View {
    let bookings = ComingUpBookings(openings, now: bookingClock)
    let deadlines = mixedDeadlines(bookings, projection: projection)
    let openTries = bookings.openTables
    let hasDeadlines = !deadlines.isEmpty || !projection.deadlines.closing.isEmpty || !projection.deadlines.ending.isEmpty
    return List {
      if hasDeadlines {
        Section("Deadlines") {
          ForEach(deadlines) { deadline in
            switch deadline {
            case let .onSale(item):
              NavigationLink { ListingDetailView(item: item) } label: {
                VStack(alignment: .leading) {
                  Text("On sale \(nyDate(item.listing.onSaleAt!)): \(item.listing.title)")
                  Text(item.sourceName).font(.caption).foregroundStyle(.secondary)
                }
              }
            case let .booking(opening):
              bookingOpeningRow(opening, waiting: !opening.hasPassed)
                .tableActions(place: opening.place, stay: opening.stay, pin: opening.planItem, model: tableModel)
            case let .tableTry(tableTry, opensAt):
              tableTryRow(tableTry, opensAt: opensAt)
            }
          }
          ForEach(projection.deadlines.closing, id: \.item.id) { deadline in
            NavigationLink { ListingDetailView(item: deadline.item) } label: {
              VStack(alignment: .leading) {
                Text("Closes \(nyDate(deadline.item.listing.closesAt!)) — \(closingNote(deadline.staysBeforeClose, verb: "closes"))")
                Text(deadline.item.listing.title).font(.subheadline)
              }
            }
          }
          ForEach(projection.deadlines.ending, id: \.place.id) { deadline in
            NavigationLink { PlaceDetailView(place: deadline.place) } label: {
              VStack(alignment: .leading) {
                Text("Ends \(nyDate(deadline.endsOn)) — \(closingNote(deadline.staysBefore, verb: "ends"))")
                Text(deadline.place.name).font(.subheadline)
              }
            }
          }
        }
      }
      if !openTries.isEmpty {
        Section("Trying for a table") {
          ForEach(openTries) { tableTryRow($0) }
        }
      }
      if !hasDeadlines && openTries.isEmpty {
        ContentUnavailableView("Nothing to do in the next 60 days", systemImage: "checklist")
      }
      Toggle("Show everything", isOn: $showEverything)
      if showEverything {
        ForEach(projection.showEverythingByWeek) { group in
          Section(group.title) {
            itemRows(projection.filtered(group.days.flatMap(\.items), by: filter), projection: projection)
          }
        }
      }
      passedSection(projection: projection)
    }
  }

  private func passedSection(projection: WhatsOnProjection) -> some View {
    Group {
      if projection.passedCount > 0 {
        Button("\(projection.passedCount) passed") { showingPassed = true }
      }
    }
  }

  private func itemRows(_ items: [WhatsOnItem], projection: WhatsOnProjection) -> some View {
    ForEach(projection.filtered(items, by: filter)) { item in
      InteractiveListingRow(item: item)
    }
  }

  private func closingNote(_ count: Int, verb: String) -> String {
    switch count {
    case 0: "before your next stay"
    case 1: "your last stay before it \(verb)"
    default: "\(count) stays before it \(verb)"
    }
  }
}

private struct PassedListingsView: View {
  @FetchAll(Person.order(by: \.createdAt)) private var people: [Person]
  @Shared(.currentPersonID) private var currentPersonIDString
  let items: [WhatsOnItem]
  var body: some View {
    List(items) { item in
      NavigationLink { ListingDetailView(item: item) } label: {
        ListingRow(
          item: item,
          authorName: item.reaction.flatMap { reaction in people.first { $0.id == reaction.authorID }?.displayName },
          isCurrentPerson: item.reaction?.authorID == UUID(uuidString: currentPersonIDString)
        )
      }
    }
      .navigationTitle("Passed")
  }
}

private extension Calendar {
  static var newYork: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }
}

private func nyDate(_ date: Date) -> String {
  let formatter = DateFormatter()
  formatter.timeZone = Calendar.newYork.timeZone
  formatter.dateStyle = .medium
  formatter.timeStyle = .none
  return formatter.string(from: date)
}
