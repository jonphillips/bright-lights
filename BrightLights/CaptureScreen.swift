import BrightLightsChecking
import BrightLightsExtraction
import BrightLightsPlaces
import BrightLightsSchema
import SQLiteData
import SwiftUI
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
  @State private var showingReport = false
  @State private var showingListImport = false
  @State private var listImportConfirmation: String?
  @State private var listImportConfirmationTask: Task<Void, Never>?
  @State private var showingFlagPrompt = false
  @State private var flagNote = ""
  @State private var flaggingSource: Source?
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
    let listAction = CaptureListAction.action(for: model.page.url, among: placeLists)
    WebBrowserView(
      page: model.page,
      accessory: { page in
        captureAccessory(
          page: page, listAction: listAction, newProjection: newProjection, currentNewCount: currentNewCount
        )
      },
      home: { _ in
        RoundsList(newProjection: newProjection, onSelect: router.selectSource,
          onReview: { openScreen($0, from: newProjection) })
      }
    )
    .navigationTitle("Capture")
    .overlay {
      if model.isReadingList, let progress = model.listReadProgress {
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
    .inspector(isPresented: $router.inspectorPresented) {
      NavigationStack {
        if let route = screenRoute {
          ScreenList(
            source: route.source, listings: route.listings, tasteRecords: tasteRecords,
            tasteNotes: tasteNotes, people: people, unscreenedListingIDs: nil,
            onDone: finishScreen, onCancel: { screenRoute = nil }
          )
            .id(route.id)
        } else {
          RoundsList(newProjection: newProjection, onSelect: router.selectSource,
            onReview: { openScreen($0, from: newProjection) })
        }
      }
        .inspectorColumnWidth(min: 300, ideal: 360, max: 440)
    }
    .toolbar {
      // Keep this toolbar after `.inspector` and in one group. SwiftUI can drop toolbar
      // items when the inspector and toolbar resolve at the same iPad detail root.
      ToolbarItemGroup(placement: .primaryAction) {
        Button { router.inspectorPresented.toggle() } label: {
          Label("Sources due", systemImage: "sidebar.trailing")
        }
        .accessibilityLabel(router.inspectorPresented ? "Hide sources due" : "Show sources due")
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
      model.navigationStarted(to: newURL)
      sourceFixes.clearConfirmation()
      passiveCaptureTask?.cancel()
    }
    .onChange(of: model.listImportPayload?.id) { _, value in
      guard value != nil else { return }
      showingListImport = true
    }
    .onChange(of: model.page.isLoading) { wasLoading, isLoading in
      if isLoading { model.navigationStarted(to: model.page.url); passiveCaptureTask?.cancel(); return }
      guard wasLoading, let url = model.page.url else { return }
      passiveCaptureTask?.cancel()
      passiveCaptureTask = Task {
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled, model.page.url == url, !model.page.isLoading else { return }
        model.beginArmedListPhotoRead(at: url)
        guard let html = await model.page.currentDOM(), !html.isEmpty else { return }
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
    .sheet(isPresented: $showingListImport) {
      if let payload = model.listImportPayload {
        NavigationStack { ListImportReviewView(payload: payload) { result, isUpdate in
          model.addListPhotos(result.photos)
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
          source: route.source, listings: route.listings, tasteRecords: tasteRecords,
          tasteNotes: tasteNotes, people: people, unscreenedListingIDs: nil,
          onDone: finishScreen, onCancel: { screenRoute = nil }
        )
          .id(route.id)
      }
    }
    .sheet(item: $settingsSource) { source in
      NavigationStack {
        SourceDetailView(source: source)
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

  @ViewBuilder
  private func captureAccessory(
    page: WebPage,
    listAction: CaptureListAction,
    newProjection: NewProjection,
    currentNewCount: Int
  ) -> some View {
    let current = model.currentRoundsSource
    let next = projection.next(after: current?.id)
    let isChecked = current.map(isSourceChecked) ?? false
    let nextStep = RoundsProjection.nextStep(
      isReading: model.isReading, unscreenedCount: currentNewCount, sourceIsChecked: isChecked
    )
    let reviewIsNext = nextStep == .review
    let doneIsNext = nextStep == .done && current != nil
    let nextIsNext = nextStep == .next && current != nil
    VStack(spacing: 6) {
      if model.report != nil {
        Button(captureStatus(currentNewCount: currentNewCount, isSourceChecked: isChecked)) { showingReport = true }
          .font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
      } else {
        Text(captureStatus(currentNewCount: currentNewCount, isSourceChecked: isChecked))
          .font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
      }
      ViewThatFits(in: .horizontal) {
        captureSteps(
          page: page, current: current, next: next, newProjection: newProjection, listAction: listAction,
          currentNewCount: currentNewCount, reviewIsNext: reviewIsNext, doneIsNext: doneIsNext,
          doneIsComplete: isChecked, nextIsNext: nextIsNext, compact: false, includeNextName: true
        )
        captureSteps(
          page: page, current: current, next: next, newProjection: newProjection, listAction: listAction,
          currentNewCount: currentNewCount, reviewIsNext: reviewIsNext, doneIsNext: doneIsNext,
          doneIsComplete: isChecked, nextIsNext: nextIsNext, compact: false, includeNextName: false
        )
        captureSteps(
          page: page, current: current, next: next, newProjection: newProjection, listAction: listAction,
          currentNewCount: currentNewCount, reviewIsNext: reviewIsNext, doneIsNext: doneIsNext,
          doneIsComplete: isChecked, nextIsNext: nextIsNext, compact: true, includeNextName: false
        )
      }
      .frame(maxWidth: .infinity)
    }
  }

  private func captureStatus(currentNewCount: Int, isSourceChecked: Bool) -> String {
    if let message = sourceFixes.confirmationMessage { return message }
    if let error = model.captureError { return error }
    if model.isReading { return "Reading…" }
    if let report = model.report {
      if report.listings.isEmpty { return "\(report.sourceName) · no listings on this page" }
      if currentNewCount > 0 { return "\(report.sourceName) · \(report.listings.count) listings · \(currentNewCount) new to review" }
      if isSourceChecked { return "\(report.sourceName) · done" }
      return "\(report.sourceName) · \(report.listings.count) listings · nothing new"
    }
    return model.currentRoundsSource?.name ?? "Choose a source to begin the round"
  }

  private func captureSteps(
    page: WebPage,
    current: Source?,
    next: Source?,
    newProjection: NewProjection,
    listAction: CaptureListAction,
    currentNewCount: Int,
    reviewIsNext: Bool, doneIsNext: Bool, doneIsComplete: Bool, nextIsNext: Bool,
    compact: Bool, includeNextName: Bool
  ) -> some View {
    HStack(spacing: 6) {
      captureStep(model.isReading ? "Reading…" : "Capture", systemImage: model.isReading ? "hourglass" : "plus.circle", compact: compact,
        prominent: false, complete: model.report != nil && !model.isReading) {
        Task { await model.capture(page: page, sources: sources) }
      }
      .disabled(model.isReading || page.url == nil)
      captureListButton(listAction, compact: compact)
      captureStep(currentNewCount > 0 ? "Review \(currentNewCount)" : "Review", systemImage: "checklist",
        compact: compact, prominent: reviewIsNext, complete: current != nil && model.report != nil && currentNewCount == 0,
        badgeCount: currentNewCount) {
        if let current { openScreen(current, from: newProjection) }
      }
      .disabled(current == nil || currentNewCount == 0)
      captureStep("Done", systemImage: "checkmark.circle", compact: compact,
        prominent: doneIsNext, complete: current != nil && doneIsComplete) {
        if let current { model.markChecked(current) }
      }
      .disabled(current == nil || nextIsNext)
      Button {
        if let next { selectSource(next) }
      } label: {
        if compact {
          Image(systemName: nextIsNext ? "arrow.right.circle.fill" : "arrow.right")
        } else if includeNextName, let next {
          Label("Next: \(next.name)", systemImage: "arrow.right")
        } else {
          Label(next == nil ? "Round done" : "Next", systemImage: "arrow.right")
        }
      }
      .modifier(CaptureStepButtonStyle(prominent: nextIsNext))
      .lineLimit(1).fixedSize(horizontal: true, vertical: false)
      .tint(nextIsNext ? .accentColor : nil)
      .accessibilityLabel(next.map { "Next: \($0.name)" } ?? "Round done")
      if let current {
        Menu {
          Button("\(current.name) settings", systemImage: "gear") { settingsSource = current }
          if compact, !isSourceChecked(current) {
            Button("Done", systemImage: "checkmark.circle") { model.markChecked(current) }
          }
          let candidates = sourcesForActions(page.url).filter { $0.id != current.id }
          if !candidates.isEmpty { Divider() }
          ForEach(candidates) { source in sourceActionItems(source, page: page) }
        } label: {
          Image(systemName: "ellipsis.circle").accessibilityLabel("Source actions")
        }
        .buttonStyle(.plain)
      } else if !sourcesForActions(page.url).isEmpty {
        Menu {
          ForEach(sourcesForActions(page.url)) { source in sourceActionItems(source, page: page) }
        } label: {
          Image(systemName: "ellipsis.circle").accessibilityLabel("Source actions")
        }
        .buttonStyle(.plain)
      }
    }
  }

  @ViewBuilder
  private func sourceActionItems(_ source: Source, page: WebPage) -> some View {
    if let url = startPageURL(page.url, for: source) {
      Button("Use as start page for \(source.name)") { sourceFixes.setStartPage(url.absoluteString, for: source) }
    }
    if source.flaggedAt == nil {
      Button("Flag \(source.name)…") { flaggingSource = source; flagNote = ""; showingFlagPrompt = true }
    } else {
      Button("Unflag \(source.name)") { sourceFixes.unflag(source) }
    }
  }

  @ViewBuilder
  private func captureListButton(_ action: CaptureListAction, compact: Bool) -> some View {
    switch action {
    case .importList:
      captureStep(model.isReadingList ? "Reading…" : "Import list",
        systemImage: model.isReadingList ? "hourglass" : "list.number", compact: compact,
        prominent: false, complete: false) {
          model.readCurrentPageAsList(purpose: .importList)
        }
        .disabled(model.isReadingList || model.page.url == nil)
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

  private func sourcesForActions(_ url: URL?) -> [Source] {
    guard let url else { return [] }
    if let current = model.currentRoundsSource,
      SourcePageMatcher.canUseAsStartPage(url, for: current) { return [current] }
    return SourcePageMatcher.candidates(for: url, among: sources)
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
