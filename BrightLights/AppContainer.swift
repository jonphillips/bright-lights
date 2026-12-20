import Dependencies
import BrightLightsChecking
import CloudSyncKit
import SQLiteData
import OSLog
import SwiftUI
import BrightLightsSchema
import Sharing
import BrightLightsTaste
import BrightLightsPlaces
import CalendarKit
import CalendarKitEventKit

enum AppScreen: String, CaseIterable, Identifiable {
  case whileHere
  case comingUp
  case places
  case lists
  case new
  case capture
  case stays
  case settings

  static var sidebarOrder: [Self] { [.whileHere, .comingUp, .places, .lists, .new, .capture, .stays, .settings] }
  static var tabOrder: [Self] { [.whileHere, .comingUp, .new, .capture, .stays, .settings, .places, .lists] }
  var id: Self { self }
  var title: String {
    switch self {
    case .whileHere: "While we're here"
    case .comingUp: "Coming up"
    case .places: "Places"
    case .lists: "Lists"
    case .new: "Events to Review"
    case .capture: "Capture"
    case .stays: "Stays"
    case .settings: "Settings"
    }
  }
  var symbol: String {
    switch self {
    case .whileHere: "moon.stars"
    case .comingUp: "calendar"
    case .places: "mappin.and.ellipse"
    case .lists: "list.number"
    case .new: "tray.full"
    case .capture: "safari"
    case .stays: "house"
    case .settings: "gear"
    }
  }

  static func restoring(_ rawValue: String) -> Self? {
    rawValue == "sources" ? .settings : Self(rawValue: rawValue)
  }
}

struct AppContainer: View {
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.scenePhase) private var scenePhase
  @SceneStorage("brightLights.selection") private var storedSelection = ""
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays
  @FetchAll(Source.active.order(by: \.name)) private var sources
  @FetchAll(Listing.canonical) private var listings
  @FetchAll private var reactions: [Reaction]
  @FetchAll private var places: [Place]
  @FetchAll private var stayPlanItems: [StayPlanItem]
  @FetchAll private var tasteRecords: [TasteRecord]
  @State private var router: AppRouter
  @State private var filter = WhatsOnFilter.picked
  @State private var browserModel: BrowserModel
  @State private var sourceFixesModel = SourceFixesModel()
  @State private var labelSuggestionsModel = PlaceLabelSuggestionsModel()
  @Dependency(\.defaultSyncEngine) private var syncEngine
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.syncStartGate) private var syncStartGate
  @Dependency(\.calendarReader) private var calendarReader
  @Dependency(\.calendarWriter) private var calendarWriter
  @Dependency(\.date.now) private var dateNow
  @Shared(.appStorage("brightLightsBookingCalendar")) private var bookingCalendarID = ""
  @Shared(.appStorage("brightLightsBookingEventIdentifiers")) private var bookingEventIdentifiers = ""

  init() {
    let browserModel = BrowserModel()
    _browserModel = State(initialValue: browserModel)
    _router = State(initialValue: AppRouter(browserModel: browserModel))
  }

  private var roundsBadgeCount: Int { RoundsProjection(sources: sources, stays: stays, now: .now).badgeCount }
  private var bookingOpenings: [BookingOpening] {
    BookingOpening.all(places: places, stays: stays, planItems: stayPlanItems, now: dateNow)
  }
  private var bookingReconciliationKey: String {
    let pins = stayPlanItems.map { "\($0.id):\($0.updatedAt.timeIntervalSince1970)" }.sorted().joined(separator: ",")
    let rules = places.map { "\($0.id):\($0.bookingWindowEncoded ?? ""):\($0.bookingURL ?? "")" }.sorted().joined(separator: ",")
    let stayDates = stays.map { "\($0.id):\($0.arrivesOn.timeIntervalSince1970)" }.sorted().joined(separator: ",")
    return "\(bookingCalendarID)|\(pins)|\(rules)|\(stayDates)"
  }

  var body: some View {
    #if DEBUG
      let _ = ResponsivenessWorkload.current.map { _ in Self._logChanges() }
    #endif
    @Bindable var router = router
    let newBadgeCount = NewProjection(
      listings: listings, sources: sources, reactions: reactions,
      tasteRecordIDs: Set(tasteRecords.map(\.id)), now: .now
    ).total
    Group {
      if horizontalSizeClass == .compact {
        TabView(selection: $router.selection) {
          ForEach(AppScreen.tabOrder) { screen in
            navigationStack(for: screen)
              .tag(screen as AppScreen?)
              .tabItem { Label(screen.title, systemImage: screen.symbol) }
              .badge(screen == .capture ? roundsBadgeCount : screen == .new ? newBadgeCount : 0)
          }
        }
      } else {
        NavigationSplitView(columnVisibility: $router.columnVisibility) {
          List(AppScreen.sidebarOrder, selection: $router.selection) { screen in
            HStack {
              Label(screen.title, systemImage: screen.symbol)
              Spacer()
              if screen == .capture, roundsBadgeCount > 0 {
                Text(roundsBadgeCount.formatted()).font(.caption).foregroundStyle(.secondary)
              } else if screen == .new, newBadgeCount > 0 {
                Text(newBadgeCount.formatted()).font(.caption).foregroundStyle(.secondary)
              }
            }
          }
          .navigationTitle("Bright Lights")
        } detail: {
          navigationStack(for: router.selection ?? .comingUp)
        }
      }
    }
    .environment(browserModel)
    .environment(sourceFixesModel)
    .environment(labelSuggestionsModel)
    .environment(router)
    .focusedSceneValue(router)
    .onAppear {
      #if DEBUG
      if ResponsivenessWorkload.current != nil {
        router.selection = .places
      } else if let restored = AppScreen.restoring(storedSelection) { router.selection = restored }
      else { router.selection = defaultScreen }
      #else
      if let restored = AppScreen.restoring(storedSelection) { router.selection = restored }
      else { router.selection = defaultScreen }
      #endif
    }
    .onChange(of: router.selection) { _, newValue in storedSelection = newValue?.rawValue ?? "" }
    .onChange(of: horizontalSizeClass, initial: true) { _, sizeClass in
      router.setRegularWidth(sizeClass != .compact)
    }
    .onChange(of: scenePhase) { _, phase in
      guard phase == .active else { return }
      Task {
        await drainShareChangesIfNeeded()
        reconcileBookingCalendar()
      }
    }
    .task(id: bookingReconciliationKey) { reconcileBookingCalendar() }
  }

  @MainActor
  private func reconcileBookingCalendar() {
    guard calendarReader.hasFullAccess() else { return }
    let data = bookingEventIdentifiers.data(using: .utf8) ?? Data()
    var identifiers = (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    let desired = bookingCalendarID.isEmpty ? [] : BookingCalendarPlan.desired(openings: bookingOpenings, now: dateNow)
    do {
      try AppEventReconciler(writer: calendarWriter).reconcile(
        desired: desired, calendarID: bookingCalendarID, now: dateNow, storedIdentifiers: &identifiers
      )
      if let data = try? JSONEncoder().encode(identifiers), let value = String(data: data, encoding: .utf8) {
        $bookingEventIdentifiers.withLock { $0 = value }
      }
    } catch {
      if let data = try? JSONEncoder().encode(identifiers), let value = String(data: data, encoding: .utf8) {
        $bookingEventIdentifiers.withLock { $0 = value }
      }
      Logger(subsystem: "com.jonphillips.BrightLights", category: "BookingCalendar")
        .error("Booking reminders could not be reconciled: \(error.localizedDescription, privacy: .public)")
    }
  }

  private func drainShareChangesIfNeeded() async {
    let gate = syncStartGate
    let engine = syncEngine
    let database = database
    await gate.run {
      guard engine.isRunning else { return }
      let pendingCount = (try? await CloudSync.pendingRecordZoneChangeCount(in: database)) ?? 0
      guard BrightLightsSyncPolicy.shouldRestartForPendingChanges(pendingCount) else { return }
      engine.stop()
      do {
        try await gate.start {
          try await engine.start()
          try await engine.syncChanges()
        }
      } catch {
        Logger(subsystem: "com.jonphillips.BrightLights", category: "Sync")
          .error("Share changes could not be drained: \(error.localizedDescription, privacy: .public)")
      }
    }
  }

  @ViewBuilder
  private func destination(for screen: AppScreen) -> some View {
    switch screen {
    case .whileHere: WhatsOnScreen(mode: .whileHere, filter: $filter, now: dateNow)
    case .comingUp: WhatsOnScreen(mode: .comingUp, filter: $filter, now: dateNow)
    case .places: PlacesView()
    case .lists: ListsView(path: $router.listsPath)
    case .new: NewScreen()
    case .capture: CaptureScreen()
    case .stays: StaysView()
    case .settings: SettingsView()
    }
  }

  @ViewBuilder
  private func navigationStack(for screen: AppScreen) -> some View {
    if screen == .lists {
      NavigationStack(path: $router.listsPath) { destination(for: screen) }.id(screen)
    } else {
      NavigationStack { destination(for: screen) }.id(screen)
    }
  }

  private var defaultScreen: AppScreen {
    let hasCurrentStay = WhatsOnProjection.currentStay(in: stays, now: .now, calendar: .current) != nil
    return hasCurrentStay ? .whileHere : .comingUp
  }
}

private enum WhatsOnMode { case whileHere, comingUp }

private struct NewScreen: View {
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays
  @FetchAll(Listing.canonical.order(by: \.startsAt)) private var listings: [Listing]
  @FetchAll(Source.active.order(by: \.name)) private var sources: [Source]
  @FetchAll private var reactions: [Reaction]
  @FetchAll private var tasteRecords: [TasteRecord]
  @FetchAll private var tasteNotes: [TasteNote]
  @FetchAll private var people: [Person]
  @State private var submittedIDs: Set<Listing.ID> = []

  var body: some View {
    let projection = NewProjection(
      listings: listings.filter { !submittedIDs.contains($0.id) }, sources: sources, reactions: reactions,
      tasteRecordIDs: Set(tasteRecords.map(\.id)), now: .now
    )
    Group {
      if projection.groups.isEmpty {
        ContentUnavailableView("Nothing new", systemImage: "tray.full")
      } else {
        ScreenList(
          content: .everything(ReviewProjection.make(groups: projection.groups, stays: stays, calendar: .current)),
          tasteRecords: tasteRecords, tasteNotes: tasteNotes, people: people,
          unscreenedListingIDs: Set(projection.groups.flatMap(\.listings).map(\.id)),
          onDone: { submittedIDs.formUnion($0) }, showsEventPageButton: true
        )
        .id(submittedIDs)
      }
    }
    .navigationTitle("Events to Review")
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        NavigationLink { TasteNotesView() } label: {
          Label("Taste notes", systemImage: "text.quote")
        }
      }
    }
  }
}

private enum ComingUpDeadline: Identifiable {
  case onSale(WhatsOnItem)
  case booking(BookingOpening)

  var id: String {
    switch self {
    case let .onSale(item): "sale:\(item.id)"
    case let .booking(opening): "booking:\(opening.id)"
    }
  }

  var date: Date {
    switch self {
    case let .onSale(item): item.listing.onSaleAt ?? .distantFuture
    case let .booking(opening): opening.opensAt
    }
  }
}

private struct WhatsOnScreen: View {
  private struct CalendarReadID: Equatable {
    let calendarID: String
    let stay: Stay?
  }

  let mode: WhatsOnMode
  @Binding var filter: WhatsOnFilter
  @Environment(\.scenePhase) private var scenePhase
  @FetchAll private var listings: [Listing]
  @FetchAll(Listing.canonical.where { $0.closesAt.isNot(nil) }) private var runs: [Listing]
  @FetchAll(Source.active.order(by: \.name)) private var sources
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays
  @FetchAll private var places: [Place]
  @FetchAll private var stayPlanItems: [StayPlanItem]
  @FetchAll private var reactions: [Reaction]
  @FetchAll(Person.order(by: \.createdAt)) private var people: [Person]
  @Shared(.currentPersonID) private var currentPersonIDString
  @Shared(.appStorage("brightLightsReadCalendar")) private var readCalendarID = ""
  @Dependency(\.calendarReader) private var calendarReader
  @Dependency(\.date.now) private var dateNow
  @State private var showEverything = false
  @State private var showingPassed = false
  @State private var showingReactionError = false
  @State private var reactionError = ""
  @State private var calendarRead: CalendarRead = .unavailable(.noCalendarChosen)
  @State private var calendarTintHex: String?
  @State private var selectedCalendarEvent: CalendarObservedEvent?

  init(mode: WhatsOnMode, filter: Binding<WhatsOnFilter>, now: Date) {
    self.mode = mode
    _filter = filter
    let calendar = Calendar.newYork
    let start = calendar.startOfDay(for: now)
    _listings = FetchAll(Listing.canonical.where { $0.startsAt.gte(start) }.order(by: \.startsAt))
  }

  private var projection: WhatsOnProjection {
    WhatsOnProjection(listings: allListings, sources: sources, stays: stays, reactions: reactions, places: places, now: dateNow, calendar: .current)
  }

  private var bookingOpenings: [BookingOpening] {
    let now = Date.now
    return BookingOpening.all(places: places, stays: stays, planItems: stayPlanItems, now: now)
      .filter { $0.isShownInComingUp(now: now) }
  }

  private var allListings: [Listing] {
    let calendar = Calendar.newYork
    let today = calendar.startOfDay(for: dateNow)
    let horizon = calendar.date(byAdding: .day, value: 60, to: today)!
    let stay = mode == .whileHere
      ? WhatsOnProjection.currentStay(in: stays, now: dateNow, calendar: calendar)
        ?? stays.first { calendar.startOfDay(for: $0.arrivesOn) > today }
      : nil
    let stayEnd = stay.map {
      calendar.date(byAdding: .day, value: $0.departureKind == .booked ? 1 : 2, to: StayWindows.lastDay(of: $0, calendar: calendar))!
    } ?? horizon
    let end = max(horizon, stayEnd)
    return Dictionary((listings.filter { $0.startsAt < end } + runs).map { ($0.id, $0) }, uniquingKeysWith: { current, _ in current })
      .values.sorted { $0.startsAt < $1.startsAt }
  }

  private var calendarReadID: CalendarReadID {
    CalendarReadID(calendarID: readCalendarID, stay: projection.whileHere.group?.stay)
  }

  var body: some View {
    Group {
      if mode == .whileHere {
        whileHereContent
      } else {
        comingUpContent
      }
    }
    .navigationTitle(mode == .whileHere ? "While we're here" : "Coming up")
    .toolbar {
      if mode == .whileHere, let stay = projection.whileHere.group?.stay {
        ToolbarItem(placement: .navigation) {
          NavigationLink { StayPlanView(stay: stay) } label: {
            Label("Plan", systemImage: "calendar.day.timeline.left")
          }
        }
      }
      ToolbarItem(placement: .primaryAction) {
        Menu {
          Picker("Show", selection: $filter) {
            ForEach(WhatsOnFilter.allCases, id: \.self) { Text($0.title).tag($0) }
          }
        } label: { Label(filter.title, systemImage: "line.3.horizontal.decrease") }
      }
    }
    .sheet(isPresented: $showingPassed) {
      NavigationStack { PassedListingsView(items: passedItems) }
    }
    .alert("Couldn't save reaction", isPresented: $showingReactionError) {
      Button("OK", role: .cancel) {}
    } message: { Text(reactionError) }
    .task(id: calendarReadID) { await readWhileHereCalendar() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await readWhileHereCalendar() } }
    }
    #if os(iOS)
      .sheet(item: $selectedCalendarEvent) { event in CalendarEventDetail(event: event) }
    #endif
  }

  private var passedItems: [WhatsOnItem] { projection.passedItems }

  private var mixedDeadlines: [ComingUpDeadline] {
    let sales = projection.deadlines.onSale.map { ComingUpDeadline.onSale($0) }
    let openings = bookingOpenings.map { ComingUpDeadline.booking($0) }
    return (sales + openings).sorted { $0.date < $1.date }
  }

  @ViewBuilder
  private func bookingOpeningRow(_ opening: BookingOpening) -> some View {
    let label = opening.comingUpLabel()
    if let url = opening.place.facts.bookingURL.flatMap(URL.init(string:)) {
      Link(destination: url) { Text(label).frame(maxWidth: .infinity, alignment: .leading) }
    } else {
      NavigationLink { PlaceDetailView(place: opening.place) } label: { Text(label) }
    }
  }

  @ViewBuilder
  private var whileHereContent: some View {
    switch projection.whileHere {
    case let .here(group):
      whileHereList(group, firstDay: Calendar.newYork.startOfDay(for: dateNow))
    case let .next(group, daysUntil):
      if let stay = group.stay {
        whileHereList(group, firstDay: Calendar.newYork.startOfDay(for: stay.arrivesOn), daysUntil: daysUntil)
      }
    case .noStay:
      ContentUnavailableView {
        Label("No stay planned", systemImage: "house")
      } actions: {
        NavigationLink("Add stay", destination: StaysView(showEditorOnAppear: true))
      }
    }
  }

  private func whileHereList(_ group: WhatsOnStayGroup, firstDay: Date, daysUntil: Int? = nil) -> some View {
    let calendarProjection = whileHereCalendarProjection
    let calendarDays = calendarProjection?.days ?? []
    let dates = StayCalendarProjection.shownDates(listingDays: group.days.map(\.date), calendarDays: calendarDays, from: firstDay)
    let shownDates: [Date] = {
      #if os(iOS)
        if dates.isEmpty, case .unavailable = calendarRead { return [firstDay] }
      #endif
      return dates
    }()
    return List {
      if let daysUntil, let stay = group.stay {
        NavigationLink { StayPlanView(stay: stay) } label: {
          VStack(alignment: .leading) {
            Text(group.title).font(.headline)
            Text(daysUntil == 1 ? "Starts tomorrow" : "Starts in \(daysUntil) days")
              .font(.subheadline).foregroundStyle(.secondary)
          }
        }
        .accessibilityIdentifier("while-here-next-stay")
      }
      if !group.running.isEmpty { itemSection("Running", items: group.running) }
      ForEach(shownDates, id: \.self) { date in
        let calendarDay = calendarDays.first { $0.date == date }
        let listingDay = group.days.first { $0.date == date }
        Section(dayTitle(date)) {
          ForEach(calendarDay?.events.filter { $0.matchedListingID == nil } ?? []) { row in
            CalendarEventRow(
              row: row, tintHex: calendarTintHex, places: places,
              openEvent: { selectedCalendarEvent = row.event }
            )
          }
          #if os(iOS)
            if date == shownDates.first, case let .unavailable(reason) = calendarRead {
              Text(StayCalendarProjection.unavailableMessage(for: reason))
                .font(.subheadline).foregroundStyle(.secondary)
            }
          #endif
          let matchedListingIDs = Set(calendarDay?.events.compactMap(\.matchedListingID) ?? [])
          itemRows(listingDay?.items ?? [], calendarMatchedListingIDs: matchedListingIDs)
        }
      }
      passedSection
      if let extraDay = group.extraDay {
        itemSection("If you stay through \(nyWeekdayDate(extraDay.date))", items: extraDay.items)
      }
    }
  }

  private var whileHereCalendarProjection: StayCalendarProjection? {
    guard let stay = projection.whileHere.group?.stay else { return nil }
    let plan = StayPlanProjection(
      stay: stay, stays: stays, places: places, planItems: stayPlanItems, visits: [], listings: allListings,
      sources: sources, reactions: reactions, now: dateNow, calendar: .newYork
    )
    return StayCalendarProjection(
      read: calendarRead, stay: stay, plan: plan, places: places, listings: allListings,
      sources: sources, reactions: reactions, dismissed: [], calendar: .newYork
    )
  }

  private func readWhileHereCalendar() async {
    #if os(iOS)
    guard mode == .whileHere else { return }
    guard !readCalendarID.isEmpty else {
      calendarRead = .unavailable(.noCalendarChosen); calendarTintHex = nil; return
    }
    guard let stay = projection.whileHere.group?.stay else { calendarRead = .unavailable(.noCalendarChosen); return }
    let range = stay.dayRange(calendar: .newYork)
    let count = Calendar.newYork.dateComponents([.day], from: range.lowerBound, to: range.upperBound).day.map { $0 + 1 } ?? 1
    let span = CalendarDaySpan(start: CalendarCivilDate(stay.arrivesOn, calendar: .newYork), dayCount: count)
    guard let span else { calendarRead = .unavailable(.failed("The requested calendar span is invalid.")); return }
    calendarTintHex = calendarReader.calendars().first { $0.id == readCalendarID }?.colorHex
    calendarRead = calendarReader.read(span: span, calendarID: readCalendarID, in: Calendar.newYork.timeZone)
    #else
    calendarRead = .unavailable(.noCalendarChosen)
    #endif
  }

  private var comingUpContent: some View {
    List {
      if !projection.deadlines.onSale.isEmpty || !bookingOpenings.isEmpty || !projection.deadlines.closing.isEmpty || !projection.deadlines.ending.isEmpty {
        Section("Deadlines") {
          ForEach(mixedDeadlines) { deadline in
            switch deadline {
            case let .onSale(item):
              NavigationLink { ListingDetailView(item: item) } label: {
                VStack(alignment: .leading) {
                  Text("On sale \(nyDate(item.listing.onSaleAt!)): \(item.listing.title)")
                  Text(item.sourceName).font(.caption).foregroundStyle(.secondary)
                }
              }
            case let .booking(opening):
              bookingOpeningRow(opening)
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
      Toggle("Show everything", isOn: $showEverything)
      if !showEverything {
        ForEach(projection.comingUp) { group in
          Section {
            if let note = group.note { Text(note).font(.caption).foregroundStyle(.secondary) }
            if !group.running.isEmpty { itemRows(group.running) }
            ForEach(group.days) { day in
              DisclosureGroup(dayTitle(day.date)) { itemRows(projection.filtered(day.items, by: filter)) }
            }
          } header: { Text(group.title) }
        }
      }
      if showEverything {
        ForEach(projection.showEverythingByWeek) { group in
          Section(group.title) {
            itemRows(projection.filtered(group.days.flatMap(\.items), by: filter))
          }
        }
      }
      if projection.comingUp.isEmpty { ContentUnavailableView("Nothing in the next 60 days", systemImage: "calendar") }
      passedSection
    }
  }

  private var passedSection: some View {
    Group {
      if projection.passedCount > 0 {
        Button("\(projection.passedCount) passed") { showingPassed = true }
      }
    }
  }

  private func itemSection(_ title: String, items: [WhatsOnItem]) -> some View {
    Section(title) { itemRows(items) }
  }

  private func itemRows(_ items: [WhatsOnItem], calendarMatchedListingIDs: Set<UUID> = []) -> some View {
    ForEach(projection.filtered(items, by: filter)) { item in
      NavigationLink { ListingDetailView(item: item) } label: {
        HStack(spacing: 8) {
          if calendarMatchedListingIDs.contains(item.id) { Image(systemName: "calendar").foregroundStyle(.secondary) }
          ListingRow(
            item: item,
            authorName: item.reaction.flatMap { reaction in people.first { $0.id == reaction.authorID }?.displayName },
            isCurrentPerson: item.reaction?.authorID == UUID(uuidString: currentPersonIDString)
          )
        }
      }
        .contextMenu { reactionActions(for: item) }
        .swipeActions(edge: .trailing) {
          Button { setReaction(.booked, for: item) } label: { Label("Booked", systemImage: "ticket") }.tint(.green)
          Button { setReaction(.interested, for: item) } label: { Label("Interested", systemImage: "heart") }.tint(.blue)
        }
    }
  }

  @ViewBuilder private func reactionActions(for item: WhatsOnItem) -> some View {
    Button("Interested") { setReaction(.interested, for: item) }
    Button("Booked") { setReaction(.booked, for: item) }
    Button("Pass") { setReaction(.pass, for: item) }
    if item.listing.startsAt <= .now { Button("Went") { setReaction(.went, for: item) } }
    if item.reaction == nil {
      Button("Clear") { setReaction(.cleared, for: item) }
    } else {
      Button("Remove reaction") { setReaction(.kept, for: item) }
    }
  }

  private func setReaction(_ kind: ReactionKind, for item: WhatsOnItem) {
    @Dependency(\.defaultDatabase) var database
    let reaction = Reaction(
      id: UUID(), listingID: item.listing.id, kind: kind, note: item.reaction?.note,
      authorID: UUID(uuidString: currentPersonIDString), updatedAt: .now
    )
    Task {
      do { try await database.write { db in try Reaction.upsertForListing(reaction, in: db) } }
      catch { reactionError = error.localizedDescription; showingReactionError = true }
    }
  }

  private func dayTitle(_ date: Date) -> String {
    let calendar = Calendar.newYork
    if calendar.isDateInToday(date) { return "Tonight" }
    if calendar.isDateInTomorrow(date) { return "Tomorrow" }
    return nyWeekdayDate(date)
  }

  private func closingNote(_ count: Int, verb: String) -> String {
    switch count {
    case 0: "before your next stay"
    case 1: "your last stay before it \(verb)"
    default: "\(count) stays before it \(verb)"
    }
  }
}

private struct ListingRow: View {
  let item: WhatsOnItem
  let authorName: String?
  let isCurrentPerson: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack {
        Text(item.listing.title).font(.headline)
        Spacer()
        if let reaction = item.reaction {
          Image(systemName: reactionSymbol(reaction.kind))
          Text(Reaction.attributedTitle(
            kind: reaction.kind,
            authorName: authorName,
            isCurrentPerson: isCurrentPerson
          )).font(.caption).foregroundStyle(.secondary)
        }
      }
      Text("\(nyTime(item.listing.startsAt))\(TimeZone.current.identifier == "America/New_York" ? "" : " ET") · \(item.sourceName)\(item.listing.room.map { " · \($0)" } ?? "")")
        .font(.subheadline).foregroundStyle(.secondary)
      if let badge = item.badge { Text(badge).font(.caption).foregroundStyle(.orange) }
    }
    .padding(.vertical, 3)
  }
}

struct ListingDetailView: View {
  @Environment(AppRouter.self) private var router
  let item: WhatsOnItem
  @FetchAll private var reactions: [Reaction]
  @FetchAll private var listingSources: [Source]
  @FetchAll private var listingTasteNotes: [TasteNote]
  @FetchAll private var listingPeople: [Person]
  @FetchAll(ArtistPlay.canonical) private var artistPlays
  @State private var note: String
  @State private var tasteNoteDestination: TasteNoteDestination?
  @State private var showingError = false
  @State private var errorMessage = ""
  @Shared(.currentPersonID) private var currentPersonIDString

  init(item: WhatsOnItem) {
    self.item = item
    _reactions = FetchAll(Reaction.where { $0.listingID.eq(item.listing.id) })
    _listingSources = FetchAll(Source.where { $0.id.eq(item.listing.sourceID) })
    _note = State(initialValue: item.reaction?.note ?? "")
  }

  private var currentReaction: Reaction? { WhatsOnProjection.latestReaction(in: reactions) }

  var body: some View {
    Form {
      Section(item.listing.title) {
        LabeledContent("Venue", value: item.sourceName)
        if let room = item.listing.room { LabeledContent("Room", value: room) }
        LabeledContent("Performers", value: ListingDisplay.performerNames(item.listing.performers))
        if let householdID = listingSources.first?.householdID,
          let line = ArtistPlaysLine.line(for: item.listing, plays: artistPlays.filter { $0.householdID == householdID }) {
          Text(line).font(.caption).foregroundStyle(.secondary)
        }
        LabeledContent("When", value: item.listing.closesAt.map { "\(ListingDisplay.newYorkDateTime(item.listing.startsAt)) – \(ListingDisplay.newYorkDateTime($0))" } ?? ListingDisplay.newYorkDateTime(item.listing.startsAt))
        LabeledContent("Status", value: item.badge ?? item.listing.status.rawValue.capitalized)
        if let onSale = item.listing.onSaleAt { LabeledContent("On sale", value: ListingDisplay.newYorkDateTime(onSale)) }
        ForEach(ListingDisplay.links(
          eventURL: item.listing.eventURL,
          ticketURL: item.listing.ticketURL,
          listingURL: listingSources.first?.listingURL ?? ""
        )) { link in
          if let url = URL(string: link.url) {
            Button { router.capture(url) } label: {
              Label(link.kind.title, systemImage: link.kind.systemImage)
            }
          }
        }
      }
      Section("Your reaction") {
        ForEach([ReactionKind.kept, .interested, .booked, .went, .pass], id: \.self) { kind in
          Button { save(kind) } label: {
            HStack {
              Text(kind.title)
              Spacer()
              if currentReaction?.kind == kind { Image(systemName: "checkmark.circle.fill") }
            }
          }.disabled(kind == .went && item.listing.startsAt > .now)
        }
        TextField("Note", text: $note, axis: .vertical)
        if currentReaction == nil {
          Text("Pick a reaction to add a note").font(.caption).foregroundStyle(.secondary)
        }
        Button("Save note") { saveNote() }
          .disabled(currentReaction == nil)
        if currentReaction != nil {
          Button("Remove reaction") { save(.kept) }
        } else {
          Button("Clear") { save(.cleared) }
        }
      }
      Section("Taste") {
        ForEach(matchingTasteNotes) { note in
          Button { tasteNoteDestination = .edit(note) } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text(note.body).frame(maxWidth: .infinity, alignment: .leading)
              Text("\(tasteNoteAuthor(note)) · \(note.subject ?? "")")
                .font(.caption).foregroundStyle(.secondary)
            }
          }
          .buttonStyle(.plain)
        }
        if let source = listingSources.first {
          Button("Add taste note") {
            let performers = TasteCounts.performerNames(item.listing.performers)
            let subject = TasteNote.defaultSubject(for: item.listing, performerNames: performers)
            tasteNoteDestination = .create(householdID: source.householdID, subject: subject)
          }
        }
      }
    }
    .navigationTitle(item.listing.title)
    .sheet(item: $tasteNoteDestination) { destination in
      NavigationStack { TasteNoteEditorView(destination: destination) }
    }
    .alert("Couldn't save reaction", isPresented: $showingError) { Button("OK", role: .cancel) {} } message: { Text(errorMessage) }
    .onChange(of: currentReaction?.note) { _, value in note = value ?? "" }
  }

  private var matchingTasteNotes: [TasteNote] {
    guard let source = listingSources.first else { return [] }
    return ListingDisplay.matchingTasteNotes(
      listingTasteNotes, householdID: source.householdID,
      performerNames: TasteCounts.performerNames(item.listing.performers), venueName: source.name
    )
  }

  private func tasteNoteAuthor(_ note: TasteNote) -> String {
    listingPeople.first(where: { Optional($0.id) == note.authorID })?.displayName ?? "Unknown"
  }

  private func save(_ kind: ReactionKind) {
    @Dependency(\.defaultDatabase) var database
    let reaction = Reaction(
      id: currentReaction?.id ?? UUID(), listingID: item.listing.id, kind: kind,
      note: note.isEmpty ? nil : note,
      authorID: UUID(uuidString: currentPersonIDString),
      updatedAt: .now
    )
    Task {
      do { try await database.write { db in try Reaction.upsertForListing(reaction, in: db) } }
      catch { errorMessage = error.localizedDescription; showingError = true }
    }
  }

  private func saveNote() {
    guard let kind = currentReaction?.kind else { return }
    save(kind)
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

private func nyTime(_ date: Date) -> String {
  let formatter = DateFormatter()
  formatter.timeZone = Calendar.newYork.timeZone
  formatter.timeStyle = .short
  return formatter.string(from: date)
}

private func nyDate(_ date: Date) -> String {
  let formatter = DateFormatter()
  formatter.timeZone = Calendar.newYork.timeZone
  formatter.dateStyle = .medium
  formatter.timeStyle = .none
  return formatter.string(from: date)
}

private func nyWeekdayDate(_ date: Date) -> String {
  let formatter = DateFormatter()
  formatter.timeZone = Calendar.newYork.timeZone
  formatter.dateFormat = "EEEE, MMM d"
  return formatter.string(from: date)
}

private func reactionSymbol(_ reaction: ReactionKind) -> String {
  switch reaction {
  case .kept: "checkmark"
  case .interested: "heart.fill"
  case .booked: "ticket.fill"
  case .went: "checkmark.circle.fill"
  case .pass: "eye.slash"
  case .cleared: "xmark"
  }
}
