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
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays: [Stay]
  @FetchAll private var households: [Household]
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
  /// The day a chip just asked for, cleared once the list has scrolled there.
  @State private var dayToScrollTo: Date?
  @State private var tripHeight: CGFloat = 0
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
    let pins = StayTripMap.pins(plan: projection, calendar: calendarProjection, places: places)
    HStack(spacing: 0) {
      if horizontalSizeClass != .compact || showingMap {
        tripMap(pins: pins, days: projection.days, calendar: calendarProjection) { day in
          selectedDay = day
          dayToScrollTo = day.map { projection.days[$0].date }
          framePins(pins.filter { day == nil || $0.dayIndex == day }, includingApartment: day == nil)
        }
      }
      if horizontalSizeClass != .compact || !showingMap {
        // The reader holds the list alone: around the map too, it also held the chips' own
        // scroll view, and could not reach a day the list had not yet built.
        ScrollViewReader { proxy in
          List {
            if case let .next(_, daysUntil) = whileHere {
              VStack(alignment: .leading) {
                Text(StayWindows.title(stay, calendar: .newYork)).font(.headline)
                Text(daysUntil == 1 ? "Starts tomorrow" : "Starts in \(daysUntil) days")
                  .font(.subheadline).foregroundStyle(.secondary)
              }
              .accessibilityElement(children: .combine)
              .accessibilityIdentifier("while-here-next-stay")
            }
            if !projection.running.isEmpty {
              Section("Running") { ForEach(projection.running) { InteractiveListingRow(item: $0, showsGettingHome: true) } }
            }
            if projection.isEnded, !recap.isEmpty { recapSection(recap, title: "Recap") }
            ForEach(projection.days) { day in
              let dayErrands = errandsModel.errands(on: day.date, during: stay, among: stays, now: dateNow)
              let calendarDay = calendarProjection.days.first { $0.date == day.date }
              let timeline = StayCalendarProjection.timelineRows(
                calendarEvents: calendarDay?.events ?? [], bookings: day.bookings, places: day.places, allPlaces: places,
                on: day.date, calendar: .newYork
              )
              let unmealedPlaces = StayCalendarProjection.unmealedPlaces(day.places, timeline: timeline)
              let matchedDayListingIDs = Set(calendarDay?.events.compactMap(\.matchedListingID) ?? [])
              let options = day.options.filter { !matchedDayListingIDs.contains($0.id) }
              Section(dayTitle(day.date)) {
                #if os(iOS)
                  if day.id == projection.days.first?.id {
                    ForEach(calendarPair.problems, id: \.self) { problem in
                      Text(problem).font(.subheadline).foregroundStyle(.secondary)
                    }
                  }
                  if day.id == projection.days.first?.id, let unavailable = calendarProjection.unavailable,
                    calendarPair.problems.isEmpty {
                    Text(StayCalendarProjection.unavailableMessage(for: unavailable))
                      .font(.subheadline).foregroundStyle(.secondary)
                  }
                #endif
                ForEach(timeline) { item in
                  switch item {
                  case let .calendar(row):
                    let eventTarget = StayTripMap.Pin.Target.event(row.id)
                    let rowSelectsPin = horizontalSizeClass != .compact && pins.contains { $0.target == eventTarget }
                    CalendarEventRow(
                      row: row, tintHex: calendarPair.color(for: row.event),
                      openEvent: {
                        if rowSelectsPin { selectPin(eventTarget, pins: pins) } else { openCalendarEvent(row.event) }
                      }, openInCalendar: rowSelectsPin ? { openCalendarEvent(row.event) } : nil, markBooked: markBooked,
                      addPlace: { addingVenue = VenueToAdd(name: $0) }, dismiss: { dismiss(row.event) }
                    )
                    .id(eventTarget)
                    .listRowBackground(selectedPin == eventTarget ? Color.accentColor.opacity(0.08) : nil)
                  case let .booking(item, event):
                    NavigationLink { ListingDetailView(item: item) } label: {
                      HStack {
                        if let event {
                          Image(systemName: "calendar").foregroundStyle(Color(hexRGB: calendarPair.color(for: event.event)) ?? .secondary)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                          Text(item.listing.title).font(.headline)
                          Text("\(bookingDate(item.listing, event: event)) · \(item.sourceName)")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .modifier(ListingGettingHome(listing: item.listing, style: .row))
                          if let badge = item.badge { Text(badge).font(.caption).foregroundStyle(.orange) }
                        }
                      }
                    }
                    .contextMenu {
                      if let event {
                        Button("Open in Calendar", systemImage: "arrow.up.forward.app") { openCalendarEvent(event.event) }
                        Button("Not this", systemImage: "xmark") { dismiss(event.event) }
                      }
                    }
                    .id(event.map { StayTripMap.Pin.Target.event($0.id) } ?? .event("booking|\(item.listing.id)"))
                  case let .place(planned, event):
                    mapPlaceRow(planned, event: event, pins: pins)
                  case let .reservation(row, place):
                    let target = StayTripMap.Pin.Target.event(row.id)
                    ReservationRow(row: row, place: place, tintHex: calendarPair.color(for: row.event),
                      selected: selectedPin == target,
                      select: horizontalSizeClass != .compact ? { selectPin(target, pins: pins) } : nil,
                      openPlace: { openedPlaceID = place.id },
                      logVisit: { visitingReservation = ReservationVisit(place: place, day: day.date, event: row) },
                      dismiss: { dismiss(row.event) }, openCalendar: { openCalendarEvent(row.event) })
                    .id(target)
                    .listRowBackground(selectedPin == target ? Color.accentColor.opacity(0.08) : nil)
                  }
                }
                ForEach(dayErrands) { errand in errandRow(errand) }
                ForEach(unmealedPlaces) { planned in mapPlaceRow(planned, pins: pins) }
                #if os(iOS)
                  if calendarProjection.unavailable == nil, calendarDay?.events.isEmpty != false,
                    day.bookings.isEmpty && day.places.isEmpty && dayErrands.isEmpty && options.isEmpty {
                    Text("Nothing planned").font(.subheadline).foregroundStyle(.secondary)
                  }
                #else
                  if calendarDay?.events.isEmpty != false,
                    day.bookings.isEmpty && day.places.isEmpty && dayErrands.isEmpty && options.isEmpty {
                    Text("Nothing planned").font(.subheadline).foregroundStyle(.secondary)
                  }
                #endif
                if !options.isEmpty {
                  Text("Options").font(.caption).foregroundStyle(.secondary)
                  ForEach(options) { InteractiveListingRow(item: $0, showsGettingHome: true) }
                }
              }
              .id(day.date)
              .accessibilityIdentifier("stay-plan-day-\(Int(day.date.timeIntervalSince1970))")
            }
            if let extraDay = projection.extraDay {
              Section("If you stay through \(extraDay.date.formatted(Date.FormatStyle(timeZone: Calendar.newYork.timeZone).weekday(.abbreviated).month(.abbreviated).day()))") {
                ForEach(extraDay.items) { InteractiveListingRow(item: $0, showsGettingHome: true) }
              }
            }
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
              Text("This stay")
            } footer: {
              if let listName = errandsModel.selectedListName {
                Text("Errands from Reminders · \(listName)")
              }
            }
            StayTableSection(
              stay: stay, places: places, planItems: planItems, outcomes: tableOutcomes, now: dateNow,
              model: tableModel
            )
            if !projection.onOnlyNow.isEmpty {
              Section("On only now") {
                ForEach(projection.onOnlyNow) { offer in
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
              }
            }
            if !projection.isEnded, !recap.isEmpty { recapSection(recap, title: "So far") }
            if projection.isEnded, !projection.didntGetTo.isEmpty {
              Section("Didn't get to") {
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
              }
            }
          }
          .frame(width: horizontalSizeClass != .compact ? 420 : nil)
          // A list scrolls a section's first row to the top, never its header. This padding, one
          // header tall, keeps a chosen day's title below the navigation bar.
          .safeAreaPadding(.top, dayHeaderHeight)
          // While a day is chosen, leave room below the list so even a short last day reaches the top.
          .contentMargins(.bottom, selectedDay == nil ? 0 : max(0, tripHeight - 4 * dayHeaderHeight), for: .scrollContent)
          .onChange(of: selectedPin) { _, target in
            if let target { proxy.scrollTo(target, anchor: .center) }
          }
          .onAppear {
            if case .current = whileHere {
              proxy.scrollTo(Calendar.newYork.startOfDay(for: dateNow), anchor: .top)
            }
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
    }
    .onGeometryChange(for: CGFloat.self, of: \.size.height) { tripHeight = $0 }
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

  private func recapSection(_ recap: StayRecap, title: String) -> some View {
    Section(title) {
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

  private func mapPlaceRow(_ planned: StayPlanPlace, event: StayCalendarProjection.Row? = nil, pins: [StayTripMap.Pin]) -> some View {
    let target = StayTripMap.Pin.Target.place(planned.place.id)
    return placeRow(planned, event: event, select: horizontalSizeClass != .compact ? { selectPin(target, pins: pins) } : nil)
      .id(target)
      .listRowBackground(selectedPin == target ? Color.accentColor.opacity(0.08) : nil)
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
    pins: [StayTripMap.Pin], days: [StayPlanDay], calendar: StayCalendarProjection,
    chooseDay: @escaping (Int?) -> Void
  ) -> some View {
    VStack(spacing: 0) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack {
          dayChip("All", selected: selectedDay == nil, hasPins: true) { chooseDay(nil) }
          ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
            dayChip(day.date.formatted(Date.FormatStyle(timeZone: Calendar.newYork.timeZone).weekday(.abbreviated).day()),
              selected: selectedDay == index, hasPins: pins.contains { $0.dayIndex == index },
              color: DayPalette.color(forDay: index + 1)) { chooseDay(index) }
          }
        }.padding(8)
      }.background(.bar)
      Map(position: $mapCamera) {
        if let apartment {
          Annotation("The apartment", coordinate: CLLocationCoordinate2D(latitude: apartment.latitude,
            longitude: apartment.longitude), anchor: .bottom) {
            Image(systemName: "house.fill").padding(7).background(.regularMaterial, in: Circle())
          }.annotationTitles(.hidden)
        }
        ForEach(pins) { pin in
          Annotation(pin.title, coordinate: CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)) {
            Button { selectPin(pin.target, pins: pins) } label: {
              Circle().fill(pin.dayIndex.map { DayPalette.color(forDay: $0 + 1) } ?? .secondary)
                .frame(width: pin.dayCode == nil ? (selectedPin == pin.target ? 24 : 18) : (selectedPin == pin.target ? 26 : 20),
                  height: pin.dayCode == nil ? (selectedPin == pin.target ? 24 : 18) : (selectedPin == pin.target ? 26 : 20))
                .overlay {
                  if let code = pin.dayCode, let index = pin.dayIndex {
                    Text(code).font(.system(size: selectedPin == pin.target ? 12 : 10, weight: .bold, design: .rounded))
                      .foregroundStyle(DayPalette.foreground(forDay: index + 1))
                      .lineLimit(1).minimumScaleFactor(0.8)
                  }
                }
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                .opacity(selectedDay == nil || selectedDay == pin.dayIndex ? 1 : 0.3)
            }.buttonStyle(.plain).accessibilityLabel(pin.title)
              .accessibilityValue(pin.dayIndex.map {
                days[$0].date.formatted(Date.FormatStyle(timeZone: Calendar.newYork.timeZone).weekday(.wide))
              } ?? "")
          }.annotationTitles(.automatic)
        }
      }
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
          }
        }
      }
    }
  }

  private func pinBar(_ pin: StayTripMap.Pin, days: [StayPlanDay]) -> some View {
    HStack {
      VStack(alignment: .leading) {
        Text(pin.title).font(.headline)
        if let index = pin.dayIndex { Text(dayTitle(days[index].date)).font(.subheadline).foregroundStyle(.secondary) }
        else { Text("This stay").font(.subheadline).foregroundStyle(.secondary) }
      }
      Spacer()
      Image(systemName: "chevron.right")
    }.padding().frame(maxWidth: .infinity, alignment: .leading).background(.bar)
  }

  private func dayChip(_ title: String, selected: Bool, hasPins: Bool, color: Color? = nil, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        if let color { Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true) }
        Text(title).font(.subheadline.weight(selected ? .semibold : .regular))
      }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(selected ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.12)))
        .opacity(hasPins ? 1 : 0.5)
    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func placeRow(
    _ planned: StayPlanPlace, event: StayCalendarProjection.Row? = nil, select: (() -> Void)? = nil
  ) -> some View {
    HStack(spacing: 0) {
      if let select {
        Button(action: select) { visitRowLabel(placeRowLabel(planned, event: event)) }
          .buttonStyle(.plain)
          .accessibilityHint("Selects the pin on the map")
          .accessibilityAddTraits(selectedPin == .place(planned.place.id) ? .isSelected : [])
        VisitRowInfoButton(label: "Details for \(planned.place.name)") { openedPlaceID = planned.place.id }
      } else {
        Button { openedPlaceID = planned.place.id } label: {
          visitRowLabel(placeRowLabel(planned, event: event), showsArrow: true)
        }.buttonStyle(.plain)
      }
      if let visit = planned.visit {
        Button { openedPlaceID = planned.place.id } label: {
          Label("Went · \(visit.day.formatted(Date.FormatStyle(timeZone: Calendar.newYork.timeZone).weekday(.abbreviated)))\(visit.meal.map { " · \($0.title)" } ?? "")\(visitVerdict(planned.place).map { " · \($0)" } ?? "")",
            systemImage: "checkmark.circle.fill")
            .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
        }
        .buttonStyle(.plain)
      } else {
        Button("Log visit") { visitingPlace = planned }
          .buttonStyle(.bordered)
          .accessibilityLabel("Log visit to \(planned.place.name)")
      }
    }
    .visitRow { if let select { select() } else { openedPlaceID = planned.place.id } }
    .contextMenu {
      if let event {
        Button("Open in Calendar", systemImage: "arrow.up.forward.app") { openCalendarEvent(event.event) }
        Button("Not this", systemImage: "xmark") { dismiss(event.event) }
      }
      if isBooked(planned.place) {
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

  private func placeRowLabel(_ planned: StayPlanPlace, event: StayCalendarProjection.Row?) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack {
        if let event { Image(systemName: "calendar").foregroundStyle(Color(hexRGB: calendarPair.color(for: event.event)) ?? .secondary) }
        Text(planned.place.name)
      }
      let details = [planned.item.meal?.title, event?.start.map {
        $0.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: Calendar.newYork.timeZone))
      }, isBooked(planned.place) ? "Booked" : nil].compactMap { $0 }
      if !details.isEmpty { Text(details.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
    }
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
    if Calendar.newYork.isDateInToday(date) { return "Today · \(nyWeekdayDate(date))" }
    return nyWeekdayDate(date)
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

private func visitRowLabel<Content: View>(_ content: Content, showsArrow: Bool = false) -> some View {
  HStack {
    content
    Spacer(minLength: 0)
    if showsArrow {
      Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
    }
  }
  .padding(.trailing, 8)
  .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
  .contentShape(Rectangle())
}

private struct ReservationRow: View {
  let row: StayCalendarProjection.Row
  let place: Place
  let tintHex: String?
  let selected: Bool
  let select: (() -> Void)?
  let openPlace: () -> Void
  let logVisit: () -> Void
  let dismiss: () -> Void
  let openCalendar: () -> Void

  var body: some View {
    HStack(spacing: 0) {
      Button(action: select ?? openPlace) {
        visitRowLabel(label, showsArrow: select == nil)
      }
      .buttonStyle(.plain)
      .accessibilityHint(select == nil ? "" : "Selects the pin on the map")
      .accessibilityAddTraits(selected && select != nil ? .isSelected : [])
      if select != nil {
        VisitRowInfoButton(label: "Details for \(place.name)", action: openPlace)
      }
      Button("Log visit", action: logVisit).buttonStyle(.bordered)
    }
    .visitRow(action: select ?? openPlace)
    .contextMenu {
      Button("Not this", systemImage: "xmark", action: dismiss)
      Button("Open in Calendar", systemImage: "arrow.up.forward.app", action: openCalendar)
    }
  }

  private var label: some View {
    HStack(spacing: 10) {
      Image(systemName: "calendar").foregroundStyle(Color(hexRGB: tintHex) ?? .secondary)
      VStack(alignment: .leading, spacing: 3) {
        Text(place.name).font(.headline)
        if let start = row.start {
          Text(start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: Calendar.newYork.timeZone)))
            .font(.caption).foregroundStyle(.secondary)
        } else { Text("All day").font(.caption).foregroundStyle(.secondary) }
        if let location = row.event.location, !location.isEmpty {
          Text(location).font(.caption).foregroundStyle(.secondary)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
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

private func nyWeekdayDate(_ date: Date) -> String {
  date.formatted(Date.FormatStyle(date: .complete, time: .omitted, timeZone: Calendar.newYork.timeZone))
}

private func nyDate(_ date: Date) -> String {
  date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: Calendar.newYork.timeZone))
}

private func bookingDate(_ listing: Listing, event: StayCalendarProjection.Row?) -> String {
  if case .day = listing.time, let start = event?.start { return ListingDisplay.newYorkDateTime(start) }
  return ListingDisplay.listingDate(listing)
}
