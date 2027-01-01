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

/// A group of screens in the iPad's sidebar. The first and last have no header.
struct SidebarSection: Identifiable, Equatable {
  let title: String?
  let screens: [AppScreen]
  var id: AppScreen? { screens.first }
}

enum AppScreen: String, CaseIterable, Identifiable {
  case whileHere
  case comingUp
  case places
  case lists
  case new
  case capture
  case stays
  case settings

  static var sidebarSections: [SidebarSection] {
    [
      SidebarSection(title: nil, screens: [.whileHere, .stays, .comingUp]),
      SidebarSection(title: "The city", screens: [.places, .lists]),
      SidebarSection(title: "Keeping up", screens: [.new, .capture]),
      SidebarSection(title: nil, screens: [.settings]),
    ]
  }
  var id: Self { self }
  /// `visit` names the trip tab: it is titled by the stay it shows.
  func title(visit: WhatsOnProjection.WhileHere) -> String {
    switch self {
    case .whileHere: visit.title
    case .comingUp: "Possible Bookings"
    case .places: "Places"
    case .lists: "Lists"
    case .new: "Events to Review"
    case .capture: "Capture"
    case .stays: "All Visits"
    case .settings: "Settings"
    }
  }
  var symbol: String {
    switch self {
    case .whileHere: "moon.stars"
    case .comingUp: "ticket"
    case .places: "mappin.and.ellipse"
    case .lists: "list.number"
    case .new: "tray.full"
    case .capture: "safari"
    case .stays: "calendar"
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
  @FetchAll private var tableOutcomes: [TableOutcome]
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
  @Shared(.appStorage("brightLightsMyNewYorkCalendar")) private var myNewYorkCalendarID = ""
  @Shared(.appStorage("brightLightsBookingEventIdentifiers")) private var bookingEventIdentifiers = ""

  init() {
    let browserModel = BrowserModel()
    _browserModel = State(initialValue: browserModel)
    _router = State(initialValue: AppRouter(browserModel: browserModel))
  }

  private var roundsBadgeCount: Int { RoundsProjection(sources: sources, stays: stays, now: .now).badgeCount }
  /// Everything the booking events are computed from: a change to any of it reconciles the calendar.
  /// It holds the two settings, not the calendar they choose: finding that asks EventKit, too slow for every redraw.
  private struct BookingReconciliationKey: Equatable {
    let bookingCalendarID: String
    let myNewYorkCalendarID: String
    let places: [Place]
    let stays: [Stay]
    let planItems: [StayPlanItem]
    let outcomes: [TableOutcome]
  }
  private var bookingReconciliationKey: BookingReconciliationKey {
    BookingReconciliationKey(bookingCalendarID: bookingCalendarID, myNewYorkCalendarID: myNewYorkCalendarID,
      places: places, stays: stays, planItems: stayPlanItems, outcomes: tableOutcomes)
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
    let visit = WhatsOnProjection.visit(stays: stays, now: dateNow)
    Group {
      if horizontalSizeClass == .compact {
        TabView(selection: Binding(get: { router.phoneTab }, set: { router.selectPhoneTab($0) })) {
          ForEach(PhoneTab.all, id: \.self) { tab in
            switch tab {
            case let .screen(screen):
              navigationStack(for: screen)
                .tag(tab)
                .tabItem { Label(screen == .comingUp ? "Bookings" : screen.title(visit: visit), systemImage: screen.symbol) }
            case .more:
              moreStack(visit: visit, reviewCount: newBadgeCount)
                .tag(tab)
                .tabItem { Label("More", systemImage: "ellipsis") }
                .badge(roundsBadgeCount + newBadgeCount)
            }
          }
        }
      } else {
        NavigationSplitView(columnVisibility: $router.columnVisibility) {
          List(selection: $router.selection) {
            ForEach(AppScreen.sidebarSections) { section in
              Section {
                ForEach(section.screens) { screen in
                  HStack {
                    Label(screen.title(visit: visit), systemImage: screen.symbol)
                    Spacer()
                    if screen == .capture, roundsBadgeCount > 0 {
                      Text(roundsBadgeCount.formatted()).font(.caption).foregroundStyle(.secondary)
                    } else if screen == .new, newBadgeCount > 0 {
                      Text(newBadgeCount.formatted()).font(.caption).foregroundStyle(.secondary)
                    }
                  }
                }
              } header: {
                if let title = section.title { Text(title) }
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
    let calendarID = BookingReminderCalendarChoices.calendarID(
      bookingCalendarID: bookingCalendarID, myNewYorkCalendarID: myNewYorkCalendarID,
      calendars: calendarReader.calendars())
    let data = bookingEventIdentifiers.data(using: .utf8) ?? Data()
    var identifiers = (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    let openings = StayOpenings(places: places, stays: stays, planItems: stayPlanItems, outcomes: tableOutcomes,
      now: dateNow)
    let desired = calendarID.isEmpty
      ? [] : BookingCalendarPlan.desired(openings: openings.pinned, tries: openings.tries, now: dateNow)
    do {
      try AppEventReconciler(writer: calendarWriter).reconcile(
        desired: desired, calendarID: calendarID, now: dateNow, storedIdentifiers: &identifiers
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
    case .whileHere: WhileHereScreen()
    case .comingUp: WhatsOnScreen(filter: $filter, now: dateNow)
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

  private func moreStack(visit: WhatsOnProjection.WhileHere, reviewCount: Int) -> some View {
    NavigationStack(path: Binding(get: { router.morePath }, set: { router.setMorePath($0) })) {
      List(PhoneTab.moreScreens) { screen in
        NavigationLink(value: screen) {
          HStack {
            Label(screen.title(visit: visit), systemImage: screen.symbol)
            Spacer()
            let count = screen == .new ? reviewCount : screen == .capture ? roundsBadgeCount : 0
            if count > 0 { Text(count.formatted()).font(.caption).foregroundStyle(.secondary) }
          }
        }
      }
      .navigationTitle("More")
      .navigationDestination(for: AppScreen.self) { destination(for: $0) }
    }
  }

  private var defaultScreen: AppScreen {
    let hasCurrentStay = WhatsOnProjection.currentStay(in: stays, now: .now, calendar: .current) != nil
    return hasCurrentStay ? .whileHere : .comingUp
  }
}

private extension WhatsOnProjection {
  /// What the trip tab shows: the sidebar, the tab bar and the screen all build it here.
  static func visit(stays: [Stay], now: Date) -> WhileHere {
    WhatsOnProjection(listings: [], sources: [], stays: stays, reactions: [], now: now, calendar: .newYork).whileHere
  }
}

private struct WhileHereScreen: View {
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays: [Stay]
  @Dependency(\.date.now) private var now

  var body: some View {
    let visit = WhatsOnProjection.visit(stays: stays, now: now)
    switch visit {
    case let .here(group):
      if let stay = group.stay { StayPlanView(stay: stay, whileHere: .current(title: visit.title)) }
    case let .next(group, daysUntil):
      if let stay = group.stay {
        StayPlanView(stay: stay, whileHere: .next(title: visit.title, daysUntil: daysUntil))
      }
    case .noStay:
      ContentUnavailableView {
        Label("No stay planned", systemImage: "house")
      } actions: {
        NavigationLink("Add stay", destination: StaysView(showEditorOnAppear: true))
      }
      .navigationTitle(visit.title)
    }
  }
}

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

struct ListingDetailView: View {
  @Environment(AppRouter.self) private var router
  let item: WhatsOnItem
  @FetchAll(Reaction.none) private var reactions: [Reaction]
  @FetchAll(Source.none) private var listingSources: [Source]
  @FetchAll private var listingTasteNotes: [TasteNote]
  @FetchAll private var listingPeople: [Person]
  @FetchAll(ArtistPlay.canonical) private var artistPlays
  @State private var note: String
  @State private var tasteNoteDestination: TasteNoteDestination?
  @State private var choosingNight = false
  @State private var nightKind: ReactionKind = .booked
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
          let line = ArtistPlaysLookup(plays: artistPlays, householdID: householdID).line(for: item.listing) {
          Text(line).font(.caption).foregroundStyle(.secondary)
        }
        LabeledContent("When", value: ListingDisplay.listingDate(item.listing))
          .modifier(ListingGettingHome(listing: item.listing, style: .listingDetail))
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
          Button {
            if kind == .booked && item.originalListing.closesAt != nil { nightKind = .booked; choosingNight = true }
            else { save(kind) }
          } label: {
            HStack {
              Text(kind.title)
              Spacer()
              if currentReaction?.kind == kind { Image(systemName: "checkmark.circle.fill") }
            }
          }
          .accessibilityAddTraits(currentReaction?.kind == kind ? .isSelected : [])
          .disabled(kind == .went && item.listing.startsAt > .now)
        }
        if item.originalListing.closesAt != nil && (currentReaction?.kind == .booked || currentReaction?.kind == .went) {
          Button("Your night") { nightKind = currentReaction?.kind ?? .booked; choosingNight = true }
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
    .sheet(isPresented: $choosingNight) {
      BookingNightSheet(listing: item.originalListing, selected: currentReaction?.attendsAt) { night in
        save(nightKind, night: night, preserveNight: false)
      }
    }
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

  private func save(_ kind: ReactionKind, night: Date? = nil, preserveNight: Bool = true) {
    @Dependency(\.defaultDatabase) var database
    let reaction = Reaction(
      id: currentReaction?.id ?? UUID(), listingID: item.listing.id, kind: kind,
      note: note.isEmpty ? nil : note,
      authorID: UUID(uuidString: currentPersonIDString),
      updatedAt: .now, attendsAt: night
    )
    Task {
      do { try await database.write { db in try Reaction.upsertForListing(reaction, preserveNight: preserveNight, in: db) } }
      catch { errorMessage = error.localizedDescription; showingError = true }
    }
  }

  private func saveNote() {
    guard let kind = currentReaction?.kind else { return }
    save(kind)
  }

}

private extension Calendar {
  static var newYork: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }
}

private func nyWeekdayDate(_ date: Date) -> String {
  let formatter = DateFormatter()
  formatter.timeZone = Calendar.newYork.timeZone
  formatter.dateFormat = "EEEE, MMM d"
  return formatter.string(from: date)
}

