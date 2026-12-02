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
  @State private var searchRow: IncomingPlaceRow?
  @State private var skippedMatches: [UUID: IncomingPlaceMatch] = [:]
  @State private var errorMessage: String?

  init(payload: ListImportPayload, pageURL: String) {
    _model = State(initialValue: ListImportModel(
      extraction: payload.extraction, matching: payload.matching, pageURL: pageURL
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
      if model.updatingList != nil, !model.leftEntries.isEmpty {
        Section("Left the list") {
          ForEach(model.leftEntries) { entry in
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
    .sheet(item: $searchRow) { row in
      NavigationStack {
        IncomingPlaceMapSearchView(initialQuery: row.entry.name) { place in
          model.resolve(rowID: row.id, to: place)
          searchRow = nil
        }
      }
    }
    .alert("Couldn't import list", isPresented: Binding(
      get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
    )) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
  }

  @ViewBuilder
  private func rowView(_ row: IncomingPlaceRow) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("\(row.entry.rank.map { "\($0). " } ?? "")\(row.entry.name)").font(.headline)
        Spacer()
        if model.needsReview(rowID: row.id) {
          Button("Skip") { skippedMatches[row.id] = row.match; model.skip(rowID: row.id) }
            .buttonStyle(.bordered).controlSize(.small)
        } else if case .skipped = row.match {
          Button("Undo") {
            model.undoSkip(rowID: row.id, previous: skippedMatches.removeValue(forKey: row.id) ?? .notFound)
          }.buttonStyle(.bordered).controlSize(.small)
        }
      }
      if let details = row.entry.details { Text(details).font(.caption).foregroundStyle(.secondary) }
      if let address = row.entry.address { Text(address).font(.caption).foregroundStyle(.secondary) }
      if let duplicateRank = model.duplicateRank(rowID: row.id) {
        Text("Same place as #\(duplicateRank)").font(.caption.weight(.semibold)).foregroundStyle(.orange)
      }
      if let blurb = row.entry.blurb { Text(blurb).font(.caption).foregroundStyle(.secondary) }
      switch row.match {
      case let .matched(place, foundBy):
        HStack {
          VStack(alignment: .leading) {
            Text(place.name).font(.subheadline.weight(.medium))
            if let address = place.address { Text(address).font(.caption).foregroundStyle(.secondary) }
            if foundBy == .name, row.entry.address != nil {
              Text("By name only").font(.caption).foregroundStyle(.orange)
            }
          }
          Spacer()
          Button("Change") { searchRow = row }.font(.caption)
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
        Button("Search Maps") { searchRow = row }
      case .notFound, .searchFailed:
        Text(row.match == .searchFailed ? "Search failed" : "No match found")
          .font(.caption).foregroundStyle(.orange)
        Button("Search Maps") { searchRow = row }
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
        _ = try await model.importButtonTapped(householdID: household.id)
        dismiss()
      } catch { errorMessage = error.localizedDescription }
    }
  }
}

private struct IncomingPlaceMapSearchView: View {
  @Environment(\.dismiss) private var dismiss
  @State private var model = MapPlaceSearchModel(regions: [PlaceSearchRegions.newYork], biased: true)
  @State private var isResolving = false
  let initialQuery: String
  let onSelect: (MapPlace) -> Void

  var body: some View {
    @Bindable var model = model
    List {
      if isResolving { ProgressView("Opening in Maps…") }
      ForEach(model.results) { result in
        Button {
          Task {
            isResolving = true
            if let place = await model.resolve(result) { model.resultTapped(); onSelect(place) }
            isResolving = false
          }
        } label: {
          VStack(alignment: .leading) {
            Text(result.title).font(.headline)
            if !result.subtitle.isEmpty { Text(result.subtitle).font(.caption).foregroundStyle(.secondary) }
          }
        }.buttonStyle(.plain)
      }
    }
    .searchable(text: $model.query, prompt: "Search Apple Maps")
    .navigationTitle("Search Maps")
    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    .onAppear { model.query = initialQuery }
  }
}
