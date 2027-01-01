import BrightLightsChecking
import BrightLightsPlaces
import BrightLightsSchema
import BrightLightsTaste
import CalendarKitEventKit
import CloudKit
import CloudSyncKit
import Dependencies
import LLMClientKit
import SQLiteData
import Sharing
import SwiftUI
#if os(macOS)
import ServiceManagement
#endif

#if os(iOS)
private let errandsPaneTitle = "Errands and calendar"
#else
private let errandsPaneTitle = "Errands"
#endif

private enum SettingsPane: CaseIterable, Identifiable {
  case sourcesAndChecking, household, tasteAndLabels, errandsAndCalendar, model, chatAccess, aboutAndDebug

  var id: Self { self }

  var title: String {
    switch self {
    case .sourcesAndChecking: "Sources and checking"
    case .household: "Household"
    case .tasteAndLabels: "Taste and labels"
    case .errandsAndCalendar: errandsPaneTitle
    case .model: "Model"
    case .chatAccess: "Chat access"
    case .aboutAndDebug: "About and debug"
    }
  }
}

struct SettingsView: View {
  @FetchAll private var households: [Household]
  @FetchAll private var people: [Person]
  @FetchAll(SyncMetadata.where { $0.recordType.eq("households") }) private var syncMetadata: [SyncMetadata]
  @FetchAll private var sources: [Source]
  @FetchAll(Source.active.order(by: \.name)) private var activeSources: [Source]
  @FetchAll private var tasteRecords: [TasteRecord]
  @Dependency(\.defaultDatabase) private var db
  @Dependency(\.defaultSyncEngine) private var syncEngine
  @Dependency(\.apiKeyStore) private var apiKeyStore
  #if os(macOS)
  @Environment(CheckerRuntime.self) private var checker
  #endif
  @State private var choosingApartment = false
  @State private var modelKey = ""
  @State private var savedModelKeyStatus: String?
  @State private var modelProvider: FrontierProvider = .anthropic
  @State private var showTakeover = false
  @State private var statusNote: String?
  @State private var syncStatusSummary = "Checking sync status…"
  @Shared(.appStorage(BrightLightsStorage.migrationNoticeDefaultsKey)) private var storeMigrationNotice = ""
  @State private var sharedRecord: SharedRecord?
  @State private var currentPersonNameDraft = ""
  @State private var savedPersonName: String?
  @State private var errandsModel = StayErrandsModel()
  @State private var showingErrandsListPicker = false
  @Shared(.checkerDeviceID) private var deviceIDString
  @Shared(.checkerEnabled) private var checkerEnabled
  @Shared(.checkerRegistrationError) private var checkerRegistrationError
  @Shared(.appStorage("BrightLightsCloudKitSyncEnabled")) private var syncEnabled = false
  @Shared(.chatSnapshotLastWritten) private var snapshotLastWritten
  @Shared(.chatSnapshotFailure) private var snapshotFailure
  @Shared(.chatSnapshotFailureDate) private var snapshotFailureDate

  private var household: Household? {
    households.isEmpty ? nil : Household.survivor(in: households) {
      Household.sharingState(of: $0, metadata: syncMetadata)
    }
  }
  private var sharing: HouseholdSharing {
    household.map { Household.sharingState(of: $0, metadata: syncMetadata) } ?? .private
  }
  private var deviceID: UUID? { UUID(uuidString: deviceIDString) }
  private var syncIsEnabled: Bool {
    BrightLightsSyncPolicy.isEnabled(debugOptIn: syncEnabled)
  }

  var body: some View {
    List(SettingsPane.allCases) { pane in
      NavigationLink {
        paneForm(pane)
      } label: {
        HStack {
          Text(pane.title)
          Spacer()
          if let summary = paneSummary(pane) {
            Text(summary).foregroundStyle(.secondary)
          }
        }
      }
      .accessibilityIdentifier("settings-pane-\(pane.title)")
    }
    .navigationTitle("Settings")
    .task { await refreshSyncStatus(); errandsModel.refreshLists() }
    .onChange(of: syncEngine.isSynchronizing) { _, _ in
      Task { await refreshSyncStatus() }
    }
  }

  private func paneSummary(_ pane: SettingsPane) -> String? {
    switch pane {
    case .sourcesAndChecking: flaggedSourceCount > 0 ? "\(flaggedSourceCount) flagged" : nil
    case .household: syncStatusSummary
    case .model: suggestionProviderName
    case .tasteAndLabels, .errandsAndCalendar, .chatAccess, .aboutAndDebug: nil
    }
  }

  private func paneForm(_ pane: SettingsPane) -> some View {
    Form {
      paneSections(pane)
      if let statusNote { Text(statusNote).foregroundStyle(.secondary) }
    }
    .formStyle(.grouped)
    .navigationTitle(pane.title)
    .onAppear {
      if pane == .household { loadCurrentPersonName() }
      if pane == .model { refreshSavedModelKeyStatus() }
    }
    .onDisappear {
      if pane == .household { saveCurrentPersonName() }
    }
    .onChange(of: currentPerson?.id) { _, _ in
      if pane == .household { loadCurrentPersonName() }
    }
    .onChange(of: currentPerson?.displayName) { _, value in
      guard pane == .household, let value, savedPersonName == currentPersonNameDraft else { return }
      currentPersonNameDraft = value
      savedPersonName = value
    }
    .onChange(of: modelProvider) {
      if pane == .model { refreshSavedModelKeyStatus() }
    }
    .onChange(of: syncEngine.isSynchronizing) { _, _ in
      if pane == .household { Task { await refreshSyncStatus() } }
    }
    .sheet(isPresented: $choosingApartment) {
      NavigationStack {
        MapPlacePicker(initialQuery: "", title: "The apartment") { place in
          let address = place.address.flatMap { $0.isEmpty ? nil : $0 } ?? place.name
          saveApartment(Household.Apartment(address: address,
            latitude: place.latitude, longitude: place.longitude))
          choosingApartment = false
        }
      }
    }
    #if os(iOS)
    .sheet(item: $sharedRecord) { CloudSharingView(sharedRecord: $0) }
    #endif
    .sheet(isPresented: $showingErrandsListPicker) {
      RemindersListPicker(lists: errandsModel.lists) { errandsModel.listSelected($0) }
    }
    .alert("Reminders", isPresented: Binding(
      get: { errandsModel.errorMessage != nil }, set: { if !$0 { errandsModel.errorMessage = nil } }
    )) {
      Button("OK", role: .cancel) { errandsModel.errorMessage = nil }
    } message: { Text(errandsModel.errorMessage ?? "") }
    #if os(macOS)
    .confirmationDialog(
      "\(household?.checkerDeviceName ?? "Another Mac") is checking now. Make this Mac the checker?",
      isPresented: $showTakeover,
      titleVisibility: .visible
    ) {
      Button("Make this Mac the checker", role: .destructive) { enableChecker() }
      Button("Cancel", role: .cancel) {}
    }
    #endif
  }

  @ViewBuilder
  private func paneSections(_ pane: SettingsPane) -> some View {
    switch pane {
    case .sourcesAndChecking:
      Section {
        NavigationLink {
          SourcesView()
        } label: {
          HStack {
            Text("Sources")
            Spacer()
            if flaggedSourceCount > 0 {
              Text("\(flaggedSourceCount) flagged").foregroundStyle(.secondary)
            }
          }
        }
      }
      sourceCheckingSection
    case .household:
      syncSection
      householdSection
      peopleSection
    case .tasteAndLabels:
      Section("Labels") {
        if let household {
          NavigationLink("Labels") { LabelsSettingsView(householdID: household.id) }
        }
      }
      Section("Taste") {
        NavigationLink("Taste notes") { TasteNotesView() }
        LabeledContent("Suggestion provider", value: suggestionProviderName)
        LabeledContent("Last 30 days", value: tasteAgreementSummary)
      }
    case .errandsAndCalendar:
      Section("Errands") {
        Button {
          Task { showingErrandsListPicker = await errandsModel.prepareRemindersListPicker() }
        } label: {
          LabeledContent("Reminders list", value: errandsModel.selectedListName
            ?? (errandsModel.selectedListID.isEmpty ? "None" : "Unavailable"))
        }
      }
      #if os(iOS)
      bookingRemindersSection
      #endif
    case .model:
      modelSection
    case .chatAccess:
      chatAccessSection
    case .aboutAndDebug:
      Section("About") {
        LabeledContent("App", value: "Bright Lights")
        LabeledContent("Neighborhood boundaries", value: "NYC Department of City Planning")
      }
      Section("Debug") {
        NavigationLink("Place facts") { PlaceFactsDebugView() }
        NavigationLink("Places saved as Other") { PlaceKindRepairView() }
      }
    }
  }

  private var syncSection: some View {
    Section("Sync") {
      LabeledContent("Build", value: "\(BuildStamp.fromMainBundle().displayValue) · \(BrightLightsSyncPolicy.environmentName)")
      LabeledContent("Status", value: syncStatusSummary)
      if !storeMigrationNotice.isEmpty {
        StatusNote(.asks, storeMigrationNotice).font(.caption)
      }
      #if DEBUG
        Toggle("iCloud sync", isOn: Binding(get: { syncEnabled }, set: { setSync($0) }))
      #else
        LabeledContent("iCloud sync", value: "On")
      #endif
    }
  }

  private var householdSection: some View {
    Section("Household") {
      if let household {
        HStack {
          VStack(alignment: .leading) {
            Text("The apartment")
            Text(household.apartment?.address ?? "Not set").foregroundStyle(.secondary)
          }
          Spacer()
          if household.apartment == nil {
            Button("Choose…") { choosingApartment = true }
          } else {
            Menu("Options") {
              Button("Change…") { choosingApartment = true }
              Button("Remove", role: .destructive) { saveApartment(nil) }
            }
          }
        }.accessibilityIdentifier("settings-apartment")
      }
      switch sharing {
      case .sharedWithMe:
        LabeledContent("Sharing", value: "Shared by \(householdOwnerName)")
      case .private, .sharedByMe:
        LabeledContent("Sharing", value: sharing == .sharedByMe ? "Shared by you" : "Private")
        #if os(iOS)
        Button("Share household") { shareHousehold() }
        #endif
      }
    }
  }

  private func saveApartment(_ apartment: Household.Apartment?) {
    guard let household else { return }
    do { try db.write { try Household.setApartment(apartment, householdID: household.id, in: $0) } }
    catch { statusNote = error.localizedDescription }
  }

  private var peopleSection: some View {
    Section("People") {
      if currentPerson != nil {
        VStack(alignment: .leading, spacing: 6) {
          Text("Your name")
          TextField("Your name", text: $currentPersonNameDraft)
            .onSubmit(saveCurrentPersonName)
        }
      }
      ForEach(people.sorted { $0.createdAt < $1.createdAt }) { person in
        personRow(person)
      }
    }
  }

  private var modelSection: some View {
    Section("Model") {
      Picker("Provider", selection: $modelProvider) {
        ForEach(FrontierProvider.allCases) { provider in Text(provider.displayName).tag(provider) }
      }
      VStack(alignment: .leading, spacing: 6) {
        Text("\(modelProvider.displayName) API key")
        SecureField("\(modelProvider.displayName) API key", text: $modelKey)
          .accessibilityIdentifier("settings-model-key")
      }
      Text(savedModelKeyStatus ?? "No key saved")
        .font(.caption).foregroundStyle(.secondary)
      Button("Save model key") { saveModelKey() }
      if savedModelKeyStatus != nil {
        Button("Remove key", role: .destructive) { removeModelKey() }
      }
    }
  }

  private var chatAccessSection: some View {
    Section("Chat access") {
      if let snapshotFailure {
        LabeledContent("Last snapshot failure", value: snapshotFailure + (snapshotFailureDate.map { " · \($0.formatted())" } ?? ""))
          .foregroundStyle(.secondary)
      } else if let snapshotLastWritten {
        TimelineView(.everyMinute) { _ in
          LabeledContent("Snapshot written", value: snapshotLastWritten.formatted(.relative(presentation: .named)))
        }
      } else {
        LabeledContent("Snapshot", value: "Not written yet")
      }
    }
  }

  private var sourceCheckingSection: some View {
    Group {
      #if os(macOS)
      Section("Source checking") {
        Toggle("Check sources on this Mac", isOn: Binding(
          get: { checkerEnabled }, set: { newValue in
            guard newValue else { disableChecker(); return }
            if let other = household?.checkerDeviceID, other != deviceID {
              showTakeover = true
            } else { enableChecker() }
          }
        ))
        if let household {
          LabeledContent("Checking Mac", value: household.checkerDeviceName ?? "None")
          LabeledContent("Last household check", value: sources.compactMap(\.lastCheckedAt).max()?.formatted() ?? "Never")
        }
        if SMAppService.mainApp.status == .requiresApproval {
          Text("macOS needs approval to start Bright Lights at login.").foregroundStyle(.secondary)
          Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
        }
        if !checkerRegistrationError.isEmpty {
          Text("Could not register Bright Lights as a login item: \(checkerRegistrationError)")
            .font(.caption).foregroundStyle(.secondary)
        }
        switch checker.state {
        case .idle:
          LabeledContent("Status", value: "Idle")
        case let .checking(startedAt, trigger):
          HStack {
            ProgressView().controlSize(.small)
            Text("Checking now, started \(startedAt.formatted(date: .omitted, time: .shortened)) (\(trigger.rawValue))")
          }
        }
        if syncIsEnabled, household?.checkerDeviceID == deviceID {
          Button("Check all now") { Task { await checker.checkNow(all: true) } }
            .disabled(checker.state != .idle)
        }
      }
      if let pass = checker.lastPass {
        Section("Last pass") {
          LabeledContent("Trigger", value: pass.trigger.rawValue)
          LabeledContent("Started", value: pass.startedAt.formatted())
          LabeledContent("Duration", value: pass.duration.formatted(.number.precision(.fractionLength(1))) + " s")
          LabeledContent("Sources checked", value: String(pass.reports.count))
          LabeledContent("Failures", value: String(pass.reports.filter { $0.outcome == .failed }.count))
          LabeledContent("Model calls", value: String(pass.reports.reduce(0) { $0 + $1.modelCalls }))
          LabeledContent("Listing rows written", value: String(pass.reports.reduce(0) { $0 + $1.rowsWritten }))
          if let artists = pass.artists { Text(artists.message) }
          ForEach(pass.reports) { report in
            VStack(alignment: .leading, spacing: 2) {
              Text(sources.first { $0.id == report.sourceID }?.name ?? report.sourceID.uuidString)
              Text("\(report.outcome.rawValue) · \(report.listingCount) listings · \(report.rungs.map(\.rawValue).joined(separator: ", ")) · \(report.pagesRead) pages · \(report.modelCalls) model calls · \(report.rowsWritten) rows written")
                .font(.caption).foregroundStyle(.secondary)
              if let note = report.note { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
          }
        }
      }
      #else
      Section("Source checking") {
        LabeledContent("Checking Mac", value: household?.checkerDeviceName ?? "Not configured")
        LabeledContent("Last household check", value: sources.compactMap(\.lastCheckedAt).max()?.formatted() ?? "Never")
      }
      #endif
    }
  }

  private var flaggedSourceCount: Int { activeSources.filter { $0.flaggedAt != nil }.count }

  @Shared(.currentPersonID) private var currentPersonIDString
  private var currentPersonID: UUID? { UUID(uuidString: currentPersonIDString) }
  private var suggestionProviderName: String {
    FrontierResolver().resolve(isConfigured: { apiKeyStore.key($0) != nil })?.displayName ?? "None"
  }
  private var tasteAgreementSummary: String {
    let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .distantPast
    let result = TastePrompt.agreement(records: tasteRecords, since: cutoff)
    return "\(result.kept) of \(result.suggestedKeep) keeps · \(result.clearedOrPassed) of \(result.suggestedClear) clears · \(result.unsure) unsure"
  }
  private var currentPerson: Person? { people.first { $0.id == currentPersonID } }
  private var householdOwnerName: String { syncMetadata.first(where: {
    $0.recordType == "households" && UUID(uuidString: $0.recordPrimaryKey) == household?.id
  })?.share?.owner.userIdentity.nameComponents?.givenName ?? "the owner" }

  private func shareHousehold() {
    guard let household else { return }
    Task {
      do {
        let record = try await syncEngine.share(record: household) {
          $0[CKShare.SystemFieldKey.title] = "Bright Lights"
        }
        await MainActor.run { sharedRecord = record }
      } catch { statusNote = error.localizedDescription }
    }
  }

  private func loadCurrentPersonName() {
    guard let currentPerson else { return }
    currentPersonNameDraft = currentPerson.displayName
    savedPersonName = currentPerson.displayName
  }

  private func saveCurrentPersonName() {
    guard let person = currentPerson, let savedPersonName,
      currentPersonNameDraft != savedPersonName
    else { return }
    let previousName = savedPersonName
    let updatedName = currentPersonNameDraft
    self.savedPersonName = updatedName
    Task {
      do {
        try await db.write { db in
          try Person.find(person.id).update { $0.displayName = #bind(updatedName) }.execute(db)
        }
        statusNote = nil
      } catch {
        if self.savedPersonName == updatedName { self.savedPersonName = previousName }
        statusNote = error.localizedDescription
      }
    }
  }

  private func refreshSavedModelKeyStatus() {
    savedModelKeyStatus = apiKeyStore.maskedKey(modelProvider)
  }

  private func refreshSyncStatus() async {
    let accountStatus = (try? await CKContainer(identifier: "iCloud.com.jonphillips.BrightLights").accountStatus()) ?? .couldNotDetermine
    let account: SyncAccountStatus = switch accountStatus {
    case .available: .available
    case .noAccount: .noAccount
    case .restricted: .restricted
    case .couldNotDetermine: .couldNotDetermine
    case .temporarilyUnavailable: .temporarilyUnavailable
    @unknown default: .unknown
    }
    let pending = (try? await CloudSync.pendingRecordZoneChangeCount(in: db)) ?? 0
    let health = SyncHealth(
      isManuallyEnabled: syncIsEnabled, account: account,
      isEngineRunning: syncEngine.isRunning, pendingChangeCount: pending,
      isFetchingChanges: syncEngine.isFetchingChanges
    )
    syncStatusSummary = health.displayStatus.summary
  }

  private func saveModelKey() {
    guard !modelKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      statusNote = "Enter an API key before saving."
      return
    }
    apiKeyStore.setKey(modelKey, for: modelProvider)
    modelKey = ""
    refreshSavedModelKeyStatus()
    statusNote = savedModelKeyStatus == nil ? "The key could not be read back from Keychain." : "Model key saved."
  }

  private func removeModelKey() {
    apiKeyStore.setKey(nil, for: modelProvider)
    modelKey = ""
    refreshSavedModelKeyStatus()
    statusNote = "Model key removed."
  }

#if os(macOS)
  private func enableChecker() {
    guard syncIsEnabled else {
      statusNote = "Turn on CloudKit sync before enabling source checks."; return
    }
    guard household != nil else { statusNote = "Household is not available yet."; return }
    guard let deviceID else { statusNote = "This Mac's checker identity is not available yet."; return }
    let name = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
    do {
      try SMAppService.mainApp.register()
      $checkerRegistrationError.withLock { $0 = "" }
      try db.write { transactionDB in
        let sharing = try Household.sharingLookup(in: transactionDB)
        try CheckerLease.claim(
          deviceID: deviceID, name: name, at: .now, sharing: sharing, in: transactionDB
        )
      }
      $checkerEnabled.withLock { $0 = true }
      statusNote = nil
      checker.startIfEnabled()
      Task { await checker.checkNow(all: true) }
    } catch { statusNote = error.localizedDescription }
  }

  private func disableChecker() {
    do {
      try SMAppService.mainApp.unregister()
      $checkerRegistrationError.withLock { $0 = "" }
      $checkerEnabled.withLock { $0 = false }
      checker.stop()
    } catch { statusNote = error.localizedDescription }
  }
#endif

  private func setSync(_ enabled: Bool) {
    $syncEnabled.withLock { $0 = enabled }
    guard enabled else { syncEngine.stop(); return }
    Task {
      do {
        guard try await CKContainer(identifier: "iCloud.com.jonphillips.BrightLights").accountStatus() == .available else {
          $syncEnabled.withLock { $0 = false }; statusNote = "An available iCloud account is required."; return
        }
        try await syncEngine.start()
      } catch {
        $syncEnabled.withLock { $0 = false }; statusNote = error.localizedDescription
      }
    }
  }

  private func personRow(_ person: Person) -> some View {
    let name = person.displayName.isEmpty ? "Unnamed person" : person.displayName
    let value = person.id == currentPersonID ? "You" : ""
    return LabeledContent(name, value: value)
  }

  #if os(iOS)
  @ViewBuilder
  private var bookingRemindersSection: some View {
    Section {
      ReadCalendarSettingsRow(kind: .shared)
      ReadCalendarSettingsRow(kind: .newYork)
    } header: {
      Text("Calendar")
    } footer: {
      Text("Everything on it counts as New York: it shows on your stays' days, and never as a trip or a reason not to come.")
    }
    Section { BookingCalendarSettingsRow() }
  }
  #endif
}

enum BookingReminderCalendarChoices {
  static func writable(from calendars: [CalendarSource]) -> [CalendarSource] {
    calendars.filter(\.allowsContentModifications)
  }

  static func calendarID(
    bookingCalendarID: String, myNewYorkCalendarID: String, calendars: [CalendarSource]
  ) -> String {
    guard !bookingCalendarID.isEmpty else { return "" }
    guard calendars.contains(where: {
      $0.id == myNewYorkCalendarID && $0.allowsContentModifications
    }) else { return bookingCalendarID }
    return myNewYorkCalendarID
  }
}

#if os(iOS)
private struct CalendarPickerItem: Identifiable {
  let id = UUID()
  let calendars: [CalendarSource]
}

private struct BookingCalendarSettingsRow: View {
  @Shared(.appStorage("brightLightsBookingCalendar")) private var calendarID = ""
  @Dependency(\.calendarReader) private var client
  @State private var calendars: [CalendarSource] = []
  @State private var picker: CalendarPickerItem?
  @State private var errorMessage: String?
  @Shared(.appStorage("brightLightsMyNewYorkCalendar")) private var newYorkCalendarID = ""

  private var effectiveCalendarID: String {
    BookingReminderCalendarChoices.calendarID(
      bookingCalendarID: calendarID, myNewYorkCalendarID: newYorkCalendarID, calendars: client.calendars())
  }
  private var selectedCalendarName: String? {
    client.calendars().first { $0.id == effectiveCalendarID }?.title
  }
  private var selectedCalendarIsMyNewYork: Bool {
    !newYorkCalendarID.isEmpty && effectiveCalendarID == newYorkCalendarID
      && client.calendars().contains(where: { $0.id == newYorkCalendarID && $0.allowsContentModifications })
  }

  var body: some View {
    Group {
      Toggle("Booking reminders", isOn: Binding(
        get: { !calendarID.isEmpty }, set: { isEnabled in
          if isEnabled { Task { await enable() } }
          else { setCalendarID("") }
        }
      ))
      .sheet(item: $picker) { item in
        NavigationStack {
          List(item.calendars) { calendar in
            Button {
              setCalendarID(calendar.id)
              picker = nil
            } label: {
              HStack {
                Text(calendar.title)
                Spacer()
                if calendar.id == calendarID { Image(systemName: "checkmark") }
              }
            }
          }
          .navigationTitle("Booking calendar")
          .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { picker = nil } } }
        }
      }
      .alert("Booking reminders", isPresented: Binding(
        get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
      )) { Button("OK", role: .cancel) { errorMessage = nil } } message: { Text(errorMessage ?? "") }
      if !calendarID.isEmpty {
        if selectedCalendarIsMyNewYork {
          LabeledContent("Calendar", value: selectedCalendarName ?? "Choose a calendar")
            .accessibilityIdentifier("booking-calendar-row")
        } else {
          Button {
            calendars = BookingReminderCalendarChoices.writable(from: client.calendars())
              .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            picker = CalendarPickerItem(calendars: calendars)
          } label: {
            LabeledContent("Calendar", value: selectedCalendarName ?? "Choose a calendar")
          }
          .accessibilityIdentifier("booking-calendar-row")
        }
      }
    }
    .task {
      if !calendarID.isEmpty && client.hasFullAccess() {
        calendars = BookingReminderCalendarChoices.writable(from: client.calendars())
      }
    }
  }

  @MainActor
  private func enable() async {
    do {
      guard try await client.requestFullAccess() else {
          errorMessage = "Allow full calendar access in Settings to add booking reminders."
        return
      }
      calendars = BookingReminderCalendarChoices.writable(from: client.calendars())
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
      if calendars.contains(where: { $0.id == newYorkCalendarID }) {
        setCalendarID(newYorkCalendarID)
        return
      }
      guard !calendars.isEmpty else {
        errorMessage = "No writable calendars are available."
        return
      }
      picker = CalendarPickerItem(calendars: calendars)
    } catch { errorMessage = error.localizedDescription }
  }

  private func setCalendarID(_ value: String) {
    $calendarID.withLock { $0 = value }
  }
}

private struct ReadCalendarSettingsRow: View {
  enum Kind {
    case shared, newYork
    var title: String { self == .shared ? "Read from" : "My New York calendar" }
  }
  let kind: Kind
  @Shared(.appStorage("brightLightsReadCalendar")) private var sharedID = ""
  @Shared(.appStorage("brightLightsMyNewYorkCalendar")) private var newYorkID = ""
  private var calendarID: String { kind == .shared ? sharedID : newYorkID }
  private var otherID: String { kind == .shared ? newYorkID : sharedID }
  private var availableCalendars: [CalendarSource] {
    calendars.filter { $0.id != otherID }
  }
  @Dependency(\.calendarReader) private var reader
  @State private var calendars: [CalendarSource] = []
  @State private var picker: CalendarPickerItem?
  @State private var errorMessage: String?

  private var selectedCalendarName: String? { calendars.first { $0.id == calendarID }?.title }

  var body: some View {
    Group {
      Toggle(kind.title, isOn: Binding(
        get: { !calendarID.isEmpty }, set: { enabled in
          if enabled { Task { await enable() } }
          else { setCalendarID("") }
        }
      ))
      .sheet(item: $picker) { item in
        NavigationStack {
          List {
            Button("Off") { setCalendarID(""); picker = nil }
            ForEach(item.calendars) { calendar in
              Button {
                setCalendarID(calendar.id)
                picker = nil
              } label: {
                HStack {
                  Text(calendar.title)
                  Spacer()
                  if calendar.id == calendarID { Image(systemName: "checkmark") }
                }
              }
            }
          }
          .navigationTitle(kind.title)
          .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { picker = nil } } }
        }
      }
      .alert("Calendar access", isPresented: Binding(
        get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
      )) { Button("OK", role: .cancel) { errorMessage = nil } } message: { Text(errorMessage ?? "") }
      if !calendarID.isEmpty {
        Button {
          calendars = reader.calendars().sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
          picker = CalendarPickerItem(calendars: availableCalendars)
        } label: {
          LabeledContent("Calendar", value: selectedCalendarName ?? "Choose a calendar")
        }
        .accessibilityIdentifier(kind == .shared ? "read-calendar-row" : "my-new-york-calendar-row")
      }
    }
    .task {
      if !calendarID.isEmpty && reader.hasFullAccess() {
        calendars = reader.calendars()
      }
    }
  }

  @MainActor
  private func enable() async {
    do {
      guard try await reader.requestFullAccess() else {
        errorMessage = "Allow full calendar access in Settings to read events."
        return
      }
      calendars = reader.calendars().sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
      guard !availableCalendars.isEmpty else {
        errorMessage = "No calendars are available."
        return
      }
      picker = CalendarPickerItem(calendars: availableCalendars)
    } catch { errorMessage = error.localizedDescription }
  }

  private func setCalendarID(_ value: String) {
    if kind == .shared { $sharedID.withLock { $0 = value } }
    else { $newYorkID.withLock { $0 = value } }
  }
}
#endif
