import BrightLightsPlaces
import BrightLightsSchema
import MapPlacesKit
import Sharing
import SQLiteData
import SwiftUI

struct ListImportReviewView: View {
  @Environment(\.dismiss) private var dismiss
  @FetchAll(PlaceList.order(by: \.createdAt)) private var lists: [PlaceList]
  @FetchAll(PlaceListEntry.order(by: \.rank)) private var entries: [PlaceListEntry]
  @FetchAll private var places: [Place]
  @FetchAll(Household.order(by: \.createdAt)) private var households: [Household]
  @FetchAll private var facets: [PlaceFacet]
  @FetchAll private var labels: [PlaceLabel]
  @FetchAll private var assignments: [PlaceLabelAssignment]
  @Shared(.currentPersonID) private var currentPersonID = ""
  @State private var model: ListImportModel
  let onImported: (PlaceListImportResult, Bool) -> Void

  init(payload: ListImportPayload, onImported: @escaping (PlaceListImportResult, Bool) -> Void = { _, _ in }) {
    self.onImported = onImported
    _model = State(initialValue: ListImportModel(
      extraction: payload.extraction, matching: payload.matching, pageURL: payload.pageURL
    ))
  }

  var body: some View {
    @Bindable var model = model
    let householdID = households.first?.id
    let vocabulary = householdID.map { PlaceVocabulary.make(householdID: $0, facets: facets, labels: labels, assignments: assignments) } ?? .empty
    let previewPlaces = householdID.map { model.placesForLabelPreview(householdID: $0) } ?? []
    let previewMapNames = previewPlaces.reduce(into: [String: String]()) { result, place in
      if let name = model.neighborhoodName(at: place.latitude, longitude: place.longitude) {
        result["\(place.latitude)|\(place.longitude)"] = name
      }
    }
    let preview = PlaceListLabeling.preview(places: previewPlaces, assignments: assignments,
      vocabulary: vocabulary, addNeighborhoods: model.addNeighborhoods, labelIDs: Array(model.labelIDs),
      neighborhoodName: { previewMapNames["\($0)|\($1)"] })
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
      Section("Labels") {
        Toggle("Add neighborhoods", isOn: Binding(get: { model.addNeighborhoods }, set: { model.setAddNeighborhoods($0) }))
        Text(summaryText(preview.summary)).font(.caption).foregroundStyle(.secondary)
        Button {
          if let householdID { model.chooseLabels(householdID: householdID) }
        } label: {
          LabeledContent("Labels for every place", value: chosenLabelNames(vocabulary).isEmpty ? "None" : chosenLabelNames(vocabulary))
        }
      }
      Section(model.updatingList == nil ? "Review entries" : "New entries · \(model.rowsForReview.count)") {
        Text(model.ratingsFromText ? "Read from the page's structured data, ratings from its text" :
          (model.rung == .itemList ? "Read from the page's structured data" : "Read from the page's text"))
          .font(.caption).foregroundStyle(.secondary)
        ForEach(model.extractionWarnings, id: \.self) { warning in
          Label(warning, systemImage: "exclamationmark.triangle.fill")
            .font(.caption).foregroundStyle(.orange)
        }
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
        } else if case let .chooseLabels(householdID) = destination {
          LabelPickerView(householdID: householdID, chosenIDs: model.labelIDs) { model.setLabelIDs($0) }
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
      Text("Rating: \(row.entry.rating ?? "—")").font(.caption).foregroundStyle(.secondary)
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
            if let neighborhood = neighborhoodText(for: row) { Text(neighborhood).font(.caption).foregroundStyle(.secondary) }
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
        let result = try await model.importButtonTapped(householdID: household.id,
          authorID: UUID(uuidString: currentPersonID))
        onImported(result, model.updatingList != nil)
        dismiss()
      } catch { model.showError(error.localizedDescription) }
    }
  }

  private func chosenLabelNames(_ vocabulary: PlaceVocabulary) -> String {
    (vocabulary.facets.flatMap(\.labels) + vocabulary.looseLabels)
      .filter { model.labelIDs.contains($0.id) }.map(\.name).sorted().joined(separator: ", ")
  }

  private func summaryText(_ summary: PlaceListLabeling.Summary) -> String {
    let neighborhoods = summary.neighborhoods.map { "\($0.isNew ? "New: " : "")\($0.name) \($0.count)" }
    let labels = summary.chosenLabels.map { "\($0.name) \($0.count)" }
    let already = summary.alreadyHadNeighborhood > 0 ? ["\(summary.alreadyHadNeighborhood) already have one"] : []
    let none = summary.noMapName > 0 ? ["\(summary.noMapName) none"] : []
    let parts = neighborhoods + labels + already + none
    return parts.isEmpty ? "No labels will be added." : parts.joined(separator: " · ")
  }

  private func neighborhoodText(for row: IncomingPlaceRow) -> String? {
    if let savedID = row.savedPlaceID, places.contains(where: { $0.id == savedID }) {
      let assignedIDs = assignments.filter { $0.placeID == savedID }.map(\.labelID)
      if let label = labels.first(where: { label in
        assignedIDs.contains(label.id) && facets.first(where: { $0.id == label.facetID })?.seedKey == .neighborhood
      }) { return label.name }
    }
    guard let name = model.neighborhoodName(for: row.id) else { return nil }
    let facetID = facets.first(where: { $0.seedKey == .neighborhood })?.id
    return labels.contains { $0.facetID == facetID && PlaceLabel.normalized($0.name) == PlaceLabel.normalized(name) }
      ? name : "New: \(name)"
  }
}
