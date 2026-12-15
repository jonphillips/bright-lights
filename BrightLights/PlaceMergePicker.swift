import BrightLightsExtraction
import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import SQLiteData
import SwiftUI

struct PlaceMergePicker: View {
  @Environment(\.dismiss) private var dismiss
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var now
  @FetchAll private var places: [Place]
  @FetchAll private var entries: [PlaceListEntry]
  @FetchAll private var lists: [PlaceList]
  let place: Place
  let onMerged: (Place) -> Void
  @State private var query = ""
  @State private var picked: Place?
  @State private var preview: PlaceOperations.MergePreview?
  @State private var reversePreview: PlaceOperations.MergePreview?
  @State private var confirming = false
  @State private var error: String?

  var body: some View {
    List {
      ForEach(PlaceDistance.nearest(to: place, among: places).filter {
        query.isEmpty || PlaceNameNormalization.normalized($0.place.name).contains(PlaceNameNormalization.normalized(query))
      }, id: \.place.id) { candidate in
        Button {
          picked = candidate.place
          Task {
            do {
              let copyID = place.id, keptID = candidate.place.id
              let previews = try await database.read { db in
                (try PlaceOperations.mergePreview(copyID, into: keptID, in: db),
                  try PlaceOperations.mergePreview(keptID, into: copyID, in: db))
              }
              preview = previews.0
              reversePreview = previews.1
              confirming = true
            } catch { self.error = error.localizedDescription }
          }
        } label: {
          VStack(alignment: .leading) {
            Text(candidate.place.name)
            Text([candidate.place.address, PlaceDistance.text(candidate.meters)].compactMap { $0 }.joined(separator: " · "))
              .font(.caption).foregroundStyle(.secondary)
            let listIDs = Set(entries.filter { $0.placeID == candidate.place.id && $0.leftOn == nil }.map(\.listID))
            Text(lists.filter { listIDs.contains($0.id) }.map { PlaceListShortName.value(for: $0) }.joined(separator: " · "))
              .font(.caption).foregroundStyle(.secondary)
          }
        }
      }
    }
    .searchable(text: $query)
    .navigationTitle("Same place as…")
    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    .confirmationDialog("Merge places?", isPresented: $confirming, titleVisibility: .visible) {
      if let picked {
        Button("Keep \(picked.name)") { merge(copy: place, kept: picked) }
        Button("Keep this one") { merge(copy: picked, kept: place) }
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      if let picked, let preview {
        Text("Keeping \(picked.name) moves \(summary(preview)). Keeping \(place.name) moves \(reversePreview.map(summary) ?? "nothing"). The copy is deleted.")
      }
    }
    .alert("Couldn't merge places", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
      Button("OK", role: .cancel) { error = nil }
    } message: { Text(error ?? "") }
  }

  private func summary(_ preview: PlaceOperations.MergePreview) -> String {
    ([preview.lists.joined(separator: ", ")].filter { !$0.isEmpty } +
      ["\(preview.visits) visits", "\(preview.labels) labels", "\(preview.pictures) pictures", "\(preview.stays) stay picks"])
      .joined(separator: " · ")
  }

  private func merge(copy: Place, kept: Place) {
    let date = now
    Task {
      do {
        try await database.write { db in try PlaceOperations.merge(copy.id, into: kept.id, now: date, in: db) }
        dismiss()
        onMerged(kept)
      } catch { self.error = error.localizedDescription }
    }
  }
}
