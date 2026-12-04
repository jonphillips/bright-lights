import BrightLightsPlaces
import BrightLightsSchema
import MapPlacesKit
import SQLiteData
import SwiftUI

struct ListImportReviewView: View {
  @Environment(\.dismiss) private var dismiss
  @FetchAll(PlaceList.order(by: \.createdAt)) private var lists: [PlaceList]
  @FetchAll(PlaceListEntry.order(by: \.rank)) private var entries: [PlaceListEntry]
  @FetchAll private var places: [Place]
  @FetchAll(Household.order(by: \.createdAt)) private var households: [Household]
  @State private var model: ListImportModel
  let onImported: ([PlaceListPhoto]) -> Void

  init(payload: ListImportPayload, onImported: @escaping ([PlaceListPhoto]) -> Void = { _ in }) {
    self.onImported = onImported
    _model = State(initialValue: ListImportModel(
      extraction: payload.extraction, matching: payload.matching, pageURL: payload.pageURL
    ))
  }

  var body: some View {
    @Bindable var model = model
    List {
      if let updatingList = model.updatingList {
        Section {
          Text("Updating \(updatingList.title)").font(.headline)
          Text("\(model.knownUpdateCount) entries update without review.").font(.subheadline)
        }
      } else {
        Section("List") {
          TextField("Title", text: $model.title)
          TextField("Publisher", text: $model.publisher)
        }
      }
      Section(model.updatingList == nil ? "Review entries" : "New entries · \(model.rowsForReview.count)") {
        ForEach(model.rowsForReview) { row in rowView(row) }
      }
      let leftEntries = model.leftEntries
      if model.updatingList != nil, !leftEntries.isEmpty {
        Section("Left the list") {
          ForEach(leftEntries) { entry in
            VStack(alignment: .leading) {
              Text("\(entry.rank.map { "\($0). " } ?? "")\(entry.nameAsListed)")
              if let address = entry.addressAsListed { Text(address).font(.caption).foregroundStyle(.secondary) }
            }
          }
        }
      }
    }
    .navigationTitle(model.updatingList == nil ? "Review list" : "Review update")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      ToolbarItem(placement: .confirmationAction) {
        Button(model.importButtonTitle) { importList() }
          .disabled(!model.incoming.canImport || households.first == nil || model.isImporting)
      }
    }
    .task { model.prepareReimport(lists: lists, entries: entries, places: places) }
    .sheet(item: Binding(get: { model.destination }, set: { if $0 == nil { model.dismissDestination() } })) { destination in
      NavigationStack {
        if case let .search(rowID) = destination,
          let row = model.incoming.rows.first(where: { $0.id == rowID }) {
          MapPlacePicker(initialQuery: row.entry.name, title: "Search Maps") { place in
            model.resolve(rowID: row.id, to: place)
          }
        }
      }
    }
    .alert("Couldn't import list", isPresented: Binding(
      get: { if case .error = model.destination { true } else { false } },
      set: { if !$0 { model.dismissDestination() } }
    )) {
      Button("OK", role: .cancel) { model.dismissDestination() }
    } message: { if case let .error(message) = model.destination { Text(message) } }
  }

  @ViewBuilder
  private func rowView(_ row: IncomingPlaceRow) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("\(row.entry.rank.map { "\($0). " } ?? "")\(row.entry.name)").font(.headline)
        Spacer()
        if case .skipped = row.match {
          Button("Undo") {
            model.undoSkip(rowID: row.id)
          }.buttonStyle(.bordered).controlSize(.small)
        } else {
          Button("Skip") { model.skip(rowID: row.id) }
            .buttonStyle(.bordered).controlSize(.small)
        }
      }
      if let details = row.entry.details { Text(details).font(.caption).foregroundStyle(.secondary) }
      if let address = row.entry.address { Text(address).font(.caption).foregroundStyle(.secondary) }
      if let duplicateRank = model.duplicateRank(rowID: row.id) {
        Text("Same place as #\(duplicateRank)").font(.caption.weight(.semibold)).foregroundStyle(.orange)
      }
      if let blurb = row.entry.blurb { Text(blurb).font(.caption).foregroundStyle(.secondary) }
      switch row.match {
      case let .matched(place, _):
        HStack {
          VStack(alignment: .leading) {
            Text(place.name).font(.subheadline.weight(.medium))
            if let address = place.address { Text(address).font(.caption).foregroundStyle(.secondary) }
            if row.wasMatchedByNameOnly {
              Text("By name only").font(.caption).foregroundStyle(.orange)
            }
          }
          Spacer()
          Button("Change") { model.search(rowID: row.id) }.font(.caption)
        }
        switch row.standing {
        case .some(.tried): Text("Been · already tried").font(.caption).foregroundStyle(.secondary)
        case .some(.notForUs): Text("Not for us").font(.caption).foregroundStyle(.secondary)
        case .some(.toTry), .none:
          Toggle("Been", isOn: Binding(get: { row.been }, set: { model.setBeen(rowID: row.id, $0) }))
        }
      case let .uncertain(candidates):
        Text("Choose a match").font(.caption.weight(.semibold)).foregroundStyle(.orange)
        ForEach(candidates, id: \.id) { candidate in
          Button(candidate.name + (candidate.address.map { " · \($0)" } ?? "")) {
            model.resolve(rowID: row.id, to: candidate)
          }.buttonStyle(.plain)
        }
        Button("Search Maps") { model.search(rowID: row.id) }
      case .notFound, .searchFailed:
        Text(row.match == .searchFailed ? "Search failed" : "No match found")
          .font(.caption).foregroundStyle(.orange)
        Button("Search Maps") { model.search(rowID: row.id) }
      case .skipped:
        Text("Skipped · will be offered on the next import").font(.caption).foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 5)
  }

  private func importList() {
    guard let household = households.first else { return }
    Task {
      do {
        let result = try await model.importButtonTapped(householdID: household.id)
        onImported(result.photos)
        dismiss()
      } catch { model.showError(error.localizedDescription) }
    }
  }
}
