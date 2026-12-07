import BrightLightsPlaces
import BrightLightsSchema
import MapPlacesKit
import SwiftUI

struct ShareConfirmView: View {
  @Bindable var model: ShareModel
  let providers: [NSItemProvider]
  let onClose: () -> Void

  var body: some View {
    NavigationStack {
      content
        .navigationTitle("Add to Bright Lights")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", action: onClose)
              .disabled(model.destination == .saving)
          }
          ToolbarItem(placement: .confirmationAction) {
            switch model.destination {
            case .already:
              Button("Done", action: onClose)
            case .add:
              Button("Add") { Task { await model.saveButtonTapped() } }
                .disabled(model.draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            case .loading, .search, .saving, .saved, .failure:
              EmptyView()
            }
          }
        }
        .navigationDestination(for: String.self) { query in
          ShareMapSearchView(query: query) { candidate in
            Task { await model.mapPlaceSelected(candidate) }
          }
        }
    }
    .task { await model.prepare(providers: providers) }
    .onChange(of: model.destination) { _, destination in
      if case .saved = destination { onClose() }
    }
  }

  @ViewBuilder
  private var content: some View {
    switch model.destination {
    case .loading:
      ProgressView("Reading share…").frame(maxWidth: .infinity, maxHeight: .infinity)
    case let .already(place):
      ContentUnavailableView {
        Label("Already in Places", systemImage: "checkmark.circle.fill")
      } description: {
        VStack(spacing: 4) {
          Text(place.name)
          Text(place.standing.shareTitle)
        }
      }
    case .add:
      Form {
        if case .add = model.destination,
          model.sharedPageName != nil || model.sharedPageAddress != nil {
          Section("From page") {
            if let sharedPageName = model.sharedPageName {
              Text(sharedPageName)
            }
            if let sharedPageAddress = model.sharedPageAddress {
              Text(sharedPageAddress).foregroundStyle(.secondary)
            }
          }
        }
        Section("Place") {
          VStack(alignment: .leading, spacing: 6) {
            Text("Name").font(.subheadline).foregroundStyle(.secondary)
            TextField("Place name", text: $model.draftName)
              .accessibilityLabel("Name")
          }
          VStack(alignment: .leading, spacing: 6) {
            Text("Kind").font(.subheadline).foregroundStyle(.secondary)
            Picker("Kind", selection: $model.kind) {
              ForEach(PlaceKind.allCases, id: \.self) { kind in
                Text(kind.shareTitle).tag(kind)
              }
            }
            .labelsHidden()
          }
          VStack(alignment: .leading, spacing: 6) {
            Text("Standing").font(.subheadline).foregroundStyle(.secondary)
            Picker("Standing", selection: $model.standing) {
              ForEach(PlaceStanding.shareOptions) { option in
                Text(option.title).tag(option.standing)
              }
            }
            .labelsHidden()
          }
        }
        if case let .add(candidate) = model.destination {
          Section("Location") {
            Text(candidate.address ?? candidate.regionName ?? "Apple Maps location")
              .foregroundStyle(.secondary)
            NavigationLink(value: candidate.name) { Label("Search Maps", systemImage: "magnifyingglass") }
          }
        }
      }
    case let .search(query):
      ContentUnavailableView {
        Label("No matching place found", systemImage: "mappin.and.ellipse")
      } description: {
        Text("Search Apple Maps to choose the place for this share.")
      } actions: {
        NavigationLink(value: query) { Label("Search Maps", systemImage: "magnifyingglass") }
          .buttonStyle(.borderedProminent)
      }
    case .saving:
      ProgressView("Saving place…").frame(maxWidth: .infinity, maxHeight: .infinity)
    case .saved:
      ProgressView("Finishing…").frame(maxWidth: .infinity, maxHeight: .infinity)
    case let .failure(message):
      ContentUnavailableView("Couldn't read this share", systemImage: "exclamationmark.triangle", description: Text(message))
    }
  }
}

private struct ShareMapSearchView: View {
  @Environment(\.dismiss) private var dismiss
  @State private var model = MapPlaceSearchModel(regions: [PlaceSearchRegions.newYork], biased: true)
  @State private var isResolving = false

  let query: String
  let onSelect: (MapPlace) -> Void

  var body: some View {
    @Bindable var model = model
    List {
      if isResolving { ProgressView("Opening in Maps…") }
      ForEach(model.results) { result in
        Button {
          Task { await resultTapped(result) }
        } label: {
          VStack(alignment: .leading, spacing: 3) {
            Text(result.title).font(.headline)
            if !result.subtitle.isEmpty {
              Text(result.subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
      }
    }
    .searchable(text: $model.query, prompt: "Search Apple Maps")
    .navigationTitle("Search Maps")
    .task { model.query = query }
  }

  private func resultTapped(_ result: MapPlaceSearchResult) async {
    isResolving = true
    defer { isResolving = false }
    guard let place = await model.resolve(result) else { return }
    model.resultTapped()
    onSelect(place)
    dismiss()
  }
}
