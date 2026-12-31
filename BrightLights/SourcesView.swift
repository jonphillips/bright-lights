import BrightLightsSchema
import BrightLightsChecking
import Dependencies
import SQLiteData
import SwiftUI
import Sharing

struct SourcesView: View {
  @FetchAll(Source.active.order(by: \.name)) private var sources
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays
  @FetchAll(Listing.canonical.order(by: \.startsAt)) private var listings
  var body: some View {
    let now = Date.now
    let facts = SourceFacts.make(listings: listings, sources: sources, stays: stays, now: now)
    List {
      let ordered = sources.sorted { NameOrder.areInIncreasingOrder($0.name, $1.name) }
      let flagged = ordered.filter { $0.flaggedAt != nil }
      if !flagged.isEmpty {
        Section("Flagged") {
          ForEach(flagged) { source in
            NavigationLink { SourceDetailView(source: source) } label: {
              VStack(alignment: .leading, spacing: 3) {
                SourceRow(source: source, facts: facts[source.id] ?? SourceFacts(), stays: stays, now: now)
                if let note = source.flagNote {
                  Text(note).font(.caption).foregroundStyle(.secondary)
                }
              }
            }
          }
        }
      }
      Section("Automated") {
        ForEach(ordered.filter { $0.mode == .automated && $0.flaggedAt == nil }) { source in
          NavigationLink { SourceDetailView(source: source) } label: {
            SourceRow(source: source, facts: facts[source.id] ?? SourceFacts(), stays: stays, now: now)
          }
        }
      }
      Section("Manual") {
        ForEach(ordered.filter { $0.mode == .manual && $0.flaggedAt == nil }) { source in
          NavigationLink { SourceDetailView(source: source) } label: {
            SourceRow(source: source, facts: facts[source.id] ?? SourceFacts(), stays: stays, now: now)
          }
        }
      }
    }
    .navigationTitle("Sources")
  }
}

private struct SourceRow: View {
  let source: Source
  let facts: SourceFacts
  let stays: [Stay]
  let now: Date

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(source.name).font(.headline)
      if source.flaggedAt != nil { Image(systemName: "flag.fill").font(.caption).foregroundStyle(.secondary) }
      Text("\(source.area) · \(source.methodLabel)")
        .font(.subheadline).foregroundStyle(.secondary)
      SourceStatusDetails(status: SourceStatus(source: source, stays: stays, now: now),
        source: source, facts: facts, stays: stays, now: now)
    }
    .padding(.vertical, 3)
  }
}

struct SourceDetailView: View {
  @Environment(AppRouter.self) private var router
  @Environment(SourceFixesModel.self) private var sourceFixes
  let source: Source
  @FetchAll(Source.none) private var currentSources: [Source]
  @FetchAll(Listing.none) private var listings: [Listing]
  @FetchAll private var reactions: [Reaction]
  @State private var showingFlagPrompt = false
  @State private var flagNote = ""
  @State private var renamingCapturePage: String?
  @State private var capturePageTitle = ""
  @State private var showingAddCapturePageURL = false
  @State private var showingCapturePageURLIssue = false
  @State private var capturePageURL = ""
  @State private var capturePageURLIssue: String?
  let currentPage: CapturePage?
  init(source: Source, currentPage: CapturePage? = nil) {
    self.source = source
    self.currentPage = currentPage
    self._currentSources = FetchAll(Source.where { $0.id.eq(source.id) })
    self._listings = FetchAll(
      Listing.canonical.where { $0.sourceID.eq(source.id) }.order(by: \.startsAt)
    )
  }

  var body: some View {
    let source = currentSources.first ?? self.source
    Form {
      Section("Source") {
        LabeledContent("ID", value: source.id.uuidString)
        LabeledContent("Household ID", value: source.householdID.uuidString)
        LabeledContent("Name", value: source.name)
        LabeledContent("Type", value: source.type)
        LabeledContent("Priority", value: source.priority)
        LabeledContent("Area", value: source.area)
        LabeledContent("Mode", value: source.mode.rawValue.capitalized)
        LabeledContent("Method", value: source.methodLabel)
        LabeledContent("Cadence", value: source.cadence)
        LabeledContent("Registry ID", value: source.registryID)
        LabeledContent("Added", value: source.createdAt.formatted())
      }
      Section("Checking") {
        LabeledContent("Last check", value: source.lastCheckedAt?.formatted() ?? "never")
        LabeledContent("Outcome", value: source.lastCheckOutcome.rawValue)
        LabeledContent("Listings", value: source.lastListingCount.map(String.init) ?? "—")
        LabeledContent("Consecutive failures", value: String(source.consecutiveFailures))
        if let note = source.lastCheckNote { Text(note).foregroundStyle(.secondary) }
      }
      Section("Current listings") {
        ForEach(listings) { listing in
          VStack(alignment: .leading) {
            Text(listing.title)
            Text("\(ListingDisplay.listingDate(listing)) · \(listing.status.rawValue)")
              .font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      Section {
        NavigationLink {
          ClearedListingsView(source: source)
        } label: {
          LabeledContent("Cleared", value: clearedListings.count.formatted())
        }
      }
      Section("Capture") {
        Button {
          router.capture(source)
        } label: {
          Label("Open in browser", systemImage: "safari")
        }
        LabeledContent("Adapter", value: source.adapter ?? "—")
        LabeledContent("Adapter venue", value: source.adapterVenue ?? "—")
        LabeledContent("Registered hosts", value: source.registeredHosts)
        LabeledContent("Excluded hosts", value: source.excludedHosts)
        if let url = URL(string: source.listingURL) {
          Link(destination: url) { LabeledContent("Registry page", value: source.listingURL) }
        }
      }
      Section {
        if source.capturePageList.isEmpty {
          Text("No pages yet. Add one, and Capture becomes MultiCapture.")
            .foregroundStyle(.secondary)
        } else {
          let pages = source.capturePageList
          ForEach(pages) { page in
            Button {
              capturePageTitle = page.title
              renamingCapturePage = page.id
            } label: {
              VStack(alignment: .leading) {
                Text(page.title).foregroundStyle(.primary)
                Text(URL(string: page.url)?.path ?? page.url).font(.caption).foregroundStyle(.secondary)
              }
            }
            .swipeActions {
              Button("Delete", systemImage: "trash", role: .destructive) {
                sourceFixes.updateCapturePages(for: source) { $0.filter { $0.id != page.id } }
              }
            }
          }
          .onMove { offsets, destination in
            let movingIDs = offsets.sorted().filter { pages.indices.contains($0) }.map { pages[$0].id }
            let anchor = pages.indices.first { $0 >= destination && !offsets.contains($0) }.map { pages[$0].id }
            sourceFixes.updateCapturePages(for: source) { current in
              CapturePage.moving(current, ids: movingIDs, before: anchor)
            }
          }
        }
        if let currentPage,
          !source.capturePageList.contains(where: { canonicalPageURL($0.url) == canonicalPageURL(currentPage.url) }) {
          Button {
            sourceFixes.updateCapturePages(for: source) { CapturePage.adding(currentPage, to: $0) }
          } label: {
            VStack(alignment: .leading) {
              Text("Add the page you're on")
              Text(currentPage.title).font(.caption).foregroundStyle(.secondary)
            }
          }
        }
        Button("Add a URL…") {
          capturePageURL = ""
          capturePageURLIssue = nil
          showingAddCapturePageURL = true
        }
      } header: {
        HStack {
          Text("Capture pages")
          Spacer()
          #if os(iOS)
          EditButton()
          #endif
        }
      } footer: {
        Text("MultiCapture opens these pages in order, scrolls each until no more shows load, and reads them. Review then covers them all. For a list split over numbered pages, add each page.")
      }
      Section("Fixes") {
        if let startPageURL = source.startPageURL {
          LabeledContent("Start page", value: startPageURL)
          Text("Set in the app").font(.caption).foregroundStyle(.secondary)
          Button("Reset", role: .destructive) { sourceFixes.resetStartPage(for: source) }
        }
        if source.flaggedAt != nil {
          Label("Flagged", systemImage: "flag.fill").foregroundStyle(.secondary)
          if let note = source.flagNote { Text(note).foregroundStyle(.secondary) }
          Button("Unflag") { sourceFixes.unflag(source) }
        } else {
          Button("Flag…") { flagNote = ""; showingFlagPrompt = true }
        }
      }
    }
    .navigationTitle(source.name)
    .alert("Flag \(source.name)", isPresented: $showingFlagPrompt) {
      TextField("Note (optional)", text: $flagNote)
      Button("Flag") { sourceFixes.flag(source, note: flagNote) }
      Button("Cancel", role: .cancel) {}
    } message: { Text("Add a short note about what isn't working.") }
    .alert("Rename capture page", isPresented: Binding(
      get: { renamingCapturePage != nil }, set: { if !$0 { renamingCapturePage = nil } }
    )) {
      TextField("Title", text: $capturePageTitle)
      Button("Save") {
        if let id = renamingCapturePage {
          sourceFixes.updateCapturePages(for: source) { pages in
            pages.map { page in
              var page = page
              if page.id == id { page.title = capturePageTitle.trimmingCharacters(in: .whitespacesAndNewlines) }
              return page
            }
          }
        }
        renamingCapturePage = nil
      }
      Button("Cancel", role: .cancel) { renamingCapturePage = nil }
    }
    .alert("Add a URL…", isPresented: $showingAddCapturePageURL) {
      TextField("URL", text: $capturePageURL)
        #if os(iOS)
        .keyboardType(.URL)
        .textInputAutocapitalization(.never)
        #endif
        .autocorrectionDisabled()
      Button("Add") { addCapturePageFromTypedURL() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Add a page on a registered host for this source.")
    }
    .alert("Couldn't add capture page", isPresented: $showingCapturePageURLIssue) {
      Button("OK", role: .cancel) { capturePageURLIssue = nil }
    } message: {
      Text(capturePageURLIssue ?? "")
    }
    .onChange(of: flagNote) { _, value in
      if value.count > 200 { flagNote = String(value.prefix(200)) }
    }
    .alert("Couldn't update source", isPresented: Binding(
      get: { sourceFixes.errorMessage != nil }, set: { if !$0 { sourceFixes.errorMessage = nil } }
    )) {
      Button("OK", role: .cancel) { sourceFixes.errorMessage = nil }
    } message: { Text(sourceFixes.errorMessage ?? "") }
  }

  private var clearedListings: [Listing] {
    ClearedListingRows.make(listings: listings, reactions: reactions, now: .now)
  }

  private func addCapturePageFromTypedURL() {
    let source = currentSources.first ?? self.source
    guard let page = CapturePage.page(fromTypedURL: capturePageURL, for: source) else {
      let hosts = (try? JSONDecoder().decode([String].self, from: Data(source.registeredHosts.utf8))) ?? []
      capturePageURLIssue = "Use a page on \(hosts.joined(separator: ", "))."
      showingCapturePageURLIssue = true
      return
    }
    sourceFixes.updateCapturePages(for: source) { CapturePage.adding(page, to: $0) }
  }

  private func canonicalPageURL(_ value: String) -> String? {
    guard var components = URLComponents(string: value) else { return nil }
    components.fragment = nil
    return components.url?.absoluteString
  }
}

private struct ClearedListingsView: View {
  let source: Source
  @FetchAll(Listing.none) private var listings: [Listing]
  @FetchAll private var reactions: [Reaction]
  @State private var errorMessage: String?
  @Shared(.currentPersonID) private var currentPersonIDString

  init(source: Source) {
    self.source = source
    _listings = FetchAll(Listing.canonical.where { $0.sourceID.eq(source.id) }.order(by: \.startsAt))
  }

  private var clearedListings: [Listing] {
    ClearedListingRows.make(listings: listings, reactions: reactions, now: .now)
  }

  var body: some View {
    Group {
      if clearedListings.isEmpty {
        ContentUnavailableView("No cleared listings", systemImage: "checkmark.circle")
      } else {
        List(clearedListings) { listing in
          VStack(alignment: .leading, spacing: 3) {
            Text(listing.title).font(.headline)
            Text(ListingDisplay.listingDate(listing))
              .font(.caption).foregroundStyle(.secondary)
          }
          .swipeActions(edge: .trailing) {
            Button { keep(listing) } label: { Label("Keep", systemImage: "checkmark") }.tint(.green)
          }
        }
      }
    }
    .navigationTitle("Cleared · \(source.name)")
    .alert("Couldn't keep listing", isPresented: Binding(
      get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
    )) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
  }

  private func keep(_ listing: Listing) {
    @Dependency(\.defaultDatabase) var database
    let current = ClearedListingRows.latestReaction(for: listing.id, in: reactions)
    let reaction = Reaction(
      id: current?.id ?? UUID(), listingID: listing.id, kind: .kept,
      note: current?.note, authorID: UUID(uuidString: currentPersonIDString), updatedAt: .now
    )
    Task {
      do { try await database.write { db in try Reaction.upsertForListing(reaction, in: db) } }
      catch { errorMessage = error.localizedDescription }
    }
  }
}

private extension Source {
  var methodLabel: String { adapter.map { "\(method) (\($0))" } ?? method }
}

private enum ClearedListingRows {
  static func make(listings: [Listing], reactions: [Reaction], now: Date) -> [Listing] {
    let latest = Dictionary(grouping: reactions, by: \.listingID)
      .compactMapValues { WhatsOnProjection.latestReaction(in: $0) }
    let clearedIDs = Set(latest.values.filter { $0.kind == .cleared }.map(\.listingID))
    return listings.filter { clearedIDs.contains($0.id) && $0.isUpcoming(at: now) }
  }

  static func latestReaction(for listingID: Listing.ID, in reactions: [Reaction]) -> Reaction? {
    WhatsOnProjection.latestReaction(in: reactions.filter { $0.listingID == listingID })
  }
}
