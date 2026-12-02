import BrightLightsPlaces
import MapPlacesKit
import SwiftUI

struct MapPlacePicker: View {
  @Environment(\.dismiss) private var dismiss
  @State private var model = MapPlaceSearchModel(regions: [PlaceSearchRegions.newYork], biased: true)
  @State private var isResolving = false
  @State private var errorMessage: String?
  let initialQuery: String
  let title: String
  let onSelect: (MapPlace) -> Void

  var body: some View {
    @Bindable var model = model
    List {
      if isResolving { ProgressView("Opening in Maps…") }
      ForEach(model.results) { result in
        Button {
          Task {
            isResolving = true
            defer { isResolving = false }
            guard let place = await model.resolve(result) else {
              errorMessage = "Apple Maps couldn't open that result. Try another place."
              return
            }
            model.resultTapped()
            onSelect(place)
          }
        } label: {
          VStack(alignment: .leading, spacing: 3) {
            Text(result.title).font(.headline)
            if !result.subtitle.isEmpty { Text(result.subtitle).font(.subheadline).foregroundStyle(.secondary) }
          }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }.buttonStyle(.plain)
      }
    }
    .searchable(text: $model.query, prompt: "Search Apple Maps")
    .navigationTitle(title)
    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    .alert("Couldn't open place", isPresented: Binding(
      get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
    )) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
    .onAppear { model.query = initialQuery }
  }
}
