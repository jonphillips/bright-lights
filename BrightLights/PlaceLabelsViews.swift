import BrightLightsPlaces
import BrightLightsSchema
import SQLiteData
import Sharing
import SwiftUI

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
  let placeID: UUID
  let householdID: UUID
  let scopeFacetID: UUID?
  @FetchAll private var facets: [PlaceFacet]
  @FetchAll private var labels: [PlaceLabel]
  @FetchAll private var assignments: [PlaceLabelAssignment]
  @Environment(\.dismiss) private var dismiss
  @Shared(.currentPersonID) private var currentPersonID = ""
  @State private var model: LabelPickerModel
  @State private var showingCreateOptions = false

  init(placeID: UUID, householdID: UUID, scopeFacetID: UUID? = nil) {
    self.placeID = placeID; self.householdID = householdID; self.scopeFacetID = scopeFacetID
    _model = State(initialValue: LabelPickerModel(placeID: placeID, householdID: householdID))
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
    Set(placeLabelIDs.compactMap { vocabulary.survivorIDs[$0] })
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
    .searchable(text: $model.searchText, prompt: "Find a label")
    .navigationTitle("Labels")
    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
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
