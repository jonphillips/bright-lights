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
        .accessibilityIdentifier("merge-candidate-\(candidate.place.id.uuidString)")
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
        Text("\(moves(keeping: picked.name, preview)) \(moves(keeping: "this one", reversePreview)) The other place is deleted.")
      }
    }
    .alert("Couldn't merge places", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
      Button("OK", role: .cancel) { error = nil }
    } message: { Text(error ?? "") }
  }

  /// "Keep Lantern Room to move the Glow Guide entry, 2 labels and 1 picture to it." Zero counts are left out.
  private func moves(keeping name: String, _ preview: PlaceOperations.MergePreview?) -> String {
    func count(_ value: Int, _ noun: String) -> String? {
      value == 0 ? nil : "\(value) \(noun)\(value == 1 ? "" : "s")"
    }
    let parts = (preview?.lists ?? []).map { "the \($0) entry" } + [preview.flatMap { count($0.visits, "visit") },
      preview.flatMap { count($0.labels, "label") }, preview.flatMap { count($0.pictures, "picture") },
      preview.flatMap { count($0.stays, "stay pick") }].compactMap { $0 }
    return parts.isEmpty ? "Keep \(name): nothing moves." : "Keep \(name) to move \(parts.formatted(.list(type: .and))) to it."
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
