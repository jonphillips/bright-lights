import BrightLightsChecking
import BrightLightsExtraction
import BrightLightsPlaces
import BrightLightsSchema
import SQLiteData
import SwiftUI
import Dependencies
import WebExtractorKit
import WebKit

struct CaptureScreen: View {
  @Environment(BrowserModel.self) private var model
  @Environment(SourceFixesModel.self) private var sourceFixes
  @Environment(AppRouter.self) private var router
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @FetchAll(Source.active.order(by: \.name)) private var sources
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays
  @FetchAll(Listing.canonical.order(by: \.startsAt)) private var listings
  @FetchAll private var reactions: [Reaction]
  @FetchAll private var tasteRecords: [TasteRecord]
  @FetchAll private var tasteNotes: [TasteNote]
  @FetchAll private var people: [Person]
  @FetchAll private var placeLists: [PlaceList]
  @FetchAll(PlaceListEntry.where { $0.pageURL.isNot(nil) }) private var pagedListEntries
  @State private var choosingPageList = false
  @State private var showingReport = false
  @State private var showingListImport = false
  @State private var listImportConfirmation: String?
  @State private var listImportConfirmationTask: Task<Void, Never>?
  @State private var showingFlagPrompt = false
  @State private var flagNote = ""
  @State private var flaggingSource: Source?
  @Dependency(\.continuousClock) private var passiveClock
  @State private var passiveCaptureTask: Task<Void, Never>?
  @State private var screenRoute: CaptureScreenRoute?
  @State private var settingsSource: Source?

  private var projection: RoundsProjection { RoundsProjection(sources: sources, stays: stays, now: .now) }
  private var screenSheet: Binding<CaptureScreenRoute?> {
    Binding(
      get: { horizontalSizeClass == .compact ? screenRoute : nil },
      set: { if horizontalSizeClass == .compact { screenRoute = $0 } }
    )
  }

  var body: some View {
    @Bindable var model = model
    @Bindable var router = router
    let newProjection = NewProjection(
      listings: listings, sources: sources, reactions: reactions,
      tasteRecordIDs: Set(tasteRecords.map(\.id)), now: .now
    )
    let currentNewCount = model.currentRoundsSource.map { newProjection.count(for: $0.id) } ?? 0
    let listAction = CaptureListAction.action(for: model.page.url, among: placeLists, entries: pagedListEntries)
    HStack(spacing: 0) {
      WebBrowserView(
        page: model.page,
        accessory: { page in
          captureAccessory(
            page: page, listAction: listAction, newProjection: newProjection, currentNewCount: currentNewCount
          )
        },
        home: { _ in
          Group {
            if router.isRegularWidth && router.inspectorPresented {
              CaptureSummary(
                stays: stays, needsYou: projection.badgeCount, review: newProjection.total,
                onStays: { router.selection = .stays }, onStart: startRound,
                onReview: { router.selection = .new }
              )
            } else {
              RoundsList(newProjection: newProjection, onSelect: selectSource,
                onReview: { router.selection = .new })
            }
          }
        }
      )
      .navigationTitle("Capture")
      .overlay {
        if !model.capturePageProgress.isEmpty {
          VStack(alignment: .leading, spacing: 10) {
            if model.capturePageWalkFinished {
              Text(captureWalkSummary).font(.headline)
            } else {
              HStack {
                Text("Capture all pages").font(.headline)
                Spacer()
                Button("Stop") { model.stopCaptureWalk() }
              }
            }
            ForEach(model.capturePageProgress) { progress in
              HStack(alignment: .top, spacing: 8) {
                Text(progress.page.title).lineLimit(1)
                Spacer(minLength: 8)
                Text(capturePageOutcome(progress.outcome)).foregroundStyle(.secondary).lineLimit(2)
              }
              .font(.caption)
            }
            if model.capturePageWalkFinished {
              Button("Dismiss") { model.dismissCaptureWalk() }.font(.caption)
            }
            Spacer()
          }
          .padding(16)
          .frame(maxWidth: 440, alignment: .leading)
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
          .padding(.top, 20)
          .transition(.opacity)
        } else if model.isReadingList, let progress = model.listReadProgress {
          VStack {
            ProgressView(progress)
              .padding(16)
              .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            Spacer()
          }
          .padding(.top, 20)
          .transition(.opacity)
        } else if let photoMessage = model.listPhotoMessage {
          VStack {
            Button(photoMessage) { model.dismissListPhotoMessage() }
              .font(.callout).padding(16)
              .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            Spacer()
          }
          .padding(.top, 20)
          .transition(.opacity)
        } else if let message = model.listReadDiscardedMessage {
          VStack {
            Button(message) { model.dismissListReadMessage() }
              .font(.callout)
              .padding(16)
              .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            Spacer()
          }
          .padding(.top, 20)
        } else if let message = listImportConfirmation {
          VStack {
            Button(action: dismissListImportConfirmation) {
              Text(message)
                .font(.callout)
                .padding(16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Double-tap to dismiss")
            Spacer()
          }
          .padding(.top, 20)
        }
      }
      if router.isRegularWidth && router.inspectorPresented {
        Divider()
        NavigationStack {
          if let route = screenRoute {
            ScreenList(
              content: .source(route.source, route.listings), tasteRecords: tasteRecords,
              tasteNotes: tasteNotes, people: people, unscreenedListingIDs: nil,
              onDone: { _ in finishScreen() }, onCancel: { screenRoute = nil }
            )
            .id(route.id)
          } else {
            RoundsList(newProjection: newProjection, onSelect: selectSource,
              onReview: { router.selection = .new })
          }
        }
        .frame(width: 320)
      }
    }
    .toolbar {
      // The panel exists only at regular width; on iPhone the browser's home button shows the list.
      if router.isRegularWidth {
        ToolbarItemGroup(placement: .primaryAction) {
          Button { router.inspectorPresented.toggle() } label: {
            Label("Sources due", systemImage: "sidebar.trailing")
          }
          .accessibilityLabel(router.inspectorPresented ? "Hide sources due" : "Show sources due")
        }
      }
    }
    .onChange(of: router.inspectorPresented) { _, isPresented in
      if !isPresented { screenRoute = nil }
    }
    .onChange(of: horizontalSizeClass, initial: true) { _, sizeClass in
      screenRoute = nil
      router.setRegularWidth(sizeClass != .compact)
    }
    .onChange(of: model.page.url) { oldURL, newURL in
      router.pageDidNavigate(from: oldURL, to: newURL)
      model.navigationStarted(to: newURL, sources: sources)
      sourceFixes.clearConfirmation()
      passiveCaptureTask?.cancel()
    }
    .onChange(of: model.listImportPayload?.id) { _, value in
      guard value != nil else { return }
      showingListImport = true
    }
    .onChange(of: model.page.isLoading) { wasLoading, isLoading in
      if isLoading { model.navigationStarted(to: model.page.url, sources: sources); passiveCaptureTask?.cancel(); return }
      guard wasLoading, let url = model.page.url else { return }
      passiveCaptureTask?.cancel()
      passiveCaptureTask = Task {
        try? await passiveClock.sleep(for: .seconds(1))
        guard !Task.isCancelled, model.page.url == url, !model.page.isLoading else { return }
        model.beginArmedListPhotoRead(at: url)
        guard let html = await model.page.currentDOM(), !html.isEmpty,
          !Task.isCancelled, model.page.url == url else { return }
        Task { await model.captureListIcon(at: url, html: html) }
        await model.captureAutomatically(at: url, html: html, sources: sources)
      }
    }
    .confirmationDialog("Choose a source for this page", isPresented: Binding(
      get: { model.pendingPage != nil },
      set: { isPresented in
        if !isPresented {
          model.pendingPage = nil
          model.pendingSources = []
        }
      }
    )) {
      ForEach(model.pendingSources) { candidate in
        Button(candidate.name) { model.choose(candidate) }
      }
    }
    .sheet(isPresented: $showingReport) {
      NavigationStack {
        List(model.report?.listings ?? []) { listing in
          VStack(alignment: .leading) {
            Text(listing.title)
            Text(listingDate(listing)).font(.caption).foregroundStyle(.secondary)
          }
        }
        .navigationTitle("Captured listings")
      }
    }
    .sheet(isPresented: $choosingPageList) {
      NavigationStack {
        List(placeLists.filter { $0.coverage == nil }.sorted { NameOrder.areInIncreasingOrder($0.title, $1.title) }) { list in
          Button(list.title) {
            choosingPageList = false
            model.readCurrentPageAsList(purpose: .addPage(list.id))
          }
        }
        .navigationTitle("Add page to list")
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosingPageList = false } }
        }
      }
    }
    .sheet(isPresented: $showingListImport) {
      if let payload = model.listImportPayload {
        NavigationStack { ListImportReviewView(payload: payload) { result, isUpdate in
          model.addListPhotos(result.photos)
          if let url = URL(string: payload.pageURL),
            PlaceListOperations.publisherHost(url.absoluteString) == PlaceListOperations.publisherHost(result.list.pageURL) {
            model.fillListIcon(householdID: result.list.householdID, url: url, candidates: payload.iconCandidates)
          }
          showListImportConfirmation(result, isUpdate: isUpdate)
        } }
      }
    }
    .alert("Couldn't read list", isPresented: Binding(
      get: { model.listReadError != nil }, set: { if !$0 { model.dismissListReadError() } }
    )) {
      Button("OK", role: .cancel) { model.dismissListReadError() }
    } message: { Text(model.listReadError ?? "") }
    .sheet(item: screenSheet) { route in
      NavigationStack {
        ScreenList(
          content: .source(route.source, route.listings), tasteRecords: tasteRecords,
          tasteNotes: tasteNotes, people: people, unscreenedListingIDs: nil,
          onDone: { _ in finishScreen() }, onCancel: { screenRoute = nil }
        )
          .id(route.id)
      }
    }
    .sheet(item: $settingsSource) { source in
      NavigationStack {
        SourceDetailView(source: source, currentPage: capturePage(for: model.page, source: source))
          .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { settingsSource = nil } } }
      }
    }
    .alert("Couldn't mark source as checked", isPresented: Binding(
      get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
    )) {
      Button("OK", role: .cancel) { model.errorMessage = nil }
    } message: { Text(model.errorMessage ?? "") }
    .alert("Flag \(flaggingSource?.name ?? "source")", isPresented: $showingFlagPrompt) {
      TextField("Note (optional)", text: $flagNote)
      Button("Flag") {
        if let flaggingSource { sourceFixes.flag(flaggingSource, note: flagNote) }
        flaggingSource = nil
      }
      Button("Cancel", role: .cancel) {}
    } message: { Text("Add a short note about what isn't working.") }
    .onChange(of: flagNote) { _, value in
      if value.count > 200 { flagNote = String(value.prefix(200)) }
    }
    .alert("Couldn't update source", isPresented: Binding(
      get: { sourceFixes.errorMessage != nil }, set: { if !$0 { sourceFixes.errorMessage = nil } }
    )) {
      Button("OK", role: .cancel) { sourceFixes.errorMessage = nil }
    } message: { Text(sourceFixes.errorMessage ?? "") }
  }

  private func showListImportConfirmation(_ result: PlaceListImportResult, isUpdate: Bool) {
    let message = PlaceListImportConfirmation.message(for: result, isUpdate: isUpdate)
    listImportConfirmationTask?.cancel()
    listImportConfirmation = message
    AccessibilityNotification.Announcement(message).post()
    listImportConfirmationTask = Task {
      try? await Task.sleep(for: .seconds(3))
      guard !Task.isCancelled else { return }
      listImportConfirmation = nil
    }
  }

  private func dismissListImportConfirmation() {
    listImportConfirmationTask?.cancel()
    listImportConfirmation = nil
  }

  private func startRound() {
    model.startRound()
    if let next = projection.next(after: nil, opened: model.roundOpened) {
      selectSource(next)
    }
  }

  @ViewBuilder
  private func captureAccessory(
    page: WebPage,
    listAction: CaptureListAction,
    newProjection: NewProjection,
    currentNewCount: Int
  ) -> some View {
    // Read the live source so newly captured pages appear immediately.
    let current = model.currentRoundsSource.map { opened in
      sources.first { $0.id == opened.id } ?? opened
    }
    let next = projection.next(after: current?.id, opened: model.roundOpened)
    VStack(spacing: 6) {
      if model.report != nil {
        Button(captureStatus(currentNewCount: currentNewCount, isSourceChecked: current.map(isSourceChecked) ?? false)) {
          showingReport = true
        }
        .font(.subheadline).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
      } else {
        Text(model.offscreenFailure ?? (current == nil
          ? captureRoundStatus(needsYou: projection.badgeCount, review: newProjection.total)
          : captureStatus(currentNewCount: currentNewCount, isSourceChecked: current.map(isSourceChecked) ?? false)))
          .font(.subheadline).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
      }
      if let current {
        ViewThatFits(in: .horizontal) {
          captureSteps(page: page, current: current, next: next, newProjection: newProjection,
            listAction: listAction, currentNewCount: currentNewCount, compact: false, includeNextName: true)
          captureSteps(page: page, current: current, next: next, newProjection: newProjection,
            listAction: listAction, currentNewCount: currentNewCount, compact: false, includeNextName: false)
          captureSteps(page: page, current: current, next: next, newProjection: newProjection,
            listAction: listAction, currentNewCount: currentNewCount, compact: true, includeNextName: false)
        }
      } else {
        HStack(spacing: 6) {
          if page.url != nil { captureListButton(listAction, compact: false) }
          Button(projection.badgeCount == 0 ? "Nothing needs you" : "Start round · \(projection.badgeCount)",
            action: startRound)
            .buttonStyle(.borderedProminent)
            .disabled(projection.badgeCount == 0 || model.isWalkingCapture)
            .accessibilityIdentifier("capture-start-round")
        }
      }
    }
  }

  private func captureStatus(currentNewCount: Int, isSourceChecked: Bool) -> String {
    if let message = sourceFixes.confirmationMessage { return message }
    if let failure = model.offscreenFailure { return failure }
    if model.roundFinished && model.runningReadCount > 0 {
      let count = model.runningReadCount
      return "Round done · still reading \(count) \(count == 1 ? "page" : "pages")"
    }
    if let error = model.captureError { return error }
    if model.isReading { return "Reading…" }
    if model.capturePageWalkFinished { return captureWalkSummary }
    if let report = model.report {
      if report.readByMac { return "\(report.sourceName) · the mini reads this calendar" }
      let skipped = report.skippedCovered > 0
        ? " · \(report.skippedCovered) skipped: the mini reads \(report.skippedCoveredVenueNames.joined(separator: ", "))" : ""
      if report.listings.isEmpty {
        let warning = report.skippedCovered == 0 ? report.warnings.first.map { " · \($0)" } ?? "" : ""
        return "\(report.sourceName) · no listings on this page\(skipped)\(warning)"
      }
      if currentNewCount > 0 { return "\(report.sourceName) · \(report.listings.count) listings · \(currentNewCount) new to review\(skipped)" }
      if isSourceChecked { return "\(report.sourceName) · done" }
      return "\(report.sourceName) · \(report.listings.count) listings · nothing new\(skipped)"
    }
    if model.roundFinished { return "Round done" }
    if let opened = model.currentRoundsSource {
      let source = sources.first { $0.id == opened.id } ?? opened
      let pageCount = source.capturePageList.count
      if pageCount > 0 { return "\(source.name) · Capture reads this page, MultiCapture its \(pageCount) pages" }
    }
    if let source = matchedSource(for: model.page.url), !SourcePageMatcher.allowsPassiveCapture(source) {
      return "\(source.name) · tap Capture to read this page"
    }
    return model.currentRoundsSource?.name ?? "Choose a source to begin the round"
  }

  private var captureWalkSummary: String {
    let results = model.capturePageProgress.compactMap { progress -> (shows: Int, new: Int)? in
      guard case let .captured(shows, new, _, _) = progress.outcome else { return nil }
      return (shows, new)
    }
    let shows = results.reduce(0) { $0 + $1.shows }
    let new = results.reduce(0) { $0 + $1.new }
    return "\(model.capturePageProgress.count) pages · \(shows) shows · \(new) new"
  }

  private func capturePageOutcome(_ outcome: CapturePageOutcome) -> String {
    switch outcome {
    case .pending: return "Waiting"
    case .reading: return "Reading…"
    case .readByMac: return "✓ the mini reads this calendar"
    case let .captured(shows, new, skipped, venues):
      var text = "✓ \(shows) shows · \(new) new"
      if skipped > 0 { text += " · \(skipped) skipped: the mini reads \(venues.joined(separator: ", "))" }
      return text
    case let .failed(reason): return "✗ \(reason)"
    }
  }

  private func captureSteps(
    page: WebPage, current: Source, next: Source?, newProjection: NewProjection,
    listAction: CaptureListAction, currentNewCount: Int, compact: Bool, includeNextName: Bool
  ) -> some View {
    HStack(spacing: 6) {
      captureStep(model.isReading && !model.isWalkingCapture ? "Reading…" : "Capture",
        systemImage: model.isReading && !model.isWalkingCapture ? "hourglass" : "plus.circle",
        compact: compact, prominent: false, complete: false) {
        Task { await model.capture(page: page, sources: sources) }
      }
      .disabled(model.isReading || model.isWalkingCapture || page.url == nil)
      .accessibilityLabel(model.isReading && !model.isWalkingCapture ? "Reading…" : "Capture this page")
      .accessibilityIdentifier("capture-page")
      if !current.capturePageList.isEmpty {
        captureStep(model.isWalkingCapture ? "Reading…" : "MultiCapture",
          systemImage: model.isWalkingCapture ? "hourglass" : "square.stack.3d.down.right",
          compact: compact, prominent: false, complete: false) {
          model.captureAll(source: current)
        }
        .disabled(model.isReading || model.isWalkingCapture)
        .accessibilityLabel(model.isWalkingCapture ? "Reading…" : "MultiCapture, \(current.capturePageList.count) pages")
        .accessibilityIdentifier("capture-multi")
      }
      if currentNewCount > 0 {
        captureStep("Review \(currentNewCount)", systemImage: "checklist", compact: compact,
          prominent: false, complete: false, badgeCount: currentNewCount) {
          openScreen(current, from: newProjection)
        }
      }
      Button {
        if projection.marksWhenLeft(current) { model.markChecked(current, note: "Looked in a round") }
        if let next { selectSource(next) } else { model.roundFinished = true }
      } label: {
        if compact {
          Image(systemName: next == nil || model.roundFinished ? "checkmark.circle" : "arrow.right")
        } else if includeNextName, let next, !model.roundFinished {
          Label("Next: \(next.name)", systemImage: "arrow.right")
        } else {
          Label(next == nil || model.roundFinished ? "Round done" : "Next",
            systemImage: next == nil || model.roundFinished ? "checkmark.circle" : "arrow.right")
        }
      }
      .modifier(CaptureStepButtonStyle(prominent: !model.isReading && !model.isWalkingCapture && !model.roundFinished))
      .lineLimit(1).fixedSize(horizontal: true, vertical: false)
      .accessibilityLabel(model.roundFinished ? "Round done" : (next.map { "Next: \($0.name)" } ?? "Round done"))
      .accessibilityIdentifier("capture-next")
      .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
      .disabled(!model.canAdvanceRound)
      Menu {
        if current.mode == .manual && !isSourceChecked(current) {
          Button("Mark checked") { model.markChecked(current) }
        }
        if let capturePage = capturePage(for: page, source: current),
          !current.capturePageList.contains(where: { canonicalPageURL($0.url) == canonicalPageURL(capturePage.url) }) {
          Button("Add this page to MultiCapture", systemImage: "plus.rectangle.on.rectangle") {
            model.dismissCaptureWalk()
            sourceFixes.updateCapturePages(for: current, confirmAddition: true) { CapturePage.adding(capturePage, to: $0) }
          }
        }
        captureListMenuItems(listAction)
        sourceActionItems(current, page: page)
        Button("Source settings…") { settingsSource = current }
      } label: {
        Image(systemName: "ellipsis.circle")
      }
      .buttonStyle(.plain)
      .accessibilityLabel("\(current.name) actions")
    }
  }

  @ViewBuilder
  private func sourceActionItems(_ source: Source, page: WebPage) -> some View {
    if let url = startPageURL(page.url, for: source) {
      Button("Use as start page") { sourceFixes.setStartPage(url.absoluteString, for: source) }
    }
    if source.flaggedAt == nil {
      Button("Flag…") { flaggingSource = source; flagNote = ""; showingFlagPrompt = true }
    } else {
      Button("Unflag") { sourceFixes.unflag(source) }
    }
  }

  @ViewBuilder
  private func captureListMenuItems(_ action: CaptureListAction) -> some View {
    switch action {
    case .importList:
      Button("Import list") { model.readCurrentPageAsList(purpose: .importList) }
        .disabled(model.isReadingList || model.page.url == nil)
      if placeLists.contains(where: { $0.coverage == nil }) {
        Button("Add page to list…") { choosingPageList = true }
      }
    case let .update(list):
      Button("Update list") { model.readCurrentPageAsList(purpose: .importList) }
        .disabled(model.isReadingList || model.page.url == nil)
      Button("Add list photos") { model.readCurrentPageAsList(purpose: .listPhotos(list.id)) }
        .disabled(model.isFetchingListPhotos || model.isReadingList || model.page.url == nil)
    }
  }

  @ViewBuilder
  private func captureListButton(_ action: CaptureListAction, compact: Bool) -> some View {
    switch action {
    case .importList:
      if placeLists.contains(where: { $0.coverage == nil }) {
        Menu {
          Button("Import as new list") { model.readCurrentPageAsList(purpose: .importList) }
          Button("Add page to list…") { choosingPageList = true }
        } label: {
          if compact {
            Image(systemName: model.isReadingList ? "hourglass" : "list.number")
          } else {
            Label(model.isReadingList ? "Reading…" : "Import list",
              systemImage: model.isReadingList ? "hourglass" : "list.number")
          }
        }
        .modifier(CaptureStepButtonStyle(prominent: false))
        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(model.isReadingList ? "Reading…" : "Import list")
        .disabled(model.isReadingList || model.page.url == nil)
      } else {
        captureStep(model.isReadingList ? "Reading…" : "Import list",
          systemImage: model.isReadingList ? "hourglass" : "list.number", compact: compact,
          prominent: false, complete: false) {
            model.readCurrentPageAsList(purpose: .importList)
          }
          .disabled(model.isReadingList || model.page.url == nil)
      }
    case let .update(list):
      Menu {
        Button("Update list") { model.readCurrentPageAsList(purpose: .importList) }
        Button(model.isFetchingListPhotos ? "Adding list photos…" : "Add list photos") {
          model.readCurrentPageAsList(purpose: .listPhotos(list.id))
        }
        .disabled(model.isFetchingListPhotos || model.isReadingList || model.page.url == nil)
      } label: {
        if compact {
          Image(systemName: model.isReadingList ? "hourglass" : "list.number")
        } else {
          Label(model.isReadingList ? "Reading…" : "Update list",
            systemImage: model.isReadingList ? "hourglass" : "list.number")
        }
      }
      .modifier(CaptureStepButtonStyle(prominent: false))
      .lineLimit(1).fixedSize(horizontal: true, vertical: false)
      .accessibilityLabel(model.isReadingList ? "Reading…" : "Update list")
      .disabled(model.isReadingList || model.page.url == nil)
    }
  }

  private func captureStep(
    _ title: String, systemImage: String, compact: Bool, prominent: Bool, complete: Bool,
    badgeCount: Int? = nil,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      if compact {
        Image(systemName: complete ? "checkmark" : systemImage)
          .overlay(alignment: .topTrailing) {
            if let count = badgeCount, count > 0 {
              Text("\(count)").font(.caption2.weight(.bold)).offset(x: 9, y: -7)
            }
          }
      } else {
        Label(title, systemImage: complete ? "checkmark" : systemImage)
      }
    }
    .modifier(CaptureStepButtonStyle(prominent: prominent))
    .tint(complete && !prominent ? .green : nil)
    .lineLimit(1).fixedSize(horizontal: true, vertical: false)
    .accessibilityLabel(title)
  }

  private func isSourceChecked(_ source: Source) -> Bool {
    projection.upToDate.contains(where: { $0.id == source.id })
  }

  private func selectSource(_ source: Source) {
    router.selectSource(source)
  }

  private func openScreen(_ source: Source, from projection: NewProjection) {
    let rows = projection.groups.first { $0.source.id == source.id }?.listings ?? []
    screenRoute = CaptureScreenRoute(source: source, listings: rows)
    if horizontalSizeClass != .compact { router.showScreeningPanel() }
  }

  private func finishScreen() { screenRoute = nil }

  private func matchedSource(for url: URL?) -> Source? {
    guard let url else { return nil }
    return SourcePageMatcher.source(for: url, among: sources, currentSource: model.currentRoundsSource)
  }

  private func capturePage(for page: WebPage, source: Source) -> CapturePage? {
    guard let url = page.url,
      SourcePageMatcher.source(for: url, among: [source], currentSource: model.currentRoundsSource)?.id == source.id,
      var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
    components.fragment = nil
    guard let cleanURL = components.url else { return nil }
    return CapturePage(title: CapturePage.title(from: page.title, url: cleanURL), url: cleanURL.absoluteString)
  }

  private func canonicalPageURL(_ value: String) -> String? {
    guard var components = URLComponents(string: value) else { return nil }
    components.fragment = nil
    return components.url?.absoluteString
  }

  private func startPageURL(_ pageURL: URL?, for source: Source) -> URL? {
    guard let pageURL, SourcePageMatcher.canUseAsStartPage(pageURL, for: source),
      var components = URLComponents(url: pageURL, resolvingAgainstBaseURL: false) else { return nil }
    components.fragment = nil
    guard let cleaned = components.url,
      let existing = URL(string: source.pageURL), existing.absoluteString != cleaned.absoluteString else { return nil }
    return cleaned
  }

  private func listingDate(_ listing: ExtractedListing) -> String {
    switch listing.time {
    case let .day(date): date.formatted(Date.FormatStyle(timeZone: TimeZone(identifier: "America/New_York")!).month(.abbreviated).day().year()) + " · time not stated"
    case let .performance(date): date.formatted(date: .abbreviated, time: .shortened)
    case let .run(opens, closes): "\(opens.formatted(date: .abbreviated, time: .omitted)) – \(closes.formatted(date: .abbreviated, time: .omitted))"
    }
  }
}

private struct CaptureStepButtonStyle: ViewModifier {
  let prominent: Bool
  @ViewBuilder
  func body(content: Content) -> some View {
    if prominent { content.buttonStyle(.borderedProminent) }
    else { content.buttonStyle(.bordered) }
  }
}

private struct CaptureScreenRoute: Identifiable {
  let source: Source
  let listings: [Listing]
  var id: Source.ID { source.id }
}
