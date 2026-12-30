import Dependencies
import BrightLightsSchema
import BrightLightsPlaces
import MapPlacesKit
import SQLiteData
import SwiftUI

struct ListEntryEditor: View {
  @Environment(\.dismiss) private var dismiss
  @State var fields: PlaceListEntryFields
  let pages: [String]
  var ratings: [String] = []
  let onSave: (PlaceListEntryFields) async throws -> Void
  @State private var error: String?

  private func text(_ key: WritableKeyPath<PlaceListEntryFields, String?>) -> Binding<String> {
    Binding(get: { fields[keyPath: key] ?? "" }, set: { fields[keyPath: key] = $0 })
  }

  var body: some View {
    Form {
      Section {
        TextField("Name as listed", text: $fields.nameAsListed)
      } footer: { Text("Only used to find this entry when the list is updated. The app shows the place’s own name.") }
      if pages.count > 1 {
        Picker("Page", selection: Binding(get: { fields.pageURL ?? pages.first ?? "" },
          set: { fields.pageURL = $0 })) {
          ForEach(Array(pages.enumerated()), id: \.offset) { index, page in
            Text("Page \(index + 1) · \(URL(string: page)?.path ?? page)").tag(page)
          }
        }
      }
      TextField("Rank", value: $fields.rank, format: .number)
      Section("Rating") {
        TextField("Rating", text: Binding(get: { fields.ratingAsListed ?? "" }, set: {
          fields.ratingAsListed = $0
          fields.ratingEdited = true
        }), prompt: Text("★, 8.4, 4.5/5"))
          .accessibilityIdentifier("list-entry-rating")
        if PlaceListNames.starsAvailable(ratings: ratings) {
          HStack {
            ForEach(1...3, id: \.self) { count in
              let stars = String(repeating: "★", count: count)
              Button {
                fields.ratingAsListed = fields.ratingAsListed == stars ? nil : stars
                fields.ratingEdited = true
              } label: {
                Text(stars).foregroundStyle(fields.ratingAsListed == stars ? Color.accentColor : Color.secondary)
                  .frame(maxWidth: .infinity)
              }
              .buttonStyle(.bordered)
              .accessibilityAddTraits(fields.ratingAsListed == stars ? .isSelected : [])
            }
          }
        }
      }
      TextField("Details", text: text(\.detailsAsListed))
      TextField("Blurb", text: text(\.blurb), axis: .vertical).lineLimit(3...10)
    }
    .navigationTitle("List entry")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      ToolbarItem(placement: .confirmationAction) {
        Button("Save") {
          Task {
            do { try await onSave(fields); dismiss() } catch { self.error = error.localizedDescription }
          }
        }.disabled(fields.nameAsListed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }
    .alert("Couldn't save entry", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
      Button("OK", role: .cancel) { error = nil }
    } message: { Text(error ?? "") }
  }
}

struct ListPlacePicker: View {
  @Environment(\.dismiss) private var dismiss
  let places: [Place]
  let currentIDs: Set<UUID>
  let householdID: UUID
  let onSelect: (Place) -> Void
  @State private var query = ""
  @State private var maps = false
  @State private var error: String?
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var now
  @Dependency(\.uuid) private var uuid

  var body: some View {
    List {
      ForEach(places.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
        .sorted { NameOrder.areInIncreasingOrder($0.name, $1.name) }) { place in
        Button { onSelect(place) } label: {
          VStack(alignment: .leading) {
            Text(place.name)
            if let address = place.address { Text(address).font(.caption).foregroundStyle(.secondary) }
          }
        }.disabled(currentIDs.contains(place.id))
      }
      Button("Find in Apple Maps…") { maps = true }
    }
    .searchable(text: $query)
    .navigationTitle("Add a place")
    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    .sheet(isPresented: $maps) {
      NavigationStack {
        MapPlacePicker(initialQuery: query, title: "Find a place") { captured in
          let date = now, id = uuid()
          Task {
            do {
              let place = try await database.write { db in
                try PlaceOperations.add(captured, kind: PlaceKind(pointOfInterestCategory: captured.pointOfInterestCategory), householdID: householdID,
                  standing: .toTry(.someday), now: date, id: id, in: db)
              }
              maps = false
              onSelect(place)
            } catch { self.error = error.localizedDescription }
          }
        }
      }
    }
    .alert("Couldn't add place", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
      Button("OK", role: .cancel) { error = nil }
    } message: { Text(error ?? "") }
  }
}
