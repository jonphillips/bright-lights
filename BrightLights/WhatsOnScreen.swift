import BrightLightsPlaces
import BrightLightsSchema
import CalendarKit
import CalendarKitEventKit
import Dependencies
import Sharing
import SQLiteData
import SwiftUI

/// What a Possible Bookings row opens. The value is kept, so a listing that leaves the rows stays on screen.
private enum BookingDestination: Identifiable, Hashable {
  case place(Place)
  case listing(WhatsOnItem)

  var id: String {
    switch self {
    case let .place(place): "place:\(place.id)"
    case let .listing(item): "listing:\(item.id)"
    }
  }

  static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
  func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct WhatsOnScreen: View {
  @Binding var filter: WhatsOnFilter
  @FetchAll(Listing.none) private var listings: [Listing]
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
  @State private var showAllOutsideVisits = false
  @State private var showingPassed = false
  @State private var destination: BookingDestination?
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase
  @Dependency(\.calendarReader) private var calendarReader
  @Shared(.appStorage("brightLightsMyNewYorkCalendar")) private var myNewYorkCalendarID = ""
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
    Dictionary((listings + runs).map { ($0.id, $0) }, uniquingKeysWith: { current, _ in current })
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
        ToolbarItem(placement: .primaryAction) {
          Menu {
            Toggle("Show everything", isOn: $showEverything)
            if projection.passedCount > 0 {
              Button("Passed (\(projection.passedCount))") { showingPassed = true }
            }
          } label: { Label("More", systemImage: "ellipsis") }
        }
      }
      .navigationDestination(item: $destination) { destination in
        switch destination {
        case let .place(place): PlaceDetailView(place: place)
        case let .listing(item): ListingDetailView(item: item)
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
      }) { event in
        BookingEventEditor(event: event, calendarID: myNewYorkCalendarID) { selectedBookingEvent = nil }
      }
      #endif
  }

  private var passedItems: [WhatsOnItem] { projection.passedItems }

  private func readBookingEvents(_ waiting: [ComingUpBookings.Waiting]) {
    guard calendarReader.hasFullAccess(), let last = waiting.map(\.opensAt).max() else {
      calendarEvents = []
      return
    }
    let interval = DateInterval(start: dateNow, end: max(dateNow, last).addingTimeInterval(1))
    let ids = Set(calendarReader.calendars().map(\.id))
    calendarEvents = ids.isEmpty ? [] : ((try? calendarReader.events(interval, ids)) ?? [])
  }

  /// The booking reminder's place in the calendar: there, or one tap from it.
  @ViewBuilder
  private func calendarControl(_ event: AppEvent?) -> some View {
    if let event, event.start > dateNow {
      if ComingUpBookings.isOnCalendar(event, among: calendarEvents) {
        Image(systemName: "calendar.badge.checkmark").font(.title3).foregroundStyle(.secondary)
          .accessibilityLabel("On your calendar")
      } else {
        #if os(iOS)
        Button { selectedBookingEvent = event } label: {
          Label("Add to Calendar", systemImage: "calendar.badge.plus").labelStyle(.iconOnly).font(.title3)
        }
        .buttonStyle(.borderless)
        #endif
      }
    }
  }

  @ViewBuilder
  private func bookButton(_ place: Place) -> some View {
    if let url = place.facts.bookingURL.flatMap(URL.init(string:)) {
      Button("Book") { openURL(url) }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
    }
  }

  private func pin(for table: TableTry) -> StayPlanItem? {
    stayPlanItems.first { $0.stayID == table.stay.id && $0.placeID == table.place.id }
  }

  @ViewBuilder
  private func openNowRow(_ row: PossibleBookings.OpenNow) -> some View {
    switch row {
    case let .pin(opening):
      BookingRow(tile: .now, name: opening.place.name, detail: BookingRowText.openNow(opening),
        open: { destination = .place(opening.place) }, answers: {}, control: { bookButton(opening.place) })
      .tableActions(place: opening.place, stay: opening.stay, pin: opening.planItem, model: tableModel)
    case let .table(table):
      let pin = pin(for: table)
      BookingRow(tile: .now, name: table.place.name, detail: BookingRowText.openNow(table, now: bookingClock),
        open: { destination = .place(table.place) },
        answers: { ComingUpTableActions(table: table, pin: pin, model: tableModel) },
        control: { bookButton(table.place) })
      .tableActions(place: table.place, stay: table.stay, pin: pin, model: tableModel)
    }
  }

  @ViewBuilder
  private func openingRow(_ row: PossibleBookings.Opening) -> some View {
    switch row {
    case let .pin(opening):
      BookingRow(tile: .on(opening.opensAt), name: opening.place.name, detail: BookingRowText.opening(opening),
        open: { destination = .place(opening.place) }, answers: {},
        control: { calendarControl(BookingCalendarPlan.event(for: opening)) })
      .tableActions(place: opening.place, stay: opening.stay, pin: opening.planItem, model: tableModel)
    case let .table(table, opensAt):
      // A waiting row keeps its answers in the swipe and the menu (ADR-0025 Amendment 1 D2).
      BookingRow(tile: .on(opensAt), name: table.place.name,
        detail: BookingRowText.opening(table, now: bookingClock) ?? "",
        open: { destination = .place(table.place) }, answers: {},
        control: { calendarControl(BookingCalendarPlan.event(for: table, opensAt: opensAt, now: bookingClock)) })
      .tableActions(place: table.place, stay: table.stay, pin: pin(for: table), model: tableModel)
    case let .sale(item, onSaleAt):
      BookingRow(tile: .on(onSaleAt), name: item.listing.title,
        detail: BookingRowText.onSale(onSaleAt, venue: item.sourceName),
        open: { destination = .listing(item) }, answers: {}, control: {})
    }
  }

  @ViewBuilder
  private func closingRow(_ row: PossibleBookings.Closing) -> some View {
    switch row {
    case let .run(item, closesAt, visits):
      BookingRow(tile: .on(closesAt), name: item.listing.title,
        detail: BookingRowText.closing(venue: item.sourceName, visitsBefore: visits),
        open: { destination = .listing(item) }, answers: {}, control: {})
    case let .place(place, endsOn, visits):
      BookingRow(tile: .on(endsOn), name: place.name,
        detail: BookingRowText.closing(venue: nil, visitsBefore: visits, ends: "ends"),
        open: { destination = .place(place) }, answers: {}, control: {})
    }
  }

  private func comingUpContent(projection: WhatsOnProjection, openings: StayOpenings) -> some View {
    let bookings = ComingUpBookings(openings, now: bookingClock)
    let rows = PossibleBookings(bookings, deadlines: projection.deadlines, outsideVisits: projection.outsideVisits,
      now: bookingClock)
    return List {
      if !rows.openNow.isEmpty {
        Section("Open now") { ForEach(rows.openNow) { openNowRow($0) } }
      }
      if !rows.opening.isEmpty {
        Section("Opening") { ForEach(rows.opening) { openingRow($0) } }
      }
      if !rows.closing.isEmpty {
        Section("Closing") { ForEach(rows.closing) { closingRow($0) } }
      }
      if !rows.outsideVisits.isEmpty {
        Section("Not during a visit") {
          ForEach(Array(rows.outsideVisits.prefix(showAllOutsideVisits ? .max : 6))) { item in
            BookingRow(tile: .on(item.listing.closesAt.flatMap { item.listing.startsAt <= bookingClock ? $0 : nil } ?? item.listing.startsAt),
              name: item.listing.title,
              detail: BookingRowText.outsideVisit(item, stays: stays, now: bookingClock),
              open: { destination = .listing(item) }, answers: {}, control: {})
              .modifier(ListingActions(item: item))
          }
          if rows.outsideVisits.count > 6 && !showAllOutsideVisits {
            Button("Show all \(rows.outsideVisits.count)") { showAllOutsideVisits = true }
          }
        }
      }
      if rows.isEmpty {
        ContentUnavailableView("Nothing to do in the next 60 days", systemImage: "checklist")
      }
      if showEverything {
        ForEach(projection.showEverythingByWeek) { group in
          Section(group.title) {
            itemRows(projection.filtered(group.days.flatMap(\.items), by: filter), projection: projection)
          }
        }
      }
    }
  }

  private func itemRows(_ items: [WhatsOnItem], projection: WhatsOnProjection) -> some View {
    ForEach(projection.filtered(items, by: filter)) { item in
      InteractiveListingRow(item: item)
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
