import BrightLightsPlaces
import BrightLightsSchema
import MapKit
import MapPlacesKit
import SwiftUI

struct MapPlaceSearchOverlay: View {
  let search: MapPlaceSearchModel
  let places: [Place]
  let householdID: UUID?
  let onSelect: (PlaceMapSearchSelection) -> Void
  let onClear: () -> Void

  @FocusState private var isFocused: Bool
  @State private var resolvedSuggestions: [UUID: MapPlace] = [:]
  @State private var suggestionResolutionTasks: [UUID: Task<MapPlace?, Never>] = [:]
  @State private var resolutionError: String?

  // Bound MapKit resolve requests per query; remaining suggestions resolve only when picked.
  private static let maximumPrefetchedSuggestions = 3

  var body: some View {
    @Bindable var search = search
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("Search places and Maps", text: $search.query)
          #if os(iOS)
          .textInputAutocapitalization(.words)
          #endif
          .submitLabel(.search)
          .focused($isFocused)
          .onSubmit { Task { await selectFirstResult() } }
        if !search.query.isEmpty {
          Button {
            search.cancelButtonTapped()
            resolvedSuggestions = [:]
            resolutionError = nil
            isFocused = false
            onClear()
          } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Clear map search")
        }
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 11)

      if isFocused && !search.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        let ourPlaces = householdID.map {
          PlaceMapSearchResult.matchingPlaces(places, householdID: $0, query: search.query)
        } ?? []
        let results = PlaceMapSearchResult.merged(
          ourPlaces: ourPlaces, appleResults: search.results, savedPlaces: places,
          resolvedSuggestions: resolvedSuggestions
        )
        if !results.isEmpty {
          Divider()
          ScrollView {
            LazyVStack(spacing: 0, pinnedViews: []) {
              let local = results.compactMap { result -> Place? in
                if case let .ourPlace(place) = result { place } else { nil }
              }
              let maps = results.compactMap { result -> MapPlaceSearchResult? in
                if case let .appleMap(place) = result { place } else { nil }
              }
              if !local.isEmpty {
                resultHeading("Our places")
                ForEach(local) { place in
                  Button {
                    onSelect(.card(place.id))
                    search.resultTapped()
                    resolutionError = nil
                    isFocused = false
                  } label: {
                    SearchResultRow(
                      title: place.name, subtitle: place.standing.searchTitle,
                      systemImage: place.kind.symbol
                    )
                  }
                  .buttonStyle(.plain)
                }
              }
              if !maps.isEmpty {
                if !local.isEmpty { Divider().padding(.leading, 14) }
                resultHeading("Apple Maps")
                if let resolutionError {
                  Text(resolutionError)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                }
                ForEach(maps) { result in
                  Button { Task { await select(result) } } label: {
                    SearchResultRow(
                      title: result.title, subtitle: result.subtitle,
                      systemImage: result.pointOfInterestCategory.map { PlaceKind(pointOfInterestCategory: $0).symbol } ?? "mappin"
                    )
                  }
                  .buttonStyle(.plain)
                }
              }
            }
          }
          .frame(maxHeight: 280)
        }
      }
    }
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
    .frame(maxWidth: 460)
    .padding(.horizontal, 12)
    .padding(.top, 8)
    .onChange(of: search.query) { _, _ in resolutionError = nil }
    .task(id: search.results) { await prefetchSuggestions(from: search.results) }
  }

  private func resultHeading(_ title: String) -> some View {
    Text(title.uppercased())
      .font(.caption.weight(.semibold))
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 14)
      .padding(.top, 10)
      .padding(.bottom, 4)
  }

  private func selectFirstResult() async {
    let ourPlaces = householdID.map {
      PlaceMapSearchResult.matchingPlaces(places, householdID: $0, query: search.query)
    } ?? []
    if let place = ourPlaces.first {
      onSelect(.card(place.id))
      search.resultTapped()
      resolutionError = nil
      isFocused = false
    } else if let result = search.results.first {
      await select(result)
    }
  }

  private func select(_ result: MapPlaceSearchResult) async {
    resolutionError = nil
    let candidate = await resolve(result)
    guard !Task.isCancelled else { return }
    guard let selection = PlaceMapSearchResult.selection(for: candidate, savedPlaces: places) else {
      resolutionError = "Couldn't load this Maps result. Try selecting it again."
      return
    }
    onSelect(selection)
    search.resultTapped()
    resolvedSuggestions = [:]
    suggestionResolutionTasks.values.forEach { $0.cancel() }
    suggestionResolutionTasks = [:]
    isFocused = false
  }

  private func resolve(_ result: MapPlaceSearchResult) async -> MapPlace? {
    guard case let .suggestion(suggestion) = result else { return await search.resolve(result) }
    if let place = resolvedSuggestions[suggestion.id] { return place }
    if let task = suggestionResolutionTasks[suggestion.id] { return await task.value }
    return await search.resolve(result)
  }

  private func prefetchSuggestions(from results: [MapPlaceSearchResult]) async {
    suggestionResolutionTasks.values.forEach { $0.cancel() }
    resolvedSuggestions = [:]
    let suggestions = results.compactMap { result -> MapPlaceSuggestion? in
      if case let .suggestion(suggestion) = result { suggestion } else { nil }
    }.prefix(Self.maximumPrefetchedSuggestions)
    var tasks: [UUID: Task<MapPlace?, Never>] = [:]
    for suggestion in suggestions {
      tasks[suggestion.id] = Task { await search.resolve(.suggestion(suggestion)) }
    }
    suggestionResolutionTasks = tasks
    await withTaskCancellationHandler {
      await withTaskGroup(of: (UUID, MapPlace?).self) { group in
        for (id, task) in tasks {
          group.addTask { (id, await task.value) }
        }
        for await (id, place) in group where !Task.isCancelled {
          if let place { resolvedSuggestions[id] = place }
        }
      }
    } onCancel: {
      tasks.values.forEach { $0.cancel() }
    }
    if Set(suggestionResolutionTasks.keys) == Set(tasks.keys) {
      suggestionResolutionTasks = [:]
    }
  }
}

private struct SearchResultRow: View {
  let title: String
  let subtitle: String
  let systemImage: String

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: systemImage).foregroundStyle(.tint).frame(width: 24)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).foregroundStyle(.primary).lineLimit(1)
        if !subtitle.isEmpty {
          Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
      }
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .contentShape(Rectangle())
  }
}

private extension PlaceStanding {
  var searchTitle: String {
    switch self {
    case .toTry: "To try"
    case .tried: "Tried"
    case .notForUs: "Not for us"
    }
  }
}
