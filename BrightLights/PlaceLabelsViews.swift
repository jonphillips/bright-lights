import BrightLightsPlaces
import BrightLightsSchema
import SQLiteData
import Sharing
import SwiftUI

struct PlaceLabelFilterSheetContent: View {
  let householdID: UUID?
  let facets: [PlaceFacet]
  let labels: [PlaceLabel]
  @Binding var selectedIDs: Set<UUID>
  @FetchAll private var assignments: [PlaceLabelAssignment]

  private var vocabulary: PlaceVocabulary {
    guard let householdID else { return .empty }
    return PlaceVocabulary.make(householdID: householdID, facets: facets, labels: labels, assignments: assignments)
  }

  var body: some View {
    PlaceLabelFilterSheet(vocabulary: vocabulary, selectedIDs: $selectedIDs)
  }
}

struct PlaceLabelAssignmentObserver: View {
  /// Reports the pick it loaded for with its rows, on the first load and on every change, even when the rows
  /// are empty or equal to the last pick's. The caller gives the view the pick as its `.id`, so a new pick always loads afresh.
  let pick: Set<UUID>
  let onChange: (Set<UUID>, [PlaceLabelAssignment]) -> Void
  @FetchAll(PlaceLabelAssignment.none) private var assignments: [PlaceLabelAssignment]

  init(pick: Set<UUID>, labelIDs: Set<UUID>, onChange: @escaping (Set<UUID>, [PlaceLabelAssignment]) -> Void) {
    self.pick = pick
    self.onChange = onChange
    _assignments = FetchAll(PlaceLabelAssignment.where { $0.labelID.in(labelIDs) })
  }

  var body: some View {
    Color.clear
      .onChange(of: assignments, initial: true) { _, assignments in onChange(pick, assignments) }
  }
}

struct PlaceLabelFilterSheet: View {
  let vocabulary: PlaceVocabulary
  @Binding var selectedIDs: Set<UUID>
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    Form {
      ForEach(vocabulary.facets) { facet in
        Section(facet.name) {
          ForEach(facet.labels) { label in
            Toggle("\(label.name) · \(label.placeCount)", isOn: selection(label.id))
          }
        }
      }
      if !vocabulary.looseLabels.isEmpty {
        Section("Loose") {
          ForEach(vocabulary.looseLabels) { label in
            Toggle("\(label.name) · \(label.placeCount)", isOn: selection(label.id))
          }
        }
      }
      Section {
        Button("Clear") { selectedIDs = [] }
          .accessibilityIdentifier("label-filter-clear")
      }
    }
    .navigationTitle("Labels")
    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
  }

  private func selection(_ id: UUID) -> Binding<Bool> {
    Binding(get: { selectedIDs.contains(id) }, set: { selected in
      if selected { selectedIDs.insert(id) } else { selectedIDs.remove(id) }
    })
  }
}

struct LabelPickerView: View {
  let placeID: UUID?
  let householdID: UUID
  let scopeFacetID: UUID?
  let onChoose: ((Set<UUID>) -> Void)?
  @FetchAll private var facets: [PlaceFacet]
  @FetchAll private var labels: [PlaceLabel]
  @FetchAll private var assignments: [PlaceLabelAssignment]
  @Environment(\.dismiss) private var dismiss
  @Shared(.currentPersonID) private var currentPersonID = ""
  @State private var model: LabelPickerModel
  @State private var showingCreateOptions = false

  init(placeID: UUID, householdID: UUID, scopeFacetID: UUID? = nil) {
    self.placeID = placeID; self.householdID = householdID; self.scopeFacetID = scopeFacetID; self.onChoose = nil
    _model = State(initialValue: LabelPickerModel(placeID: placeID, householdID: householdID))
  }

  init(householdID: UUID, chosenIDs: Set<UUID>, onChoose: @escaping (Set<UUID>) -> Void) {
    self.placeID = nil; self.householdID = householdID; self.scopeFacetID = nil; self.onChoose = onChoose
    _model = State(initialValue: LabelPickerModel(householdID: householdID, chosenIDs: chosenIDs))
  }

  private var vocabulary: PlaceVocabulary {
    PlaceVocabulary.make(householdID: householdID, facets: facets, labels: labels, assignments: assignments)
  }
  private var placeLabelIDs: Set<UUID> { Set(assignments.filter { $0.placeID == placeID }.map(\.labelID)) }
  private var visibleFacets: [PlaceVocabulary.Facet] {
    vocabulary.facets.filter { scopeFacetID == nil || $0.id == scopeFacetID }
  }
  private var normalizedSearch: String { model.normalizedSearch }
  private var canCreate: Bool { model.shouldOfferCreate(in: vocabulary, scopeFacetID: scopeFacetID) }
  private var assignedIDs: Set<UUID> {
    if placeID == nil { return model.chosenIDs }
    return Set(placeLabelIDs.compactMap { vocabulary.survivorIDs[$0] })
  }

  var body: some View {
    List {
      ForEach(visibleFacets) { facet in
        Section(facet.name) {
          ForEach(model.labels(in: vocabulary, facetID: facet.id)) { label in
            labelRow(label, facetID: facet.id)
          }
        }
      }
      if scopeFacetID == nil, !vocabulary.looseLabels.isEmpty {
        Section("Loose") {
          ForEach(model.labels(in: vocabulary, facetID: nil)) { label in labelRow(label, facetID: nil) }
        }
      }
      if canCreate {
        Section {
          Button("Create \(model.searchText.trimmingCharacters(in: .whitespacesAndNewlines))…") {
            showingCreateOptions = true
          }
        }
      }
    }
    .accessibilityIdentifier("label-picker")
    .searchable(text: $model.searchText, prompt: "Find a label")
    .navigationTitle("Labels")
    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { onChoose?(model.chosenIDs); dismiss() } } }
    .confirmationDialog("Where should this label go?", isPresented: $showingCreateOptions, titleVisibility: .visible) {
      ForEach(visibleFacets) { facet in
        Button(facet.name) { create(facetID: facet.id) }
      }
      if scopeFacetID == nil { Button("Loose") { create(facetID: nil) } }
      Button("Cancel", role: .cancel) {}
    }
    .alert("Couldn't save label", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.clearError() } })) {
      Button("OK", role: .cancel) { model.clearError() }
    } message: { Text(model.errorMessage ?? "") }
  }

  @ViewBuilder
  private func labelRow(_ label: PlaceVocabulary.Label, facetID: UUID?) -> some View {
    Button {
      Task {
        await model.toggle(label.id, facetID: facetID, vocabulary: vocabulary,
          authorID: UUID(uuidString: currentPersonID), isAssigned: assignedIDs.contains(label.id))
      }
    } label: {
      HStack {
        Text(label.name)
        Spacer()
        if assignedIDs.contains(label.id) { Image(systemName: "checkmark") }
      }
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
  }

  private func create(facetID: UUID?) {
    Task {
      _ = await model.create(name: model.searchText, facetID: facetID,
        vocabulary: vocabulary, authorID: UUID(uuidString: currentPersonID))
    }
  }
}

struct ListLabelingSheet: View {
  let list: PlaceList
  let authorID: UUID?
  @Environment(\.dismiss) private var dismiss
  @FetchAll private var entries: [PlaceListEntry]
  @FetchAll private var places: [Place]
  @FetchAll private var facets: [PlaceFacet]
  @FetchAll private var labels: [PlaceLabel]
  @FetchAll private var assignments: [PlaceLabelAssignment]
  @State private var addNeighborhoods = true
  @State private var labelIDs: Set<UUID> = []
  @State private var showingPicker = false
  @State private var summary: PlaceListLabeling.Summary?
  @State private var errorMessage: String?
  @State private var model = ListsModel()

  private var listPlaces: [Place] {
    let ids = Set(entries.filter { $0.listID == list.id && $0.leftOn == nil }.map(\.placeID))
    return places.filter { ids.contains($0.id) }
  }
  private var vocabulary: PlaceVocabulary {
    PlaceVocabulary.make(householdID: list.householdID, facets: facets, labels: labels, assignments: assignments)
  }
  private var preview: PlaceListLabeling.Preview {
    PlaceListLabeling.preview(places: listPlaces, assignments: assignments, vocabulary: vocabulary,
      addNeighborhoods: addNeighborhoods, labelIDs: Array(labelIDs), neighborhoodName: NYCNeighborhoods.name(at:longitude:))
  }

  var body: some View {
    Form {
      if let summary {
        Section("Applied") {
          Text(summaryText(summary, applied: true))
          Button("Done") { dismiss() }.frame(maxWidth: .infinity, alignment: .trailing)
        }
      } else {
        Section("Labels") {
          Toggle("Add neighborhoods", isOn: $addNeighborhoods)
          Text(summaryText(preview.summary)).font(.caption).foregroundStyle(.secondary)
          Button {
            showingPicker = true
          } label: {
            LabeledContent("Labels for every place", value: selectedNames.isEmpty ? "None" : selectedNames)
          }
        }
        Section {
          Button("Apply") { apply() }
            .disabled(listPlaces.isEmpty)
        }
      }
    }
    .navigationTitle("Label places")
    .toolbar { if summary == nil { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } } }
    .sheet(isPresented: $showingPicker) {
      NavigationStack {
        LabelPickerView(householdID: list.householdID, chosenIDs: labelIDs) { labelIDs = $0 }
      }
    }
    .alert("Couldn't label places", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
  }

  private var selectedNames: String {
    (vocabulary.facets.flatMap(\.labels) + vocabulary.looseLabels)
      .filter { labelIDs.contains($0.id) }.map(\.name).sorted().joined(separator: ", ")
  }

  private func summaryText(_ summary: PlaceListLabeling.Summary, applied: Bool = false) -> String {
    let neighborhoods = summary.neighborhoods.map { "\($0.isNew ? "New: " : "")\($0.name) \($0.count)" }
    let labels = summary.chosenLabels.map { "\($0.name) \($0.count)" }
    let already = summary.alreadyHadNeighborhood > 0 ? ["\(summary.alreadyHadNeighborhood) already have one"] : []
    let none = summary.noMapName > 0 ? ["\(summary.noMapName) none"] : []
    let parts = neighborhoods + labels + already + none
    return parts.isEmpty ? (applied ? "No labels were added." : "No labels will be added.") : parts.joined(separator: " · ")
  }

  private func apply() {
    let labeling = PlaceListLabeling(addNeighborhoods: addNeighborhoods, labelIDs: Array(labelIDs))
    Task {
      do {
        summary = try await model.applyBulkLabels(listID: list.id, householdID: list.householdID,
          labeling: labeling, neighborhoodName: NYCNeighborhoods.name(at:longitude:), authorID: authorID)
      } catch { errorMessage = error.localizedDescription }
    }
  }
}
