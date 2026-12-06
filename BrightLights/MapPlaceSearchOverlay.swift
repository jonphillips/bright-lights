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

  @FocusState private var isFocused: Bool
  @State private var resolvedSuggestions: [UUID: MapPlace] = [:]
  @State private var hasResolvedCurrentSuggestions = false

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
            isFocused = false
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
        let visibleAppleResults = search.results.filter { result in
          if case .suggestion = result { hasResolvedCurrentSuggestions } else { true }
        }
        let results = PlaceMapSearchResult.merged(
          ourPlaces: ourPlaces, appleResults: visibleAppleResults, savedPlaces: places,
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
                  Button { onSelect(.card(place.id)); isFocused = false } label: {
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
    .task(id: search.results) {
      resolvedSuggestions = [:]
      hasResolvedCurrentSuggestions = false
      for result in search.results {
        guard !Task.isCancelled, case .suggestion = result,
          let place = await search.resolve(result), !Task.isCancelled,
          case let .suggestion(suggestion) = result else { continue }
        resolvedSuggestions[suggestion.id] = place
      }
      hasResolvedCurrentSuggestions = true
    }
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
      isFocused = false
    } else if let result = search.results.first {
      await select(result)
    }
  }

  private func select(_ result: MapPlaceSearchResult) async {
    let candidate: MapPlace?
    if case let .suggestion(suggestion) = result, let resolved = resolvedSuggestions[suggestion.id] {
      candidate = resolved
    } else {
      candidate = await search.resolve(result)
    }
    guard let candidate, !Task.isCancelled else { return }
    let selection = PlaceMapSearchResult.selection(for: candidate, savedPlaces: places)
    onSelect(selection)
    search.resultTapped()
    resolvedSuggestions = [:]
    isFocused = false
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
