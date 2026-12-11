import BrightLightsSchema
import BrightLightsPlaces
import Dependencies
import CalendarKit
import CalendarKitEventKit
import EventKit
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
  let initialStay: Stay
  @Environment(\.scenePhase) private var scenePhase
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays: [Stay]
  @FetchAll private var places: [Place]
  @FetchAll private var planItems: [StayPlanItem]
  @FetchAll private var visits: [PlaceVisit]
  @FetchAll(Listing.canonical) private var listings: [Listing]
  @FetchAll(Source.active.order(by: \.name)) private var sources: [Source]
  @FetchAll private var reactions: [Reaction]
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var dateNow
  @Dependency(\.calendarReader) private var calendarReader
  @Dependency(\.calendarTintClient) private var calendarTintClient
  @Shared(.currentPersonID) private var currentPersonIDString
  @Shared(.appStorage("brightLightsReadCalendar")) private var readCalendarID = ""
  @Shared(.appStorage("brightLightsCalendarDismissals")) private var dismissalData = "{}"
  @State private var errandsModel = StayErrandsModel()
  @State private var editingPin: StayPlanPlace?
  @State private var visitingPlace: StayPlanPlace?
  @State private var showingMoveConfirmation = false
  @State private var errorMessage: String?
  @State private var calendarRead: CalendarRead = .unavailable(.noCalendarChosen)
  @State private var calendarTintHex: String?
  @State private var selectedCalendarEvent: CalendarObservedEvent?

  init(stay: Stay) { initialStay = stay }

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

  var body: some View {
    let projection = makeProjection()
    let calendarProjection = makeCalendarProjection(projection)
    let matchedPlaceIDs = Set(calendarProjection.days.flatMap(\.events).compactMap(\.matchedPlaceID))
    let matchedListingIDs = Set(calendarProjection.days.flatMap(\.events).compactMap(\.matchedListingID))
    List {
      ForEach(projection.days) { day in
        let dayErrands = errandsModel.errands(on: day.date, during: stay, among: stays, now: dateNow)
        let calendarDay = calendarProjection.days.first { $0.date == day.date }
        Section(dayTitle(day.date)) {
          #if os(iOS)
            if day.id == projection.days.first?.id, let unavailable = calendarProjection.unavailable {
              Text(unavailableCalendarMessage(unavailable)).font(.subheadline).foregroundStyle(.secondary)
            }
          #endif
          if let calendarDay {
            ForEach(calendarDay.events) { row in calendarEventRow(row) }
          }
          ForEach(dayErrands) { errand in errandRow(errand) }
          ForEach(day.bookings) { item in
            NavigationLink { ListingDetailView(item: item) } label: {
              VStack(alignment: .leading, spacing: 3) {
                HStack {
                  if matchedListingIDs.contains(item.id) {
                    Image(systemName: "calendar").foregroundStyle(.secondary)
                  }
                  Text(item.listing.title).font(.headline)
                }
                Text("\(ListingDisplay.newYorkDateTime(item.listing.startsAt)) · \(item.sourceName)")
                  .font(.subheadline).foregroundStyle(.secondary)
              }
            }
          }
          ForEach(day.places) { planned in placeRow(planned, calendarMatchedPlaceIDs: matchedPlaceIDs) }
          #if os(iOS)
            if calendarProjection.unavailable == nil, calendarDay?.events.isEmpty != false,
              day.bookings.isEmpty && day.places.isEmpty && dayErrands.isEmpty {
              Text("Nothing planned").font(.subheadline).foregroundStyle(.secondary)
            }
          #else
            if calendarDay?.events.isEmpty != false, day.bookings.isEmpty && day.places.isEmpty && dayErrands.isEmpty {
              Text("Nothing planned").font(.subheadline).foregroundStyle(.secondary)
            }
          #endif
        }
      }
      Section {
        let undatedErrands = errandsModel.undatedErrands(for: stay, among: stays, now: dateNow)
        ForEach(undatedErrands) { errand in errandRow(errand) }
        if projection.thisStay.isEmpty && undatedErrands.isEmpty {
          Text("No places pinned yet").foregroundStyle(.secondary)
        } else {
          ForEach(projection.thisStay) { planned in placeRow(planned, calendarMatchedPlaceIDs: matchedPlaceIDs) }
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
    .navigationTitle("Plan · \(stayTitle(stay))")
    .task(id: errandsModel.selectedListID) { await errandsModel.task() }
    .task(id: readCalendarID) { await readStayCalendar() }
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
    .sheet(item: $editingPin) { planned in
      NavigationStack {
        AddPlaceToStayView(place: planned.place, editing: stay, day: planned.item.day, meal: planned.item.meal)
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

  @ViewBuilder
  private func calendarEventRow(_ row: StayCalendarProjection.Row) -> some View {
    HStack(spacing: 10) {
      Button { openCalendarEvent(row.event) } label: {
        HStack(alignment: .top, spacing: 8) {
          Image(systemName: "calendar").foregroundStyle(Color(hexRGB: calendarTintHex) ?? .secondary)
          VStack(alignment: .leading, spacing: 3) {
            Text(row.event.title)
            if !row.isAllDay, let start = row.start {
              Text(start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: Calendar.newYork.timeZone)))
                .font(.caption).foregroundStyle(.secondary)
            } else {
              Text("All day").font(.caption).foregroundStyle(.secondary)
            }
            if let location = row.event.location, !location.isEmpty {
              Text(location).font(.caption).foregroundStyle(.secondary)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .buttonStyle(.plain)
      if let offer = row.offer {
        switch offer {
        case let .markBooked(listingID):
          Button("Mark booked") { markBooked(listingID) }.buttonStyle(.bordered)
        case let .pinPlace(placeID, day, meal):
          if let place = places.first(where: { $0.id == placeID }) {
            Button("Put \(place.name) on \(day.formatted(Date.FormatStyle(date: .complete, time: .omitted, timeZone: Calendar.newYork.timeZone).weekday(.wide)))\(meal.map { ", \($0.title.lowercased())" } ?? "")") {
              pin(place, day: day, meal: meal)
            }.buttonStyle(.bordered)
          }
        }
      }
    }
    .contextMenu {
      if row.offer != nil { Button("Not this", systemImage: "xmark") { dismiss(row.event) } }
      Button("Open in Calendar", systemImage: "arrow.up.forward.app") { openCalendarEvent(row.event) }
    }
  }

  private func readStayCalendar() async {
    #if os(iOS)
      guard !readCalendarID.isEmpty else {
        calendarRead = .unavailable(.noCalendarChosen); calendarTintHex = nil; return
      }
      calendarTintHex = calendarTintClient.colorHex(readCalendarID)
      let start = CalendarCivilDate(stay.arrivesOn, calendar: .newYork)
      let range = stay.dayRange(calendar: .newYork)
      let count = Calendar.newYork.dateComponents([.day], from: range.lowerBound, to: range.upperBound).day.map { $0 + 1 } ?? 1
      guard let span = CalendarDaySpan(start: start, dayCount: count) else {
        calendarRead = .unavailable(.failed("The requested calendar span is invalid.")); return
      }
      calendarRead = calendarReader.read(span: span, calendarID: readCalendarID, in: Calendar.newYork.timeZone)
      pruneDismissals()
    #else
      calendarRead = .unavailable(.noCalendarChosen)
    #endif
  }

  private func unavailableCalendarMessage(_ reason: CalendarUnavailable) -> String {
    switch reason {
    case .noCalendarChosen, .calendarMissing: "Choose a calendar in Settings to see it here"
    case .noAccess: "Allow calendar access in Settings"
    case .failed: "Can't read the calendar right now"
    }
  }

  private func readDismissals() -> [String: Date] {
    guard let data = dismissalData.data(using: .utf8),
      let values = try? JSONDecoder().decode([String: Date].self, from: data) else { return [:] }
    return values
  }

  private func saveDismissals(_ values: [String: Date]) {
    guard let data = try? JSONEncoder().encode(values), let value = String(data: data, encoding: .utf8) else { return }
    $dismissalData.withLock { $0 = value }
  }

  private func dismiss(_ event: CalendarObservedEvent) {
    var values = readDismissals()
    values[StayCalendarProjection.dismissalKey(for: event)] = dateNow
    saveDismissals(values)
  }

  private func pruneDismissals() {
    let cutoff = Calendar.newYork.date(byAdding: .day, value: -120, to: dateNow) ?? .distantPast
    let values = readDismissals().filter { $0.value >= cutoff }
    saveDismissals(values)
  }

  private func markBooked(_ listingID: UUID) {
    guard listings.contains(where: { $0.id == listingID }) else { return }
    let reaction = Reaction(
      id: UUID(), listingID: listingID, kind: .booked,
      note: reactions.first(where: { $0.listingID == listingID })?.note,
      authorID: UUID(uuidString: currentPersonIDString), updatedAt: dateNow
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
      if let url = URL(string: "calshow:\(Int(start.timeIntervalSince1970))") {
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

  @ViewBuilder
  private func placeRow(_ planned: StayPlanPlace, calendarMatchedPlaceIDs: Set<UUID> = []) -> some View {
    HStack(spacing: 10) {
      NavigationLink { PlaceDetailView(place: planned.place) } label: {
        VStack(alignment: .leading, spacing: 3) {
          HStack {
            if calendarMatchedPlaceIDs.contains(planned.place.id) {
              Image(systemName: "calendar").foregroundStyle(.secondary)
            }
            Text(planned.place.name)
          }
          if let meal = planned.item.meal {
            Text(meal.title).font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      Spacer()
      if let visit = planned.visit {
        NavigationLink { PlaceDetailView(place: planned.place) } label: {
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
    .contextMenu {
      Button("Change day or meal", systemImage: "pencil") { editingPin = planned }
      if planned.visit != nil {
        Button("Log another visit", systemImage: "plus") { visitingPlace = planned }
      }
      Button("Remove from stay", systemImage: "pin.slash", role: .destructive) { remove(planned) }
    }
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

  private func logVisit(_ place: Place, day: Date, meal: Meal?, note: String, verdict: Verdict?) {
    let visit = PlaceVisit(
      id: UUID(), placeID: place.id, day: day, meal: meal, note: note.isEmpty ? nil : note,
      authorID: UUID(uuidString: currentPersonIDString), createdAt: dateNow
    )
    Task {
      do { try await database.write { db in try PlaceOperations.logVisit(visit, verdict: verdict, in: db) } }
      catch { errorMessage = error.localizedDescription }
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
