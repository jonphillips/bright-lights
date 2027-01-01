import BrightLightsSchema
import BrightLightsPlaces
import Dependencies
import CalendarKit
import CalendarKitEventKit
import EventKit
import MapKit
import SQLiteData
import Sharing
import SwiftUI
#if os(iOS)
  import EventKitUI
  import UIKit
#endif
#if os(macOS)
  import AppKit
#endif

struct StayPlanView: View {
  enum WhileHere: Equatable {
    case current(title: String)
    case next(title: String, daysUntil: Int)

    var title: String {
      switch self {
      case let .current(title), let .next(title, _): title
      }
    }
  }
  let initialStay: Stay
  let whileHere: WhileHere?
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays: [Stay]
  @FetchAll private var households: [Household]
  @FetchAll private var people: [Person]
  @FetchAll private var places: [Place]
  @FetchAll private var planItems: [StayPlanItem]
  @FetchAll private var tableOutcomes: [TableOutcome]
  @FetchAll private var visits: [PlaceVisit]
  @FetchAll private var facets: [PlaceFacet]
  @FetchAll private var labels: [PlaceLabel]
  @FetchAll private var labelAssignments: [PlaceLabelAssignment]
  @FetchAll private var placeLists: [PlaceList]
  @FetchAll private var listEntries: [PlaceListEntry]
  @FetchAll(Listing.canonical) private var listings: [Listing]
  @FetchAll(Source.active.order(by: \.name)) private var sources: [Source]
  /// Every source, duplicates and retired ones too: a recap tells a listing from its taste record by its source.
  @FetchAll private var recapSources: [Source]
  @FetchAll private var reactions: [Reaction]
  @FetchAll private var tasteRecords: [TasteRecord]
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var dateNow
  @Dependency(\.calendarReader) private var calendarReader
  @Shared(.currentPersonID) private var currentPersonIDString
  @Shared(.appStorage("brightLightsReadCalendar")) private var readCalendarID = ""
  @Shared(.appStorage("brightLightsMyNewYorkCalendar")) private var newYorkCalendarID = ""
  @Shared(.appStorage("brightLightsCalendarDismissals")) private var dismissalData = "{}"
  @State private var errandsModel = StayErrandsModel()
  @State private var tableModel = TableActionsModel()
  @State private var editingPin: StayPlanPlace?
  @State private var visitingPlace: StayPlanPlace?
  @State private var visitingReservation: ReservationVisit?
  @State private var addingVenue: VenueToAdd?
  @State private var showingMoveConfirmation = false
  @State private var errorMessage: String?
  @State private var calendarPair = PairedCalendarRead(shared: .unavailable(.noCalendarChosen), newYork: .unavailable(.noCalendarChosen))
  private var calendarRead: CalendarRead { calendarPair.all }
  @State private var selectedCalendarEvent: CalendarObservedEvent?
  @State private var selectedPin: StayTripMap.Pin.Target?
  @State private var openedPlaceID: UUID?
  @State private var selectedDay: Int?
  /// The day a tile just asked for, cleared once the list has scrolled there.
  @State private var dayToScrollTo: Date?
  @State private var listHeight: CGFloat = 0
  @ScaledMetric private var dayHeaderHeight: CGFloat = 40
  @State private var showingMap = false
  @State private var mapCamera: MapCameraPosition = .region(PlacesView.initialMapRegion)
  @State private var mapSize: CGSize = .zero
  @State private var lastFraming: (pins: [StayTripMap.Pin], includingApartment: Bool)?

  init(stay: Stay, whileHere: WhileHere? = nil) { initialStay = stay; self.whileHere = whileHere }

  private var stay: Stay { stays.first(where: { $0.id == initialStay.id }) ?? initialStay }
  private var quickAddDefaultDueDate: Date {
    let calendar = Calendar.newYork
    let today = calendar.startOfDay(for: dateNow)
    let days = stay.dayRange(calendar: calendar)
    return days.contains(today) ? today : days.lowerBound
  }

  private func makeProjection() -> StayPlanProjection {
    StayPlanProjection(
      stay: stay, stays: stays, places: places, planItems: planItems, visits: visits,
      listings: listings, sources: sources, reactions: reactions, now: dateNow, calendar: .newYork
    )
  }

  private func makeCalendarProjection(_ plan: StayPlanProjection) -> StayCalendarProjection {
    StayCalendarProjection(
      read: calendarRead, stay: stay, plan: plan, places: places, listings: listings, sources: sources,
      reactions: reactions, dismissed: Set(readDismissals().keys), calendar: .newYork
    )
  }

  private func makeRecap(isEnded: Bool) -> StayRecap {
    let today = Calendar.newYork.startOfDay(for: dateNow)
    let through = projectionEnd < today ? projectionEnd : calendarDayBefore(today)
    return StayRecap.make(
      stay: stay, listings: listings, reactions: reactions, tasteRecords: tasteRecords, sources: recapSources, visits: visits, places: places,
      facets: facets, labels: labels, assignments: labelAssignments, lists: placeLists, entries: listEntries,
      through: isEnded ? nil : through, calendar: .newYork
    )
  }

  private var projectionEnd: Date { stay.dayRange(calendar: .newYork).upperBound }

  private func calendarDayBefore(_ date: Date) -> Date {
    Calendar.newYork.date(byAdding: .day, value: -1, to: date) ?? date
  }

  var body: some View {
    let projection = makeProjection()
    let calendarProjection = makeCalendarProjection(projection)
    let recap = makeRecap(isEnded: projection.isEnded)
    let pins = StayTripMap.pins(plan: projection, calendar: calendarProjection, places: places, sources: sources)
    let card = makeCard(projection, calendarProjection)
    let chooseDay: (Int?) -> Void = { day in
      selectedDay = day
      dayToScrollTo = day.map { projection.days[$0].date }
      framePins(pins.filter { day == nil || $0.dayIndex == day }, includingApartment: day == nil)
    }
    Group {
      if horizontalSizeClass != .compact {
        HStack(spacing: 0) {
          // The card stays put above the list, so another day is always one tap away.
          VStack(spacing: 0) {
            stayCard(card, showsTitle: true, chooseDay: chooseDay)
              .padding(.horizontal, 16)
              .padding(.vertical, 8)
            tripList(projection, calendarProjection, recap: recap, pins: pins)
          }
          .frame(width: 430)
          .background(listBackground)
          tripMap(pins: pins, days: projection.days, calendar: calendarProjection)
            .ignoresSafeArea(.container, edges: .top)
        }
      } else if showingMap {
        VStack(spacing: 0) {
          stayCard(card, showsTitle: false, chooseDay: chooseDay)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
          tripMap(pins: pins, days: projection.days, calendar: calendarProjection)
        }
      } else {
        tripList(projection, calendarProjection, recap: recap, pins: pins) {
          Section {
            stayCard(card, showsTitle: true, chooseDay: chooseDay)
              .listRowInsets(EdgeInsets())
              .listRowBackground(Color.clear)
          }
        }
      }
    }
    .onAppear { framePins(pins, includingApartment: true) }
    .onChange(of: pins.map(\.id)) { _, _ in framePins(pins, includingApartment: selectedDay == nil) }
    .onChange(of: apartment) { _, _ in
      if selectedDay == nil && selectedPin == nil { framePins(pins, includingApartment: true) }
    }
    .toolbar {
      if horizontalSizeClass == .compact {
        ToolbarItem { Button(showingMap ? "List" : "Map", systemImage: showingMap ? "list.bullet" : "map") { showingMap.toggle() } }
      }
    }
    .navigationTitle(whileHere?.title ?? StayWindows.title(stay, calendar: .newYork))
    // The card is the title on the iPad. The navigation title stays for the back button and VoiceOver.
    .toolbar(removing: horizontalSizeClass != .compact ? .title : nil)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .navigationDestination(item: $openedPlaceID) { id in
      if let place = places.first(where: { $0.id == id }) { PlaceDetailView(place: place) }
    }
    .task(id: errandsModel.selectedListID) { await errandsModel.task() }
    .task(id: [readCalendarID, newYorkCalendarID]) { await readStayCalendar() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await errandsModel.task(); await readStayCalendar() } }
    }
    .onChange(of: stay.id) { Task { await readStayCalendar() } }
    #if os(iOS)
      .sheet(item: $selectedCalendarEvent) { event in CalendarEventDetail(event: event) }
    #endif
    .sheet(item: $errandsModel.destination) { destination in
      switch destination {
      case .remindersListPicker:
        RemindersListPicker(lists: errandsModel.lists) { errandsModel.listSelected($0) }
      case .quickAdd:
        QuickAddErrandView(initialDueDate: quickAddDefaultDueDate) { title, dueDate in
          Task { await errandsModel.errandAdded(title: title, dueDate: dueDate) }
        }
      }
    }
    .tableActionsPresentation(tableModel)
    .sheet(item: $editingPin) { planned in
      NavigationStack {
        AddPlaceToStayView(place: planned.place, editing: stay, day: planned.day, meal: planned.item.meal)
      }
    }
    .sheet(item: $visitingPlace) { planned in
      NavigationStack {
        LogPlaceVisitView(
          place: planned.place, initialDay: planned.day ?? stay.clampedDay(dateNow, calendar: .newYork),
          initialMeal: planned.item.meal
        ) {
          logVisit(planned.place, day: $0, meal: $1, note: $2, verdict: $3)
        }
      }
    }
    .sheet(item: $visitingReservation) { reservation in
      NavigationStack {
        LogPlaceVisitView(place: reservation.place, initialDay: reservation.day,
          initialMeal: StayCalendarProjection.meal(for: reservation.event.event.temporal, calendar: .newYork)) {
          logVisit(reservation.place, day: $0, meal: $1, note: $2, verdict: $3, pinFirst: true)
        }
      }
    }
    .sheet(item: $addingVenue) { venue in
      NavigationStack {
        AddPlaceView(householdID: stay.householdID, initialQuery: venue.name)
      }
    }
    .confirmationDialog(
      "Move these places to \(projection.nextStay.map(stayTitle) ?? "the next stay")?",
      isPresented: $showingMoveConfirmation,
      titleVisibility: .visible
    ) {
      Button("Move \(projection.didntGetTo.count) places", systemImage: "arrow.right") { moveNotGotTo() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("The original plan stays as history. Places already visited during this stay won't move.")
    }
    .alert("Stay plan", isPresented: Binding(
      get: { errandsModel.errorMessage != nil || errorMessage != nil },
      set: { if !$0 { errandsModel.errorMessage = nil; errorMessage = nil } }
    )) {
      Button("OK", role: .cancel) { errandsModel.errorMessage = nil; errorMessage = nil }
    } message: { Text(errandsModel.errorMessage ?? errorMessage ?? "") }
  }

  private struct Card {
    let title: String
    let line: String
    let tiles: [StayCard.Tile]
  }

  private func makeCard(_ projection: StayPlanProjection, _ calendarProjection: StayCalendarProjection) -> Card {
    let days = StayGlance.days(
      plan: projection, calendar: calendarProjection, newYork: .newYork, places: places, outcomes: tableOutcomes)
    let today = Calendar.newYork.startOfDay(for: dateNow)
    return Card(
      title: StayWindows.title(stay, calendar: .newYork),
      line: StayTripLine.text(stay: stay, nights: NightCount(days: days, stay: stay), now: dateNow),
      tiles: days.map { StayCard.Tile(date: $0.date, isLit: $0.isLit, isToday: $0.date == today) }
    )
  }

  private func stayCard(_ card: Card, showsTitle: Bool, chooseDay: @escaping (Int?) -> Void) -> StayCard {
    let isNext = if case .next = whileHere { true } else { false }
    return StayCard(
      title: showsTitle ? card.title : nil, line: card.line,
      titleIdentifier: isNext ? "while-here-next-stay" : nil,
      tiles: card.tiles, selectedDay: selectedDay, select: chooseDay
    )
  }

  private var listBackground: Color {
    #if os(iOS)
      Color(uiColor: .systemGroupedBackground)
    #else
      Color(nsColor: .windowBackgroundColor)
    #endif
  }

  private func tripList(
    _ projection: StayPlanProjection, _ calendarProjection: StayCalendarProjection, recap: StayRecap,
    pins: [StayTripMap.Pin], @ViewBuilder top: () -> some View = { EmptyView() }
  ) -> some View {
    let topContent = top()
    // The reader holds the list alone, so that it can reach a day the list has not yet built.
    return ScrollViewReader { proxy in
      List {
        topContent
        if projection.isEnded, !recap.isEmpty { recapSection(recap, title: "Recap") }
        ForEach(projection.days) { day in
          daySection(day, projection: projection, calendar: calendarProjection, pins: pins)
        }
        if let extraDay = projection.extraDay {
          Section {
            ForEach(extraDay.items) { optionRow($0) }
          } header: {
            TripSectionHeader("If you stay through \(extraDay.date.formatted(Date.FormatStyle(timeZone: Calendar.newYork.timeZone).weekday(.abbreviated).month(.abbreviated).day()))")
          }
        }
        if !projection.running.isEmpty {
          Section {
            ForEach(projection.running) { InteractiveListingRow(item: $0, showsGettingHome: true) }
          } header: {
            TripSectionHeader("On all week")
          }
        }
        thisStaySection(projection, pins: pins)
        StayTableSection(
          stay: stay, places: places, planItems: planItems, outcomes: tableOutcomes, now: dateNow,
          model: tableModel
        )
        if !projection.onOnlyNow.isEmpty { onOnlyNowSection(projection.onOnlyNow) }
        if !projection.isEnded, !recap.isEmpty { recapSection(recap, title: "So far") }
        if projection.isEnded, !projection.didntGetTo.isEmpty { didntGetToSection(projection) }
      }
      .contentMargins(.top, 8, for: .scrollContent)
      // A list scrolls a section's first row to the top, never its header. This padding, one header
      // tall, keeps a shown day's title in view, and is there only while a day is being shown.
      .safeAreaPadding(.top, showsADay ? dayHeaderHeight : 0)
      // While a day is chosen, leave room below the list so even a short last day reaches the top.
      .contentMargins(.bottom, selectedDay == nil ? 0 : max(0, listHeight - 4 * dayHeaderHeight), for: .scrollContent)
      .onGeometryChange(for: CGFloat.self, of: \.size.height) { listHeight = $0 }
      .onChange(of: selectedPin) { _, target in
        guard let target else { return }
        // An all-day event is in its day's header, so its pin scrolls to the day.
        if let day = allDayEventDay(target, in: calendarProjection) {
          dayToScrollTo = day
        } else {
          proxy.scrollTo(target, anchor: .center)
        }
      }
      .onAppear {
        if case .current = whileHere, selectedDay == nil { dayToScrollTo = Calendar.newYork.startOfDay(for: dateNow) }
      }
      // A task, not `onChange`: it runs after the update that makes the room below the list. It also
      // runs each time the list comes back from a detail, so the day is cleared once it's used.
      .task(id: dayToScrollTo) {
        guard let day = dayToScrollTo else { return }
        proxy.scrollTo(day, anchor: .top)
        dayToScrollTo = nil
      }
    }
  }

  /// A day picked on the card, or today during a stay, is scrolled to the top of the list.
  private var showsADay: Bool {
    if case .current = whileHere { return true }
    return selectedDay != nil
  }

  private func allDayEventDay(_ target: StayTripMap.Pin.Target, in calendar: StayCalendarProjection) -> Date? {
    guard case let .event(id) = target else { return nil }
    return calendar.days.first { day in day.events.contains { $0.id == id && $0.isAllDay } }?.date
  }

  @ViewBuilder
  private func daySection(
    _ day: StayPlanDay, projection: StayPlanProjection, calendar calendarProjection: StayCalendarProjection,
    pins: [StayTripMap.Pin]
  ) -> some View {
    let dayErrands = errandsModel.errands(on: day.date, during: stay, among: stays, now: dateNow)
    let calendarDay = calendarProjection.days.first { $0.date == day.date }
    let timeline = StayCalendarProjection.timelineRows(
      calendarEvents: calendarDay?.events ?? [], bookings: day.bookings, places: day.places, allPlaces: places,
      on: day.date, calendar: .newYork
    )
    let unmealedPlaces = StayCalendarProjection.unmealedPlaces(day.places, timeline: timeline)
    let matchedDayListingIDs = Set(calendarDay?.events.compactMap(\.matchedListingID) ?? [])
    let options = day.options.filter { !matchedDayListingIDs.contains($0.id) }
    // All-day events are the header's, matched to a place or not. A pinned place keeps its own row.
    let allDay = timeline.compactMap { row -> StayCalendarProjection.Row? in
      switch row {
      case let .calendar(event), let .reservation(event, _): event.isAllDay ? event : nil
      case let .place(_, event): event.flatMap { $0.isAllDay ? $0 : nil }
      case .booking: nil
      }
    }
    let rows = timeline.compactMap { row -> StayCalendarProjection.TimelineRow? in
      switch row {
      case let .calendar(event), let .reservation(event, _): event.isAllDay ? nil : row
      case let .place(planned, event): event?.isAllDay == true ? .place(planned, event: nil) : row
      case .booking: row
      }
    }
    let isFirst = day.id == projection.days.first?.id
    let problems = isFirst ? calendarProblems(calendarProjection) : []
    let hasRows = !problems.isEmpty || !rows.isEmpty || !dayErrands.isEmpty || !unmealedPlaces.isEmpty || !options.isEmpty
    let isEmpty = !hasRows && allDay.isEmpty
    let header = TripSectionHeader(
      title: TripText.dayHeading(
        day.date, isFirst: isFirst, isToday: day.date == Calendar.newYork.startOfDay(for: dateNow)),
      isQuiet: isEmpty
    ) {
      if !allDay.isEmpty {
        TripAllDayEvents(
          rows: allDay,
          open: { openAllDay($0, on: day, pins: pins) },
          opensCalendar: { allDayTarget($0, on: day, pins: pins) == nil && $0.matchedPlaceID == nil },
          openInCalendar: { openCalendarEvent($0.event) },
          logVisit: { row in
            guard let place = unpinnedPlace(row, on: day) else { return nil }
            return { visitingReservation = ReservationVisit(place: place, day: day.date, event: row) }
          },
          markBooked: markBooked, addPlace: { addingVenue = VenueToAdd(name: $0) },
          dismiss: { dismiss($0.event) })
      } else if isEmpty, knowsCalendar(calendarProjection) {
        Text("Nothing planned")
      }
    }
    Group {
      if hasRows {
        Section {
          ForEach(problems, id: \.self) { problem in
            Text(problem).font(.subheadline).foregroundStyle(.secondary)
          }
          ForEach(rows) { item in
            timelineRow(item, day: day, pins: pins)
          }
          ForEach(dayErrands) { errand in errandRow(errand) }
          ForEach(unmealedPlaces) { planned in mapPlaceRow(planned, pins: pins) }
          ForEach(options) { optionRow($0) }
        } header: {
          header
        }
      } else {
        // A day with no rows draws its header as one, so that the list can still scroll to it.
        Section {
          header
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
      }
    }
    .id(day.date)
    .accessibilityIdentifier("stay-plan-day-\(Int(day.date.timeIntervalSince1970))")
  }

  private func calendarProblems(_ calendarProjection: StayCalendarProjection) -> [String] {
    #if os(iOS)
      if !calendarPair.problems.isEmpty { return calendarPair.problems }
      return calendarProjection.unavailable.map { [StayCalendarProjection.unavailableMessage(for: $0)] } ?? []
    #else
      return []
    #endif
  }

  /// Without the calendar, an empty day can't say nothing is planned.
  private func knowsCalendar(_ calendarProjection: StayCalendarProjection) -> Bool {
    #if os(iOS)
      calendarProjection.unavailable == nil
    #else
      true
    #endif
  }

  @ViewBuilder
  private func timelineRow(
    _ item: StayCalendarProjection.TimelineRow, day: StayPlanDay, pins: [StayTripMap.Pin]
  ) -> some View {
    switch item {
    case let .calendar(row):
      let eventTarget = StayTripMap.Pin.Target.event(row.id)
      let rowSelectsPin = horizontalSizeClass != .compact && pins.contains { $0.target == eventTarget }
      CalendarEventRow(
        row: row, tintHex: calendarPair.color(for: row.event),
        isBooked: StayGlance.lights(row),
        openEvent: { openEvent(row, pins: pins) },
        openInCalendar: rowSelectsPin ? { openCalendarEvent(row.event) } : nil, markBooked: markBooked,
        addPlace: { addingVenue = VenueToAdd(name: $0) }, dismiss: { dismiss(row.event) }
      )
      .id(eventTarget)
      .listRowBackground(selectedPin == eventTarget ? Color.accentColor.opacity(0.08) : nil)
    case let .booking(item, event):
      bookingRow(item, event: event)
    case let .place(planned, event):
      mapPlaceRow(planned, event: event, pins: pins)
    case let .reservation(row, place):
      let target = StayTripMap.Pin.Target.event(row.id)
      ReservationRow(row: row, place: place, tintHex: calendarPair.color(for: row.event),
        selected: selectedPin == target,
        select: horizontalSizeClass != .compact ? { selectPin(target, pins: pins) } : nil,
        openPlace: { openedPlaceID = place.id },
        showsLogVisit: isOnOrAfter(day.date),
        logVisit: { visitingReservation = ReservationVisit(place: place, day: day.date, event: row) },
        dismiss: { dismiss(row.event) }, openCalendar: { openCalendarEvent(row.event) })
      .id(target)
      .listRowBackground(selectedPin == target ? Color.accentColor.opacity(0.08) : nil)
    }
  }

  private func bookingRow(_ item: WhatsOnItem, event: StayCalendarProjection.Row?) -> some View {
    let time: Date? = if case .day = item.listing.time { event?.start } else { item.listing.startsAt }
    let target = event.map { StayTripMap.Pin.Target.event($0.id) } ?? .event("booking|\(item.listing.id)")
    return NavigationLink { ListingDetailView(item: item) } label: {
      TripListingRow(
        item: item, time: time, isBooked: true,
        calendarTint: event.map { Color(hexRGB: calendarPair.color(for: $0.event)) ?? .secondary }
      )
    }
    .modifier(TripLinkRow())
    .contextMenu {
      if let event {
        Button("Open in Calendar", systemImage: "arrow.up.forward.app") { openCalendarEvent(event.event) }
        Button("Not this", systemImage: "xmark") { dismiss(event.event) }
      }
    }
    .id(target)
    .listRowBackground(selectedPin == target ? Color.accentColor.opacity(0.08) : nil)
  }

  private func optionRow(_ item: WhatsOnItem) -> some View {
    let time: Date? = if case .day = item.listing.time { nil } else { item.listing.startsAt }
    let interested = item.reaction.flatMap { reaction -> String? in
      guard reaction.kind == .interested else { return nil }
      return Reaction.attributedTitle(
        kind: reaction.kind, authorName: people.first { $0.id == reaction.authorID }?.displayName,
        isCurrentPerson: reaction.authorID == UUID(uuidString: currentPersonIDString))
    }
    return NavigationLink { ListingDetailView(item: item) } label: {
      TripListingRow(item: item, time: time, interested: interested)
    }
    .modifier(TripLinkRow())
    .modifier(ListingActions(item: item))
  }

  private func thisStaySection(_ projection: StayPlanProjection, pins: [StayTripMap.Pin]) -> some View {
    Section {
      let undatedErrands = errandsModel.undatedErrands(for: stay, among: stays, now: dateNow)
      ForEach(undatedErrands) { errand in errandRow(errand) }
      if projection.thisStay.isEmpty && undatedErrands.isEmpty {
        Text("No places pinned yet").foregroundStyle(.secondary)
      } else {
        ForEach(projection.thisStay) { planned in mapPlaceRow(planned, pins: pins) }
      }
      if errandsModel.access != .unavailable {
        if errandsModel.shouldOfferSetup {
          Button("Set up errands", systemImage: "checklist") {
            Task { await errandsModel.setupButtonTapped() }
          }
        } else {
          Button("Add errand", systemImage: "plus") { errandsModel.addButtonTapped() }
        }
      }
    } header: {
      TripSectionHeader("This stay")
    } footer: {
      if let listName = errandsModel.selectedListName {
        Text("Errands from Reminders · \(listName)")
      }
    }
  }

  private func onOnlyNowSection(_ offers: [StayPlanSeasonalOffer]) -> some View {
    Section {
      ForEach(offers) { offer in
        HStack(spacing: 12) {
          NavigationLink { PlaceDetailView(place: offer.place) } label: {
            VStack(alignment: .leading, spacing: 3) {
              Text(offer.place.name)
              Text(offer.endsOn.map { "Ends \(nyDate($0))" } ?? "In season")
                .font(.caption).foregroundStyle(.secondary)
            }
          }
          Spacer()
          Button("Pin") { pin(offer.place, day: nil, meal: nil) }
            .buttonStyle(.bordered)
        }
      }
    } header: {
      TripSectionHeader("On only now")
    }
  }

  private func didntGetToSection(_ projection: StayPlanProjection) -> some View {
    Section {
      ForEach(projection.didntGetTo) { planned in
        NavigationLink { PlaceDetailView(place: planned.place) } label: {
          Text(planned.place.name)
        }
      }
      if projection.nextStay != nil {
        Button("Move them to next stay…", systemImage: "arrow.right") { showingMoveConfirmation = true }
      } else {
        Text("Add another stay to move these places forward.").font(.caption).foregroundStyle(.secondary)
      }
    } header: {
      TripSectionHeader("Didn't get to")
    }
  }

  private func recapSection(_ recap: StayRecap, title: String) -> some View {
    Section {
      Text(recap.headline).font(.headline)
      ForEach(recap.shows) { show in
        if let listing = show.listing {
          NavigationLink { ListingDetailView(item: recapListingItem(listing)) } label: {
            Label(show.title, systemImage: "music.note")
          }
        } else {
          Label(show.title, systemImage: "music.note")
        }
      }
      ForEach(recap.places) { summary in
        NavigationLink { PlaceDetailView(place: summary.place) } label: {
          VStack(alignment: .leading, spacing: 3) {
            Text(summary.place.name)
            let details = [summary.isNew ? "New" : nil,
              summary.regularVisitNumber.map(ordinalVisit),
              summary.meals.sorted { $0.rawValue < $1.rawValue }.map(\.title).joined(separator: ", ")].compactMap { $0 }
            if !details.isEmpty { Text(details.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
          }
        }
      }
      ForEach(recap.newNeighborhoods) { label in Text("New neighborhood: \(label.name)") }
      ForEach(recap.newCuisines) { label in Text("New cuisine: \(label.name)") }
      ForEach(recap.listProgress) { progress in
        Text("\(progress.list.shortName ?? progress.list.title): \(progress.before) → \(progress.after)")
      }
      ForEach(recap.gotAway) { item in
        if let listing = item.listing {
          NavigationLink { ListingDetailView(item: recapListingItem(listing)) } label: {
            Label("Got away: \(item.title)", systemImage: "bookmark")
          }
        } else {
          Label("Got away: \(item.title)", systemImage: "bookmark")
        }
      }
    } header: {
      TripSectionHeader(title)
    }
  }

  private func recapListingItem(_ listing: Listing) -> WhatsOnItem {
    let reaction = WhatsOnProjection.latestReaction(in: reactions.filter { $0.listingID == listing.id })
    return WhatsOnItem(
      listing: listing.asAttending(reaction), sourceName: sources.first(where: { $0.id == listing.sourceID })?.name ?? "Unknown venue",
      reaction: reaction, badge: nil, originalListing: listing
    )
  }

  private func ordinalVisit(_ number: Int) -> String {
    let suffix: String
    switch number % 100 {
    case 11...13: suffix = "th"
    default:
      switch number % 10 {
      case 1: suffix = "st"
      case 2: suffix = "nd"
      case 3: suffix = "rd"
      default: suffix = "th"
      }
    }
    return "\(number)\(suffix) visit"
  }

  private func readStayCalendar() async {
    #if os(iOS)
      let start = CalendarCivilDate(stay.arrivesOn, calendar: .newYork)
      let range = stay.dayRange(calendar: .newYork)
      let count = Calendar.newYork.dateComponents([.day], from: range.lowerBound, to: range.upperBound).day.map { $0 + 1 } ?? 1
      guard let span = CalendarDaySpan(start: start, dayCount: count) else {
        calendarPair = PairedCalendarRead(shared: .unavailable(.failed("The requested calendar span is invalid.")), newYork: .unavailable(.failed("The requested calendar span is invalid."))); return
      }
      calendarPair = readCalendarPair(reader: calendarReader, sharedID: readCalendarID, newYorkID: newYorkCalendarID, span: span)
      pruneDismissals()
    #else
      calendarPair = PairedCalendarRead(shared: .unavailable(.noCalendarChosen), newYork: .unavailable(.noCalendarChosen))
    #endif
  }

  private func readDismissals() -> [String: Date] {
    StayCalendarProjection.readDismissals(from: dismissalData)
  }

  private func saveDismissals(_ values: [String: Date]) {
    guard let value = StayCalendarProjection.encodedDismissals(values) else { return }
    $dismissalData.withLock { $0 = value }
  }

  private func dismiss(_ event: CalendarObservedEvent) {
    var values = readDismissals()
    values[StayCalendarProjection.dismissalKey(for: event)] = dateNow
    saveDismissals(values)
  }

  private func pruneDismissals() {
    saveDismissals(StayCalendarProjection.prunedDismissals(readDismissals(), now: dateNow, calendar: .newYork))
  }

  private func markBooked(_ listingID: UUID, _ night: Date?) {
    guard listings.contains(where: { $0.id == listingID }) else { return }
    let reaction = Reaction(
      id: UUID(), listingID: listingID, kind: .booked,
      note: reactions.first(where: { $0.listingID == listingID })?.note,
      authorID: UUID(uuidString: currentPersonIDString), updatedAt: dateNow, attendsAt: night
    )
    Task {
      do { try await database.write { db in try Reaction.upsertForListing(reaction, in: db) } }
      catch { errorMessage = error.localizedDescription }
    }
  }

  private func openCalendarEvent(_ event: CalendarObservedEvent) {
    #if os(iOS)
      selectedCalendarEvent = event
    #elseif os(macOS)
      let start = event.temporal.startDate(in: Calendar.newYork.timeZone)
        .date(in: Calendar.newYork.timeZone) ?? event.startDate
      if let url = URL(string: "calshow:\(Int(start.timeIntervalSinceReferenceDate))") {
        NSWorkspace.shared.open(url)
      }
    #endif
  }

  @ViewBuilder
  private func errandRow(_ errand: StayErrand) -> some View {
    HStack(spacing: 10) {
      Button {
        Task {
          await errandsModel.errandCompleted(errand)
        }
      } label: {
        Image(systemName: "circle").foregroundStyle(.secondary)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Complete \(errand.title)")
      Button(errand.title) { openReminder(errand) }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .contextMenu {
      Button("Open in Reminders", systemImage: "arrow.up.forward.app") { openReminder(errand) }
      Button("Complete", systemImage: "checkmark") {
        Task { await errandsModel.errandCompleted(errand) }
      }
    }
  }

  private func openReminder(_ errand: StayErrand) {
    guard let url = URL(string: "x-apple-reminderkit://REMCDReminder/\(errand.id)") else { return }
    #if os(iOS)
      UIApplication.shared.open(url)
    #endif
  }

  private func mapPlaceRow(
    _ planned: StayPlanPlace, event: StayCalendarProjection.Row? = nil, pins: [StayTripMap.Pin]
  ) -> some View {
    let target = StayTripMap.Pin.Target.place(planned.place.id)
    let isBooked = StayGlance.isBooked(placeEvent: event, gotTable: isBooked(planned.place))
    return placeRow(planned, event: event, isBooked: isBooked,
      select: horizontalSizeClass != .compact ? { selectPin(target, pins: pins) } : nil)
      .id(target)
      .listRowBackground(selectedPin == target ? Color.accentColor.opacity(0.08) : nil)
  }

  /// A row's own tap: with a pin on the iPad it selects the pin, and otherwise it opens the event.
  private func openEvent(_ row: StayCalendarProjection.Row, pins: [StayTripMap.Pin]) {
    let target = StayTripMap.Pin.Target.event(row.id)
    if horizontalSizeClass != .compact && pins.contains(where: { $0.target == target }) {
      selectPin(target, pins: pins)
    } else {
      openCalendarEvent(row.event)
    }
  }

  /// The place a matched event names when it isn't pinned to the day, so the event stands for the visit.
  private func unpinnedPlace(_ row: StayCalendarProjection.Row, on day: StayPlanDay) -> Place? {
    guard let id = row.matchedPlaceID, !day.places.contains(where: { $0.place.id == id }) else { return nil }
    return places.first { $0.id == id }
  }

  /// The pin an all-day event's tap selects on the iPad, as its row's tap did.
  private func allDayTarget(
    _ row: StayCalendarProjection.Row, on day: StayPlanDay, pins: [StayTripMap.Pin]
  ) -> StayTripMap.Pin.Target? {
    guard horizontalSizeClass != .compact else { return nil }
    let pinned = day.places.first { $0.place.id == row.matchedPlaceID }
    let target: StayTripMap.Pin.Target = pinned.map { .place($0.place.id) } ?? .event(row.id)
    return pins.contains { $0.target == target } ? target : nil
  }

  private func openAllDay(_ row: StayCalendarProjection.Row, on day: StayPlanDay, pins: [StayTripMap.Pin]) {
    if let target = allDayTarget(row, on: day, pins: pins) {
      selectPin(target, pins: pins)
    } else if let id = row.matchedPlaceID {
      openedPlaceID = id
    } else {
      openCalendarEvent(row.event)
    }
  }

  private func selectPin(_ target: StayTripMap.Pin.Target, pins: [StayTripMap.Pin]) {
    guard let pin = pins.first(where: { $0.target == target }) else { return }
    selectedPin = target
    framePins([pin])
  }

  private var apartment: Household.Apartment? {
    households.first(where: { $0.id == stay.householdID })?.apartment
  }

  private func framePins(_ pins: [StayTripMap.Pin], includingApartment: Bool = false) {
    let home = includingApartment ? apartment : nil
    guard let region = PlaceMapFraming.region(latitudes: pins.map(\.latitude) + (home.map { [$0.latitude] } ?? []),
      longitudes: pins.map(\.longitude) + (home.map { [$0.longitude] } ?? [])) else { return }
    lastFraming = (pins, includingApartment)
    let fitted = PlaceMapFraming.fitted(region, width: mapSize.width, height: mapSize.height)
    mapCamera = .region(MKCoordinateRegion(
      center: CLLocationCoordinate2D(latitude: fitted.latitude, longitude: fitted.longitude),
      span: MKCoordinateSpan(latitudeDelta: fitted.latitudeDelta, longitudeDelta: fitted.longitudeDelta)))
  }

  private func tripMap(
    pins: [StayTripMap.Pin], days: [StayPlanDay], calendar: StayCalendarProjection
  ) -> some View {
    VStack(spacing: 0) {
      StayTripMapView(
        pins: pins, days: days, apartment: apartment, selectedPin: selectedPin, selectedDay: selectedDay,
        camera: $mapCamera, select: { selectPin($0, pins: pins) }
      )
      .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
        mapSize = size
        if !mapCamera.positionedByUser, let lastFraming {
          framePins(lastFraming.pins, includingApartment: lastFraming.includingApartment)
        }
      }
      .accessibilityIdentifier("stay-trip-map")
      if horizontalSizeClass == .compact, let selectedPin,
        let pin = pins.first(where: { $0.target == selectedPin }) {
        switch pin.target {
        case let .place(id):
          if let place = places.first(where: { $0.id == id }) {
            NavigationLink { PlaceDetailView(place: place) } label: { pinBar(pin, days: days) }
          }
        case let .event(id):
          if let row = calendar.days.flatMap(\.events).first(where: { $0.id == id }) {
            Button { openCalendarEvent(row.event) } label: { pinBar(pin, days: days) }
          } else if let item = pin.bookingItem {
            NavigationLink { ListingDetailView(item: item) } label: { pinBar(pin, days: days) }
          }
        }
      }
    }
  }

  private func pinBar(_ pin: StayTripMap.Pin, days: [StayPlanDay]) -> some View {
    HStack {
      VStack(alignment: .leading) {
        Text(pin.title).font(.headline)
        Text([pin.dayIndex.map { dayTitle(days[$0].date) } ?? "This stay", pin.time].compactMap { $0 }.joined(separator: " · "))
          .font(.subheadline).foregroundStyle(.secondary)
      }
      Spacer()
      Image(systemName: "chevron.right")
    }.padding().frame(maxWidth: .infinity, alignment: .leading).background(.bar)
  }

  private func placeRow(
    _ planned: StayPlanPlace, event: StayCalendarProjection.Row?, isBooked: Bool, select: (() -> Void)?
  ) -> some View {
    // From the day itself on, the button is on the row; before that it's in the row's menu (Amendment 6 D7).
    let showsLogVisit = isOnOrAfter(planned.day ?? stay.arrivesOn)
    return VisitRowLayout(stacks: dynamicTypeSize.isAccessibilitySize) {
      Button(action: select ?? { openedPlaceID = planned.place.id }) {
        placeRowLabel(planned, event: event, isBooked: isBooked)
      }
      .buttonStyle(.plain)
      .accessibilityHint(select == nil ? "" : "Selects the pin on the map")
      .accessibilityAddTraits(selectedPin == .place(planned.place.id) && select != nil ? .isSelected : [])
      if select != nil {
        VisitRowInfoButton(label: "Details for \(planned.place.name)") { openedPlaceID = planned.place.id }
      }
      if let visit = planned.visit {
        Button { openedPlaceID = planned.place.id } label: {
          Label("Went · \(visit.day.formatted(Date.FormatStyle(timeZone: Calendar.newYork.timeZone).weekday(.abbreviated)))\(visit.meal.map { " · \($0.title)" } ?? "")\(visitVerdict(planned.place).map { " · \($0)" } ?? "")",
            systemImage: "checkmark.circle.fill")
            .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
        }
        .buttonStyle(.plain)
      } else if showsLogVisit {
        Button("Log visit") { visitingPlace = planned }
          .buttonStyle(.bordered)
          .accessibilityLabel("Log visit to \(planned.place.name)")
      }
    }
    .visitRow { if let select { select() } else { openedPlaceID = planned.place.id } }
    .contextMenu {
      if !showsLogVisit && planned.visit == nil {
        Button("Log visit", systemImage: "checkmark.circle") { visitingPlace = planned }
      }
      if let event {
        Button("Open in Calendar", systemImage: "arrow.up.forward.app") { openCalendarEvent(event.event) }
        Button("Not this", systemImage: "xmark") { dismiss(event.event) }
      }
      if self.isBooked(planned.place) {
        Button("Not booked", systemImage: "arrow.uturn.backward") {
          Task { await tableModel.clearOutcomeButtonTapped(placeID: planned.place.id, stayID: stay.id) }
        }
      }
      Button("Change day or meal", systemImage: "pencil") { editingPin = planned }
      if planned.visit != nil {
        Button("Log another visit", systemImage: "plus") { visitingPlace = planned }
      }
      Button("Remove from stay", systemImage: "pin.slash", role: .destructive) { remove(planned) }
    }
  }

  private func placeRowLabel(
    _ planned: StayPlanPlace, event: StayCalendarProjection.Row?, isBooked: Bool
  ) -> some View {
    TripRow(
      time: event.flatMap { $0.isAllDay ? nil : $0.start }.map(TripText.time), title: planned.place.name,
      isBooked: isBooked,
      calendarTint: event.map { Color(hexRGB: calendarPair.color(for: $0.event)) ?? .secondary },
      detail: planned.item.meal?.title
    )
  }

  private func isOnOrAfter(_ day: Date) -> Bool {
    Calendar.newYork.startOfDay(for: dateNow) >= Calendar.newYork.startOfDay(for: day)
  }

  private func isBooked(_ place: Place) -> Bool {
    tableOutcomes.contains { $0.stayID == stay.id && $0.placeID == place.id && $0.outcome == .booked }
  }

  private func visitVerdict(_ place: Place) -> String? {
    guard case let .tried(verdict?) = place.standing else { return nil }
    return switch verdict {
    case .ourPlace: "Our place"
    case .wouldReturn: "Would return"
    case .onceWasEnough: "Once was enough"
    }
  }

  private func pin(_ place: Place, day: Date?, meal: Meal?) {
    let stayID = stay.id
    let placeID = place.id
    let authorID = UUID(uuidString: currentPersonIDString)
    let now = dateNow
    Task {
      do {
        try await database.write { db in
          guard try StayPlanOperations.pin(
            placeID: placeID, to: stayID, day: day, meal: meal, authorID: authorID, now: now, in: db
          ) != nil else { throw StayPlanError.placeOrStayUnavailable }
        }
      } catch { errorMessage = error.localizedDescription }
    }
  }

  private func remove(_ planned: StayPlanPlace) {
    let stayID = stay.id
    let placeID = planned.place.id
    Task {
      do { try await database.write { db in try StayPlanOperations.remove(placeID: placeID, from: stayID, in: db) } }
      catch { errorMessage = error.localizedDescription }
    }
  }

  private func logVisit(_ place: Place, day: Date, meal: Meal?, note: String, verdict: Verdict?, pinFirst: Bool = false) {
    let visit = PlaceVisit(
      id: UUID(), placeID: place.id, day: day, meal: meal, note: note.isEmpty ? nil : note,
      authorID: UUID(uuidString: currentPersonIDString), createdAt: dateNow
    )
    let stayID = stay.id
    let now = dateNow
    Task {
      do {
        try await database.write { db in
          if pinFirst {
            guard try StayPlanOperations.pin(placeID: place.id, to: stayID, day: day, meal: meal,
              authorID: visit.authorID, now: now, in: db) != nil else { throw StayPlanError.placeOrStayUnavailable }
          }
          try PlaceOperations.logVisit(visit, verdict: verdict, in: db)
        }
      } catch { errorMessage = error.localizedDescription }
    }
  }

  private func moveNotGotTo() {
    let stayID = stay.id
    let visitRows = visits
    let authorID = UUID(uuidString: currentPersonIDString)
    let now = dateNow
    Task {
      do {
        try await database.write { db in
          _ = try StayPlanOperations.moveNotGotToNextStay(from: stayID, visits: visitRows, authorID: authorID, now: now, in: db)
        }
      } catch { errorMessage = error.localizedDescription }
    }
  }

  private func dayTitle(_ date: Date) -> String {
    TripText.dayHeading(date, isFirst: false, isToday: date == Calendar.newYork.startOfDay(for: dateNow))
  }
}

private struct VenueToAdd: Identifiable {
  let name: String
  var id: String { name }
}

private struct ReservationVisit: Identifiable {
  let place: Place
  let day: Date
  let event: StayCalendarProjection.Row
  var id: String { event.id }
}

/// A visit row that's a link: the trip's insets, and no arrow.
private struct TripLinkRow: ViewModifier {
  func body(content: Content) -> some View {
    content
      .navigationLinkIndicatorVisibility(.hidden)
      .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
  }
}

private struct ReservationRow: View {
  let row: StayCalendarProjection.Row
  let place: Place
  let tintHex: String?
  let selected: Bool
  let select: (() -> Void)?
  let openPlace: () -> Void
  let showsLogVisit: Bool
  let logVisit: () -> Void
  let dismiss: () -> Void
  let openCalendar: () -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VisitRowLayout(stacks: dynamicTypeSize.isAccessibilitySize) {
      Button(action: select ?? openPlace) {
        TripRow(
          time: row.isAllDay ? nil : row.start.map(TripText.time), title: place.name, isBooked: true,
          calendarTint: Color(hexRGB: tintHex) ?? .secondary,
          detail: StayCalendarProjection.meal(for: row.event.temporal, calendar: .newYork)?.title
            ?? TripText.firstLine(row.event.location)
        )
      }
      .buttonStyle(.plain)
      .accessibilityHint(select == nil ? "" : "Selects the pin on the map")
      .accessibilityAddTraits(selected && select != nil ? .isSelected : [])
      if select != nil {
        VisitRowInfoButton(label: "Details for \(place.name)", action: openPlace)
      }
      if showsLogVisit {
        Button("Log visit", action: logVisit).buttonStyle(.bordered)
      }
    }
    .visitRow(action: select ?? openPlace)
    .contextMenu {
      if !showsLogVisit { Button("Log visit", systemImage: "checkmark.circle", action: logVisit) }
      Button("Not this", systemImage: "xmark", action: dismiss)
      Button("Open in Calendar", systemImage: "arrow.up.forward.app", action: openCalendar)
    }
  }
}

#if os(iOS)
struct CalendarEventDetail: UIViewControllerRepresentable {
  let event: CalendarObservedEvent

  func makeUIViewController(context: Context) -> UINavigationController {
    let store = EKEventStore()
    let nativeEvent = store.event(withIdentifier: event.eventIdentifier ?? event.id)
    let controller = EKEventViewController()
    controller.event = nativeEvent
    controller.allowsEditing = false
    controller.allowsCalendarPreview = false
    return UINavigationController(rootViewController: controller)
  }

  func updateUIViewController(_ controller: UINavigationController, context: Context) {}
}

/// The system editor adds an event to the calendar the user chooses. It needs no calendar access.
struct BookingEventEditor: UIViewControllerRepresentable {
  let event: AppEvent
  let calendarID: String
  let onFinish: @MainActor () -> Void

  func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

  func makeUIViewController(context: Context) -> EKEventEditViewController {
    let store = EKEventStore()
    let native = EKEvent(eventStore: store)
    native.title = event.title
    native.startDate = event.start
    native.endDate = event.end
    native.url = event.url
    native.notes = event.notes
    native.alarms = event.alarmOffsets.map { EKAlarm(relativeOffset: $0) }
    if let calendar = store.calendar(withIdentifier: calendarID), calendar.allowsContentModifications {
      native.calendar = calendar
    }
    let controller = EKEventEditViewController()
    controller.eventStore = store
    controller.event = native
    controller.editViewDelegate = context.coordinator
    return controller
  }

  func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

  final class Coordinator: NSObject, EKEventEditViewDelegate {
    private let onFinish: @MainActor () -> Void

    init(onFinish: @escaping @MainActor () -> Void) { self.onFinish = onFinish }

    func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
      let onFinish = onFinish
      MainActor.assumeIsolated { onFinish() }
    }
  }
}
#endif

struct RemindersListPicker: View {
  let lists: [RemindersList]
  let select: (String) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List(lists) { list in
        Button(list.title) {
          select(list.id)
          dismiss()
        }
      }
      .safeAreaInset(edge: .bottom) {
        Button("None") { select(""); dismiss() }
          .frame(maxWidth: .infinity).padding()
      }
      .navigationTitle("Choose Reminders List")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }
      .overlay {
        if lists.isEmpty {
          ContentUnavailableView(
            "No Reminders Lists", systemImage: "checklist",
            description: Text("Create a list in Reminders, then try again.")
          )
        }
      }
    }
  }
}

private struct QuickAddErrandView: View {
  let initialDueDate: Date
  let save: (String, Date?) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var title = ""
  @State private var hasDueDate = false
  @State private var dueDate: Date

  init(initialDueDate: Date, save: @escaping (String, Date?) -> Void) {
    self.initialDueDate = initialDueDate
    self.save = save
    _dueDate = State(initialValue: initialDueDate)
  }

  var body: some View {
    NavigationStack {
      Form {
        TextField("Title", text: $title)
        Toggle("Due date", isOn: $hasDueDate)
        if hasDueDate {
          DatePicker("Date", selection: $dueDate, displayedComponents: .date)
            .environment(\.calendar, .newYork)
            .environment(\.timeZone, Calendar.newYork.timeZone)
        }
      }
      .navigationTitle("Add Errand")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Add") {
            save(title.trimmingCharacters(in: .whitespacesAndNewlines), hasDueDate ? dueDate : nil)
            dismiss()
          }
          .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
    }
  }
}

struct AddPlaceToStayView: View {
  let place: Place
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays: [Stay]
  @Environment(\.dismiss) private var dismiss
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var dateNow
  @Shared(.currentPersonID) private var currentPersonIDString
  /// The stay the pin is in when editing an existing pin; nil when adding a new one.
  private let originalStayID: UUID?
  @State private var selectedStayID: UUID?
  @State private var includesDay: Bool
  @State private var day: Date
  @State private var meal: Meal?
  @State private var errorMessage: String?

  init(place: Place, editing stay: Stay? = nil, day: Date? = nil, meal: Meal? = nil) {
    self.place = place
    @Dependency(\.date.now) var dateNow
    originalStayID = stay?.id
    _selectedStayID = State(initialValue: stay?.id)
    _includesDay = State(initialValue: day != nil)
    _day = State(initialValue: day ?? dateNow)
    _meal = State(initialValue: meal)
  }

  private var selectedStay: Stay? { stays.first { $0.id == selectedStayID } }

  var body: some View {
    Form {
      if stays.isEmpty {
        ContentUnavailableView("No stays planned", systemImage: "house", description: Text("Add a stay before pinning a place."))
      } else {
        Picker("Stay", selection: $selectedStayID) {
          ForEach(stays) { stay in Text(stayTitle(stay)).tag(Optional(stay.id)) }
        }
        Toggle("Choose a day", isOn: $includesDay)
        if includesDay, let selectedStay {
          DatePicker(
            "Day", selection: $day, in: selectedStay.dayRange(calendar: .newYork), displayedComponents: .date
          )
        }
        Picker("Meal", selection: $meal) {
          Text("Any meal").tag(Meal?.none)
          ForEach(Meal.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
        }
      }
    }
    .environment(\.calendar, .newYork)
    .environment(\.timeZone, Calendar.newYork.timeZone)
    .navigationTitle("Add to stay")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      ToolbarItem(placement: .confirmationAction) {
        Button("Save", action: save).disabled(selectedStay == nil)
      }
    }
    .alert("Couldn't pin place", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
      Button("OK", role: .cancel) {}
    } message: { Text(errorMessage ?? "") }
    // Stays can arrive after the sheet opens (first load, or sync from the other device), so re-check each time.
    .onChange(of: stays.map(\.id), initial: true) {
      if selectedStay == nil {
        selectedStayID = (Self.defaultStay(in: stays, now: dateNow, calendar: .newYork) ?? stays.first)?.id
      }
      clampDayToSelectedStay()
    }
    .onChange(of: selectedStayID) { clampDayToSelectedStay() }
  }

  private func clampDayToSelectedStay() {
    guard let selectedStay else { return }
    let clamped = selectedStay.clampedDay(day, calendar: .newYork)
    if clamped != Calendar.newYork.startOfDay(for: day) { day = clamped }
  }

  private func save() {
    guard let selectedStay else { return }
    let authorID = UUID(uuidString: currentPersonIDString)
    let now = dateNow
    let selectedDay = includesDay ? selectedStay.clampedDay(day, calendar: .newYork) : nil
    let selectedStayID = selectedStay.id
    let originalStayID = originalStayID ?? selectedStayID
    let selectedMeal = meal
    let placeID = place.id
    Task {
      do {
        try await database.write { db in
          guard try StayPlanOperations.repin(
            placeID: placeID, from: originalStayID, to: selectedStayID, day: selectedDay, meal: selectedMeal,
            authorID: authorID, now: now, in: db
          ) != nil else { throw StayPlanError.placeOrStayUnavailable }
        }
        dismiss()
      } catch { errorMessage = error.localizedDescription }
    }
  }

  private static func defaultStay(in stays: [Stay], now: Date, calendar: Calendar) -> Stay? {
    WhatsOnProjection.currentStay(in: stays, now: now, calendar: calendar)
      ?? stays.first { calendar.startOfDay(for: $0.arrivesOn) >= calendar.startOfDay(for: now) }
  }
}

private enum StayPlanError: LocalizedError {
  case placeOrStayUnavailable
  var errorDescription: String? { "The place or stay is no longer available." }
}

private extension Calendar {
  static var newYork: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }
}

private func stayTitle(_ stay: Stay) -> String {
  let formatter = DateFormatter()
  formatter.timeZone = Calendar.newYork.timeZone
  formatter.dateFormat = "MMM d"
  let end = stay.departsOn.map(formatter.string(from:)) ?? "Open"
  return "\(formatter.string(from: stay.arrivesOn))–\(end)"
}

private func nyDate(_ date: Date) -> String {
  date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: Calendar.newYork.timeZone))
}
