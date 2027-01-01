import BrightLightsPlaces
import BrightLightsTaste
import Dependencies
import CalendarKit
import CalendarKitEventKit
import EventKit
import SQLiteData
import Sharing
import SwiftUI
import BrightLightsSchema

struct StaysView: View {
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays
  @FetchAll private var places: [Place]
  @FetchAll private var planItems: [StayPlanItem]
  @FetchAll private var tableOutcomes: [TableOutcome]
  @FetchAll private var visits: [PlaceVisit]
  @FetchAll(Listing.canonical) private var listings: [Listing]
  @FetchAll(Source.canonical) private var sources: [Source]
  /// Every source, duplicates and retired ones too: a recap tells a listing from its taste record by its source.
  @FetchAll private var recapSources: [Source]
  @FetchAll private var reactions: [Reaction]
  @FetchAll private var tasteRecords: [TasteRecord]
  @FetchAll private var facets: [PlaceFacet]
  @FetchAll private var labels: [PlaceLabel]
  @FetchAll private var labelAssignments: [PlaceLabelAssignment]
  @FetchAll private var placeLists: [PlaceList]
  @FetchAll private var listEntries: [PlaceListEntry]
  @Environment(\.scenePhase) private var scenePhase
  @Dependency(\.calendarReader) private var calendarReader
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var dateNow
  @Shared(.appStorage("brightLightsReadCalendar")) private var readCalendarID = ""
  @Shared(.appStorage("brightLightsMyNewYorkCalendar")) private var newYorkCalendarID = ""
  @Shared(.appStorage("brightLightsCalendarDismissals")) private var dismissalData = "{}"
  @State private var editingStay: Stay?
  @State private var editingSuggestion: StaySuggestionDraft?
  @State private var isCreating = false
  @State private var deletingStay: Stay?
  @State private var showingDeleteConfirmation = false
  @State private var showPast = false
  @State private var showingDeleteError = false
  @State private var deleteError = ""
  @State private var showingStayError = false
  @State private var stayError = ""
  @State private var calendarPair = PairedCalendarRead(shared: .unavailable(.noCalendarChosen), newYork: .unavailable(.noCalendarChosen))

  init(showEditorOnAppear: Bool = false) {
    if showEditorOnAppear { _isCreating = State(initialValue: true) }
  }

  private var today: Date { Calendar.newYork.startOfDay(for: dateNow) }
  private var future: [Stay] { stays.filter { StayWindows.lastDay(of: $0, calendar: .newYork) >= today } }
  private var past: [Stay] { stays.filter { StayWindows.lastDay(of: $0, calendar: .newYork) < today } }

  private var calendarRequest: CalendarRequest {
    let span = StayCardCalendarSpan(stays: stays, now: dateNow, calendar: .newYork)
    return CalendarRequest(id: readCalendarID, newYorkID: newYorkCalendarID, start: span.start, dayCount: span.dayCount)
  }

  private var upcomingCalendarRead: CalendarRead {
    upcomingPair.all
  }

  private var upcomingPair: PairedCalendarRead {
    let span = StayCardCalendarSpan(stays: stays, now: dateNow, calendar: .newYork)
    var pair = calendarPair
    pair.shared = span.upcoming(pair.shared, calendar: .newYork)
    pair.newYork = span.upcoming(pair.newYork, calendar: .newYork)
    return pair
  }

  private var timeline: [StaysEntry] {
    var entries = future.map(StaysEntry.stay)
    entries += weeksBetween.map(StaysEntry.gap)
    return entries.sorted {
      if $0.firstDay != $1.firstDay { return $0.firstDay < $1.firstDay }
      if $0.isStay != $1.isStay { return $0.isStay }
      return $0.id < $1.id
    }
  }

  private var weeksBetween: [WeeksBetween.Gap] {
    #if os(iOS)
      guard case .events = upcomingPair.shared else { return [] }
      let trips = AwayTrips.trips(from: upcomingPair.shared, stays: stays, today: today, calendar: .newYork)
      return WeeksBetween.gaps(stays: stays, trips: trips, today: today, calendar: .newYork)
    #else
      return []
    #endif
  }

  var body: some View {
    List {
      #if os(iOS)
      if readCalendarID.isEmpty && newYorkCalendarID.isEmpty {
        Section { Text(StayCalendarProjection.unavailableMessage(for: .noCalendarChosen)).font(.subheadline).foregroundStyle(.secondary) }
      }
      ForEach(calendarPair.problems, id: \.self) { problem in
        Section { Text(problem).font(.subheadline).foregroundStyle(.secondary) }
      }
      if !suggestions.isEmpty {
        Section("From your calendar") {
          ForEach(suggestions) { suggestion in suggestionRow(suggestion) }
        }
      }
      #endif
      let windows = nextWindows
      // When to come next leads only when a week stands out; otherwise it follows the stays (ADR-0008 Amendment 6).
      if windows.standsOut {
        NextStaySection(
          projection: windows, sources: sources, reactions: reactions, calendarRead: upcomingPair.shared,
          onAdd: { candidate in
            editingSuggestion = StaySuggestionDraft(
              stay: nil, arrival: candidate.start, departureKind: .tentative, departure: candidate.end
            )
          }
        )
      }
      if future.isEmpty {
        Section {
          ContentUnavailableView("No stays planned", systemImage: "house", description: Text("Add a stay to see what's on while you're in New York."))
        }
      }
      ForEach(timeline) { entry in
        switch entry {
        case let .stay(stay):
          Section { stayCard(stay) }
        case let .gap(gap):
          Section {
            Text("\(gap.homeDays) of \(gap.totalDays) days at home")
              .font(.subheadline).foregroundStyle(.primary)
              .listRowBackground(Color.clear).listRowSeparator(.hidden)
            ForEach(gap.weeks) { week in
              WeekBetweenRow(week: week, calendar: .newYork)
                .environment(\.defaultMinListRowHeight, 0)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
          }
        }
      }
      if !windows.standsOut {
        NoWeekStandsOutSection(projection: windows, calendarRead: upcomingPair.shared)
      }
      if !past.isEmpty {
        Section {
          DisclosureGroup("Past stays (\(past.count))", isExpanded: $showPast) {
            ForEach(past.reversed()) { stay in stayRow(stay) }
          }
        }
      }
    }
    .navigationTitle("All Visits")
    .task(id: calendarRequest) { await readCalendar() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await readCalendar() } }
    }
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button { isCreating = true } label: { Label("Add stay", systemImage: "plus") }
      }
    }
    .sheet(isPresented: $isCreating) { StayEditorView(stay: nil, stays: stays) }
    .sheet(item: $editingStay) { stay in StayEditorView(stay: stay, stays: stays) }
    .sheet(item: $editingSuggestion) { draft in
      StayEditorView(
        stay: draft.stay, stays: stays, initialArrival: draft.arrival,
        initialDepartureKind: draft.departureKind, initialDeparture: draft.departure
      )
    }
    .confirmationDialog("Delete this stay?", isPresented: $showingDeleteConfirmation, presenting: deletingStay) { stay in
      Button("Delete Stay", role: .destructive) { delete(stay) }
      Button("Cancel", role: .cancel) {}
    } message: { stay in Text("This stay's plan of pinned places is deleted too. Listings and reactions will stay in Bright Lights.") }
    .alert("Couldn't delete stay", isPresented: $showingDeleteError) {
      Button("OK", role: .cancel) {}
    } message: { Text(deleteError) }
    .alert("Stay couldn't be saved", isPresented: $showingStayError) {
      Button("OK", role: .cancel) {}
    } message: { Text(stayError) }
  }

  private var suggestions: [StayCalendarSuggestions.Suggestion] {
    StayCalendarSuggestions.suggestions(
      from: upcomingCalendarRead, stays: stays, dismissed: Set(readDismissals().keys), calendar: .newYork,
      newYorkEventKeys: Set(upcomingPair.newYorkOnly.map { StayCalendarProjection.dismissalKey(for: $0) })
    )
  }

  private var nextWindows: NextStayWindows {
    NextStayWindows.make(
      listings: listings, sources: sources, reactions: reactions, tasteRecords: tasteRecords,
      places: places, stays: stays, blockedDays: HomeCommitments.blockedDays(
        from: upcomingPair.shared, listings: listings, places: places, sources: sources, reactions: reactions, calendar: .newYork
      ), today: dateNow, calendar: .newYork
    )
  }

  @ViewBuilder
  private func suggestionRow(_ suggestion: StayCalendarSuggestions.Suggestion) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(suggestionTitle(suggestion.action)).font(.headline)
      Text(suggestion.event.title).font(.subheadline).foregroundStyle(.secondary)
      HStack {
        Button(suggestionButtonTitle(suggestion.action)) { accept(suggestion) }
          .buttonStyle(.borderedProminent)
        Button("Not this", role: .cancel) { dismiss(suggestion.event) }
          .buttonStyle(.bordered)
      }
    }
    .padding(.vertical, 3)
    .contextMenu { Button("Not this", systemImage: "xmark") { dismiss(suggestion.event) } }
  }

  private func suggestionTitle(_ action: StayCalendarSuggestions.Action) -> String {
    switch action {
    case let .start(arrival): "Start a stay on \(nyMonthDay(arrival))"
    case let .setDeparture(_, date): "Set departure to \(nyMonthDay(date))"
    case let .addSpan(arrival, departure): "Add a stay \(nyMonthDay(arrival))–\(nyMonthDay(departure))"
    }
  }

  private func suggestionButtonTitle(_ action: StayCalendarSuggestions.Action) -> String {
    if case .setDeparture = action { "Set departure" } else { "Add stay" }
  }

  private func readCalendar() async {
    #if os(iOS)
      let request = calendarRequest
      guard let span = CalendarDaySpan(
        start: CalendarCivilDate(request.start, calendar: .newYork), dayCount: request.dayCount
      ) else {
        calendarPair = PairedCalendarRead(shared: .unavailable(.failed("The requested calendar span is invalid.")), newYork: .unavailable(.failed("The requested calendar span is invalid.")))
        return
      }
      calendarPair = readCalendarPair(reader: calendarReader, sharedID: request.id, newYorkID: request.newYorkID, span: span)
      pruneDismissals()
    #else
      calendarPair = PairedCalendarRead(shared: .unavailable(.noCalendarChosen), newYork: .unavailable(.noCalendarChosen))
    #endif
  }

  private func accept(_ suggestion: StayCalendarSuggestions.Suggestion) {
    let arrival: Date
    let departure: StayDeparture
    let stayToEdit: Stay?
    switch suggestion.action {
    case let .start(date):
      arrival = date; departure = .open; stayToEdit = nil
    case let .addSpan(start, end):
      arrival = start; departure = .tentative(end); stayToEdit = nil
    case let .setDeparture(stayID, date):
      guard let stay = stays.first(where: { $0.id == stayID }) else { return }
      arrival = stay.arrivesOn; departure = .booked(date); stayToEdit = stay
    }
    do {
      try StayRules.validate(
        arrival: arrival, departure: departure, editing: stayToEdit?.id,
        against: stays, calendar: .newYork
      )
      Task {
        do {
          try await database.write { db in
            let sharing = try Household.sharingLookup(in: db)
            let household = try Household.ensureDefault(in: db, sharing: sharing)
            let value = Stay(
              id: stayToEdit?.id ?? UUID(), householdID: stayToEdit?.householdID ?? household.id,
              arrivesOn: StayRules.normalized(arrival, calendar: .newYork), departure: departure
            )
            try Stay.upsert { Stay.Draft(value) }.execute(db)
          }
        } catch {
          stayError = error.localizedDescription
          showingStayError = true
        }
      }
    } catch {
      editingSuggestion = StaySuggestionDraft(
        stay: stayToEdit, arrival: arrival, departureKind: departure.kind,
        departure: departure.date ?? arrival
      )
    }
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

  private func stayCard(_ stay: Stay) -> some View {
    let plan = StayPlanProjection(
      stay: stay, stays: stays, places: places, planItems: planItems, visits: visits,
      listings: listings, sources: sources, reactions: reactions, now: dateNow, calendar: .newYork
    )
    let calendar = StayCalendarProjection(
      read: calendarPair.all, stay: stay, plan: plan, places: places, listings: listings, sources: sources,
      reactions: reactions, dismissed: Set(readDismissals().keys), calendar: .newYork
    )
    let days = StayGlance.days(
      plan: plan, calendar: calendar, newYork: .newYork, places: places, outcomes: tableOutcomes)
    let line = StayTripLine.visit(
      stay: stay, nights: NightCount(days: days, stay: stay),
      summary: StayGlance.summary(plan: plan, calendar: calendar, outcomes: tableOutcomes.filter { $0.stayID == stay.id }),
      isCurrentOrNext: stay.id == future.first?.id, now: dateNow
    )
    return StayGlanceCard(
      stay: stay, days: days, running: plan.running.map { $0.listing.title },
      extraDay: plan.extraDay.map { (date: $0.date, titles: $0.items.map { $0.listing.title }) },
      line: line, today: today, calendar: .newYork,
      onEdit: { editingStay = stay }, onDelete: { requestDelete(stay) }
    )
  }

  private func stayRow(_ stay: Stay) -> some View {
    let ended = stay.dayRange(calendar: .newYork).upperBound < Calendar.newYork.startOfDay(for: dateNow)
    let recap = ended ? StayRecap.make(
      stay: stay, listings: listings, reactions: reactions, tasteRecords: tasteRecords, sources: recapSources, visits: visits, places: places,
      facets: facets, labels: labels, assignments: labelAssignments, lists: placeLists, entries: listEntries,
      calendar: .newYork
    ) : nil
    return NavigationLink { StayPlanView(stay: stay) } label: {
      VStack(alignment: .leading, spacing: 4) {
        Text(StayWindows.title(stay, calendar: .newYork)).font(.headline)
        Text(stay.departureKind == .booked ? "Booked" : stay.departureKind == .tentative ? "Tentative" : "Open departure")
          .font(.subheadline).foregroundStyle(.secondary)
        if let recap, !recap.isEmpty { Text(recap.headline).font(.caption).foregroundStyle(.secondary) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .contextMenu {
      Button("Edit stay", systemImage: "pencil") { editingStay = stay }
      Button("Delete stay", systemImage: "trash", role: .destructive) { requestDelete(stay) }
    }
  }

  private func requestDelete(_ stay: Stay) {
    deletingStay = stay
    showingDeleteConfirmation = true
  }

  private func delete(_ stay: Stay) {
    @Dependency(\.defaultDatabase) var database
    Task {
      do { try await database.write { db in try Stay.find(stay.id).delete().execute(db) } }
      catch { deleteError = error.localizedDescription; showingDeleteError = true }
    }
  }
}

private struct CalendarRequest: Equatable {
  let id: String
  let newYorkID: String
  let start: Date
  let dayCount: Int
}

private enum StaysEntry: Identifiable {
  case stay(Stay)
  case gap(WeeksBetween.Gap)

  var id: String {
    switch self {
    case let .stay(stay): "stay|\(stay.id.uuidString)"
    case let .gap(gap): "gap|\(gap.id.timeIntervalSince1970)"
    }
  }

  var firstDay: Date {
    switch self {
    case let .stay(stay): Calendar.newYork.startOfDay(for: stay.arrivesOn)
    case let .gap(gap): gap.firstDay
    }
  }

  var isStay: Bool {
    if case .stay = self { true } else { false }
  }
}

private struct NextStaySection: View {
  let projection: NextStayWindows
  let sources: [Source]
  let reactions: [Reaction]
  let calendarRead: CalendarRead
  let onAdd: (NextStayWindows.Candidate) -> Void

  var body: some View {
    Section("When to come next") {
      ForEach(projection.candidates) { candidate in
        VStack(alignment: .leading, spacing: 7) {
          NavigationLink {
            NextStayCandidateView(candidate: candidate, sources: sources, reactions: reactions)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text("\(nyMonthDay(candidate.start))–\(nyMonthDay(candidate.end))").font(.headline)
              Text(candidate.summary).font(.subheadline).foregroundStyle(.secondary)
              ForEach(candidate.items.prefix(3)) { item in
                Text(item.reason).font(.caption).foregroundStyle(.secondary)
              }
              if let stretch = candidate.stretch { Text(stretch).font(.caption) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
          }
          Button("Add this stay") { onAdd(candidate) }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 3)
      }
      RuledOutWeeks(projection: projection, calendarRead: calendarRead)
    }
  }
}

/// With no week standing out, one quiet line after the stays.
private struct NoWeekStandsOutSection: View {
  let projection: NextStayWindows
  let calendarRead: CalendarRead

  var body: some View {
    Section {
      Group {
        Label("No week stands out yet. Little we'd want is announced that far ahead.", systemImage: "sparkle.magnifyingglass")
          .font(.subheadline).foregroundStyle(.secondary)
        RuledOutWeeks(projection: projection, calendarRead: calendarRead)
      }
      .listRowBackground(Color.clear)
      .listRowSeparator(.hidden)
    }
  }
}

private struct RuledOutWeeks: View {
  let projection: NextStayWindows
  let calendarRead: CalendarRead

  var body: some View {
    if case .events = calendarRead {
      if !projection.ruledOut.isEmpty {
        NavigationLink(
          "\(projection.ruledOut.count) \(projection.ruledOut.count == 1 ? "week" : "weeks") ruled out by the calendar"
        ) {
          RuledOutWeeksView(weeks: projection.ruledOut)
        }
        .font(.subheadline)
      }
    } else {
      Text("Shared calendar not read; weeks aren't checked against it.")
        .font(.footnote).foregroundStyle(.secondary)
    }
  }
}

private struct RuledOutWeeksView: View {
  let weeks: [NextStayWindows.RuledOut]

  var body: some View {
    List(weeks) { week in
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text("\(nyMonthDay(week.start))–\(nyMonthDay(week.end))")
        Text("· \(week.title)").foregroundStyle(.secondary)
      }
    }
    .navigationTitle("Weeks ruled out")
  }
}

private struct NextStayCandidateView: View {
  let candidate: NextStayWindows.Candidate
  let sources: [Source]
  let reactions: [Reaction]

  var body: some View {
    List(candidate.items) { item in
      switch item.value {
      case let .listing(listing):
        let sourceName = sources.first(where: { $0.id == listing.sourceID })?.name ?? "Unknown venue"
        let reaction = WhatsOnProjection.latestReaction(in: reactions.filter { $0.listingID == listing.id })
        NavigationLink {
          ListingDetailView(item: WhatsOnItem(
            listing: listing.asAttending(reaction), sourceName: sourceName, reaction: reaction, badge: nil,
            originalListing: listing
          ))
        } label: {
          Text(item.reason)
        }
      case let .place(place):
        NavigationLink { PlaceDetailView(place: place) } label: {
          Text(item.reason)
        }
      }
    }
    .navigationTitle("\(nyMonthDay(candidate.start))–\(nyMonthDay(candidate.end))")
  }
}

private func nyMonthDay(_ date: Date) -> String {
  let formatter = DateFormatter()
  formatter.timeZone = Calendar.newYork.timeZone
  formatter.dateFormat = "MMM d"
  return formatter.string(from: date)
}

private struct StayEditorView: View {
  let stay: Stay?
  let stays: [Stay]
  @Environment(\.dismiss) private var dismiss
  @State private var arrival: Date
  @State private var departureKind: StayDepartureKind
  @State private var departure: Date
  @State private var showingError = false
  @State private var errorMessage = ""

  init(
    stay: Stay?, stays: [Stay], initialArrival: Date? = nil,
    initialDepartureKind: StayDepartureKind? = nil, initialDeparture: Date? = nil
  ) {
    self.stay = stay
    self.stays = stays
    _arrival = State(initialValue: initialArrival ?? stay?.arrivesOn ?? .now)
    _departureKind = State(initialValue: initialDepartureKind ?? stay?.departureKind ?? .booked)
    _departure = State(initialValue: initialDeparture ?? stay?.departsOn ?? Calendar.newYork.date(byAdding: .day, value: 7, to: .now)!)
  }

  var body: some View {
    NavigationStack {
      Form {
        DatePicker("Arrive", selection: $arrival, displayedComponents: .date)
        Picker("Departure", selection: $departureKind) {
          Text("Booked").tag(StayDepartureKind.booked)
          Text("Tentative").tag(StayDepartureKind.tentative)
          Text("Open").tag(StayDepartureKind.open)
        }
        if departureKind != .open {
          DatePicker("Leave", selection: $departure, in: departureRangeStart..., displayedComponents: .date)
        }
      }
      .environment(\.calendar, Calendar.newYork)
      .environment(\.timeZone, Calendar.newYork.timeZone)
      .navigationTitle(stay == nil ? "New stay" : "Edit stay")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
      }
      .alert("Stay couldn't be saved", isPresented: $showingError) { Button("OK", role: .cancel) {} } message: { Text(errorMessage) }
    }
  }

  private var departureRangeStart: Date {
    StayRules.normalized(arrival, calendar: Calendar.newYork)
  }

  private func save() {
    let calendar = Calendar.newYork
    let arrival = StayRules.normalized(arrival, calendar: calendar)
    let normalizedDeparture = StayRules.normalized(departure, calendar: calendar)
    let value: StayDeparture
    switch departureKind {
    case .booked: value = .booked(normalizedDeparture)
    case .tentative: value = .tentative(normalizedDeparture)
    case .open: value = .open
    }
    do {
      try StayRules.validate(arrival: arrival, departure: value, editing: stay?.id, against: stays, calendar: calendar)
    } catch StayValidationError.departureBeforeArrival {
      errorMessage = "Departure can't be before arrival."
      showingError = true
      return
    } catch let StayValidationError.overlaps(id) {
      let other = stays.first { $0.id == id }
      errorMessage = "This stay overlaps \(other.map { nyMonthDay($0.arrivesOn) } ?? "another stay")."
      showingError = true
      return
    } catch {
      errorMessage = error.localizedDescription
      showingError = true
      return
    }
    @Dependency(\.defaultDatabase) var database
    Task {
      do {
        let id = stay?.id ?? UUID()
        try await database.write { db in
          let sharing = try Household.sharingLookup(in: db)
          let household = try Household.ensureDefault(in: db, sharing: sharing)
          let updated = Stay(id: id, householdID: stay?.householdID ?? household.id, arrivesOn: arrival, departure: value)
          try Stay.upsert { Stay.Draft(updated) }.execute(db)
        }
        dismiss()
      } catch {
        errorMessage = error.localizedDescription
        showingError = true
      }
    }
  }
}

private struct StaySuggestionDraft: Identifiable {
  let id = UUID()
  let stay: Stay?
  let arrival: Date
  let departureKind: StayDepartureKind
  let departure: Date
}

private extension StayDeparture {
  var kind: StayDepartureKind {
    switch self {
    case .booked: .booked
    case .tentative: .tentative
    case .open: .open
    }
  }

  var date: Date? {
    switch self {
    case let .booked(date), let .tentative(date): date
    case .open: nil
    }
  }
}

private extension Calendar {
  static var newYork: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }
}

func readCalendarPair(reader: CalendarReader, sharedID: String, newYorkID: String, span: CalendarDaySpan) -> PairedCalendarRead {
  let sources = reader.calendars()
  func read(_ id: String) -> CalendarRead {
    reader.read(span: span, calendarID: id.isEmpty ? nil : id, in: Calendar.newYork.timeZone)
  }
  return PairedCalendarRead(
    shared: read(sharedID), newYork: read(newYorkID),
    sharedColor: sources.first { $0.id == sharedID }?.colorHex,
    newYorkColor: sources.first { $0.id == newYorkID }?.colorHex
  )
}
