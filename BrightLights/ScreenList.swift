import BrightLightsSchema
import BrightLightsTaste
import Dependencies
import LLMClientKit
import SQLiteData
import SwiftUI
import Sharing

enum ScreenContent {
  case source(Source, [Listing])
  case everything([ReviewSection])

  var listings: [Listing] {
    switch self {
    case let .source(_, listings): listings
    case let .everything(sections): sections.flatMap { $0.rows.map(\.listing) }
    }
  }

  var groups: [(source: Source, listings: [Listing])] {
    switch self {
    case let .source(source, listings): return [(source, listings)]
    case let .everything(sections):
      let rows = sections.flatMap(\.rows)
      return Dictionary(grouping: rows, by: \.source.id).values.compactMap { group in
        guard let source = group.first?.source else { return nil }
        return (source, group.map(\.listing))
      }.sorted { $0.source.id.uuidString < $1.source.id.uuidString }
    }
  }

  var householdID: UUID? {
    switch self {
    case let .source(source, _): source.householdID
    case let .everything(sections): sections.first?.rows.first?.source.householdID
    }
  }
}

struct ScreenList: View {
  @Environment(\.openURL) private var openURL
  @FetchAll(Stay.order(by: \.arrivesOn)) private var stays
  @FetchAll(ArtistPlay.canonical) private var artistPlays
  // Freeze the presented rows so newly synced listings remain unscreened.
  @State private var content: ScreenContent
  let tasteRecords: [TasteRecord]
  let tasteNotes: [TasteNote]
  let people: [Person]
  let unscreenedListingIDs: Set<Listing.ID>?
  let onDone: (Set<Listing.ID>) -> Void
  let showsEventPageButton: Bool
  var onCancel: (() -> Void)? = nil

  @State private var kept = Set<Listing.ID>()
  @State private var tasteCounts: TasteCounts
  @State private var isSuggesting = Set<Listing.ID>()
  @State private var suggestionError: String?
  @State private var showingError = false
  @State private var errorMessage = ""
  @Dependency(\.apiKeyStore) private var apiKeyStore
  @Dependency(\.modelClient) private var modelClient
  @Shared(.fileStorage(.documentsDirectory.appending(path: "BrightLightsTasteSuggestions.json")))
  private var suggestionCache: [String: TastePrompt.CachedSuggestion] = [:]
  @Shared(.currentPersonID) private var currentPersonIDString
  @Shared(.appStorage("brightLightsScreenSort")) private var sortModeRaw = ScreenSortMode.likelyFirst.rawValue

  init(
    content: ScreenContent, tasteRecords: [TasteRecord], tasteNotes: [TasteNote],
    people: [Person], unscreenedListingIDs: Set<Listing.ID>?,
    onDone: @escaping (Set<Listing.ID>) -> Void,
    onCancel: (() -> Void)? = nil,
    showsEventPageButton: Bool = false
  ) {
    _content = State(initialValue: content)
    self.tasteRecords = tasteRecords
    self.tasteNotes = tasteNotes
    self.people = people
    self.unscreenedListingIDs = unscreenedListingIDs
    self.onDone = onDone
    self.onCancel = onCancel
    self.showsEventPageButton = showsEventPageButton
    _tasteCounts = State(initialValue: TasteCounts(records: tasteRecords.filter { $0.householdID == content.householdID }))
  }

  private var visibleIDs: Set<Listing.ID> { Set(content.listings.map(\.id)) }
  private var selectedIDs: Set<Listing.ID> { kept.intersection(visibleIDs) }
  private var selectedCount: Int { selectedIDs.count }
  private var visibleClearedCount: Int { visibleIDs.count - selectedCount }
  private func sortedListings(_ listings: [Listing], lookup: ArtistPlaysLookup, sourceRegistryID: (Listing) -> String) -> [Listing] {
    let verdicts = Dictionary(uniqueKeysWithValues: suggestionCache.compactMap { key, cached in
      UUID(uuidString: key).map { ($0, cached.verdict) }
    })
    return tasteCounts.sorted(
      listings, sourceRegistryID: sourceRegistryID, likelyFirst: sortMode == .likelyFirst,
      verdicts: verdicts, artistKeys: lookup.artistKeys,
      titleArtistKeys: lookup.titleArtistKeys
    )
  }
  private var sortMode: ScreenSortMode {
    get { ScreenSortMode(rawValue: sortModeRaw) ?? .likelyFirst }
    nonmutating set { $sortModeRaw.withLock { $0 = newValue.rawValue } }
  }
  private var doneTitle: String {
    "Keep \(selectedCount) · Clear \(visibleClearedCount)"
  }

  private var header: String {
    switch content {
    case let .source(source, _): source.name
    case .everything: "\(visibleIDs.count) to review"
    }
  }

  var body: some View {
    let lookup = ArtistPlaysLookup(plays: artistPlays, householdID: content.householdID)
    List {
      if let suggestionError {
        Text(suggestionError).font(.caption).foregroundStyle(.secondary)
      }
      switch content {
      case let .source(source, listings):
        ForEach(sortedListings(listings, lookup: lookup, sourceRegistryID: { _ in source.registryID })) { listing in
          listingRow(listing, source: source, showsSource: false, lookup: lookup)
        }
      case let .everything(sections):
        ForEach(sections) { section in
          let sources = Dictionary(uniqueKeysWithValues: section.rows.map { ($0.id, $0.source) })
          Section(section.title) {
            ForEach(sortedListings(section.rows.map(\.listing), lookup: lookup, sourceRegistryID: { sources[$0.id]!.registryID })) { listing in
              if let source = sources[listing.id] {
                listingRow(listing, source: source, showsSource: true, lookup: lookup)
              }
            }
          }
        }
      }
    }
    .safeAreaInset(edge: .top, spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        HStack {
          if let onCancel { Button("Back", action: onCancel) }
          Text(header).font(.headline).lineLimit(1)
          Spacer(minLength: 8)
          sortMenu
        }
        StayRibbonView(stays: stays)
      }
      .padding(.horizontal)
      .padding(.vertical, 10)
      .background(.bar)
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      Button(doneTitle) { saveScreen() }
        .buttonStyle(.borderedProminent)
        .frame(maxWidth: .infinity)
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }
    .onChange(of: tasteRecords) { _, records in
      tasteCounts = TasteCounts(records: records.filter { $0.householdID == content.householdID })
    }
    .task { await requestSuggestionsIfNeeded() }
    .alert("Couldn't save screen", isPresented: $showingError) {
      Button("OK", role: .cancel) {}
    } message: { Text(errorMessage) }
  }

  private var sortMenu: some View {
    Menu {
          Picker("Sort", selection: Binding(
            get: { sortMode }, set: { sortMode = $0 }
          )) {
            Text("Likely first").tag(ScreenSortMode.likelyFirst)
            Text("By date").tag(ScreenSortMode.byDate)
          }
    } label: {
      Label {
        HStack { Text("Sort"); Image(systemName: "chevron.down") }
      } icon: {
        Image(systemName: "arrow.up.arrow.down")
      }
    }
  }

  private func listingRow(_ listing: Listing, source: Source, showsSource: Bool, lookup: ArtistPlaysLookup) -> some View {
    HStack(spacing: 12) {
      Button { toggle(listing.id) } label: { listingSelectionLabel(listing, source: source, showsSource: showsSource, lookup: lookup) }
        .buttonStyle(.plain)
        .accessibilityValue(kept.contains(listing.id) ? "Kept" : "Not kept")
      if let url = eventPageURL(for: listing, source: source) {
        Button { openURL(url) } label: {
          Image(systemName: "arrow.up.right.square")
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Open event page")
      }
    }
  }

  private func listingSelectionLabel(_ listing: Listing, source: Source, showsSource: Bool, lookup: ArtistPlaysLookup) -> some View {
    HStack(spacing: 12) {
      Image(systemName: kept.contains(listing.id) ? "checkmark.circle.fill" : "circle")
        .foregroundStyle(kept.contains(listing.id) ? Color.accentColor : Color.secondary)
      VStack(alignment: .leading, spacing: 3) {
        Text(listing.title).font(.headline)
        Text(metadata(for: listing, source: showsSource ? source : nil)).font(.subheadline).foregroundStyle(.secondary)
        if !showsSource { placementTag(for: listing) }
        let performers = ListingDisplay.performerNames(listing.performers)
        if !performers.isEmpty { Text(performers).font(.subheadline).foregroundStyle(.secondary) }
        if let evidence = tasteCounts.result(for: listing, sourceRegistryID: source.registryID).evidence {
          Text(evidence.line).font(.caption).foregroundStyle(.secondary)
        }
        if let line = lookup.line(for: listing) {
          Text(line).font(.caption).foregroundStyle(.secondary)
        }
        if isSuggesting.contains(listing.id) {
          Text("Suggesting…").font(.caption).foregroundStyle(.secondary)
        } else if let suggestion = suggestionCache[listing.id.uuidString] {
          if suggestion.verdict != .unsure {
            Text(suggestion.verdict == .keep ? "Likely keep" : "Likely clear")
              .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
          }
          if let reason = suggestion.reason, !reason.isEmpty {
            Text(reason).font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      Spacer(minLength: 0)
    }
    .contentShape(.rect)
  }

  @ViewBuilder private func placementTag(for listing: Listing) -> some View {
    switch StayWindows.placement(of: listing.startsAt, in: stays, calendar: .current) {
    case let .inStay(stay):
      let title = StayWindows.title(stay, calendar: .current)
      Text("\(title) stay")
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color.accentColor.opacity(0.14), in: Capsule())
        .foregroundStyle(Color.accentColor)
        .accessibilityLabel("In the \(title) stay")
    case .away:
      Text("Away").font(.caption).foregroundStyle(.secondary)
    case .unplanned:
      EmptyView()
    }
  }

  private func eventPageURL(for listing: Listing, source: Source) -> URL? {
    guard showsEventPageButton,
      let url = ListingDisplay.links(
        eventURL: listing.eventURL, ticketURL: listing.ticketURL, listingURL: source.listingURL
      ).first?.url
    else { return nil }
    return URL(string: url)
  }

  private func toggle(_ id: Listing.ID) {
    if kept.contains(id) { kept.remove(id) } else { kept.insert(id) }
  }

  private func saveScreen() {
    @Dependency(\.defaultDatabase) var database
    let visibleIDs = self.visibleIDs
    let selectedIDs = self.selectedIDs
    let clearedIDs = visibleIDs.subtracting(selectedIDs)
    let suggestions = visibleIDs.reduce(into: [Listing.ID: TasteSuggestion]()) { result, id in
      guard !isSuggesting.contains(id), let cached = suggestionCache[id.uuidString] else { return }
      result[id] = cached.verdict
    }
    let authorID = UUID(uuidString: currentPersonIDString)
    Task {
      do {
        try await database.write { db in
          _ = try Reaction.screen(
            kept: selectedIDs, cleared: clearedIDs,
            suggestions: suggestions,
            authorID: authorID, now: .now, in: db
          )
        }
        onDone(visibleIDs)
      } catch {
        errorMessage = error.localizedDescription
        showingError = true
      }
    }
  }

  private func metadata(for listing: Listing, source: Source?) -> String {
    var parts = [source?.name, ListingDisplay.listingDate(listing)].compactMap { $0 }
    if let room = listing.room, !room.isEmpty { parts.append(room) }
    return parts.joined(separator: " · ")
  }

  @MainActor
  private func requestSuggestionsIfNeeded() async {
    let now = Date.now
    guard let provider = FrontierResolver().resolve(isConfigured: { apiKeyStore.key($0) != nil }) else {
      suggestionError = "Add a model key in Settings for suggestions"
      return
    }
    suggestionError = nil
    let fresh = Set(suggestionCache.compactMap { key, value in
      now.timeIntervalSince(value.suggestedAt) < 14 * 24 * 60 * 60 ? key : nil
    })
    let staleRows = content.listings.filter { !fresh.contains($0.id.uuidString) }
    guard !staleRows.isEmpty else { return }
    let staleIDs = Set(staleRows.map(\.id))
    isSuggesting.formUnion(staleIDs)
    defer { isSuggesting.subtract(staleIDs) }
    let householdPlays = artistPlays.filter { $0.householdID == content.householdID }
    let batches = content.groups.flatMap { group in
      TastePrompt.batches(
        listings: group.listings.filter { staleIDs.contains($0.id) }, source: group.source,
        records: tasteRecords.filter { $0.householdID == group.source.householdID },
        notes: tasteNotes.filter { $0.householdID == group.source.householdID },
        people: people.filter { $0.householdID == group.source.householdID },
        counts: tasteCounts, artistPlays: householdPlays
      )
    }
    for batch in batches {
      guard !Task.isCancelled else { return }
      do {
        let response = try await modelClient.complete(batch.request)
        guard !Task.isCancelled else { return }
        let parsed = TastePrompt.parse(response.text, rowIDs: batch.rowIDs)
        $suggestionCache.withLock { cache in
          cache = TastePrompt.prunedCache(cache, keeping: unscreenedListingIDs)
          for id in batch.rowIDs {
            guard let suggestion = parsed[id] else { continue }
            cache[id.uuidString] = TastePrompt.CachedSuggestion(
              verdict: suggestion.verdict, reason: suggestion.reason, provider: provider,
              suggestedAt: now
            )
          }
        }
        isSuggesting.subtract(Set(batch.rowIDs))
      } catch {
        if !Task.isCancelled { suggestionError = "Suggestions failed: \(error.localizedDescription)" }
        return
      }
    }
  }
}

private enum ScreenSortMode: String, Hashable {
  case likelyFirst
  case byDate
}
