import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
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
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var dateNow
  @Dependency(\.uuid) private var uuid
  @Shared(.currentPersonID) private var currentPersonID = ""
  @State private var searchText = ""
  @State private var showingCreateOptions = false
  @State private var errorMessage: String?

  init(placeID: UUID, householdID: UUID, scopeFacetID: UUID? = nil) {
    self.placeID = placeID; self.householdID = householdID; self.scopeFacetID = scopeFacetID
  }

  private var vocabulary: PlaceVocabulary {
    PlaceVocabulary.make(householdID: householdID, facets: facets, labels: labels, assignments: assignments)
  }
  private var placeLabelIDs: Set<UUID> { Set(assignments.filter { $0.placeID == placeID }.map(\.labelID)) }
  private var neighborhoodFacetID: UUID? { facets.first(where: { $0.seedKey == .neighborhood })?.id }
  private var visibleFacets: [PlaceVocabulary.Facet] {
    vocabulary.facets.filter { scopeFacetID == nil || $0.id == scopeFacetID }
  }
  private var normalizedSearch: String { PlaceLabel.normalized(searchText) }
  private var exactMatchExists: Bool {
    vocabulary.facets.flatMap(\.labels).contains { PlaceLabel.normalized($0.name) == normalizedSearch }
      || vocabulary.looseLabels.contains { PlaceLabel.normalized($0.name) == normalizedSearch }
  }
  private var assignedIDs: Set<UUID> {
    Set(placeLabelIDs.compactMap { vocabulary.survivorIDs[$0] })
  }

  var body: some View {
    List {
      ForEach(visibleFacets) { facet in
        Section(facet.name) {
          ForEach(facet.labels.filter(matchesSearch)) { label in
            labelRow(label, facetID: facet.id)
          }
        }
      }
      if scopeFacetID == nil, !vocabulary.looseLabels.isEmpty {
        Section("Loose") {
          ForEach(vocabulary.looseLabels.filter(matchesSearch)) { label in labelRow(label, facetID: nil) }
        }
      }
      if !normalizedSearch.isEmpty, !exactMatchExists {
        Section {
          Button("Create \(searchText.trimmingCharacters(in: .whitespacesAndNewlines))…") {
            showingCreateOptions = true
          }
        }
      }
    }
    .searchable(text: $searchText, prompt: "Find a label")
    .navigationTitle("Labels")
    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    .confirmationDialog("Where should this label go?", isPresented: $showingCreateOptions, titleVisibility: .visible) {
      ForEach(visibleFacets) { facet in
        Button(facet.name) { create(facetID: facet.id) }
      }
      if scopeFacetID == nil { Button("Loose") { create(facetID: nil) } }
      Button("Cancel", role: .cancel) {}
    }
    .alert("Couldn't save label", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
  }

  @ViewBuilder
  private func labelRow(_ label: PlaceVocabulary.Label, facetID: UUID?) -> some View {
    Button {
      Task {
        await makeModel().toggle(label.id, facetID: facetID, neighborhoodFacetID: neighborhoodFacetID,
          isAssigned: assignedIDs.contains(label.id))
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

  private func matchesSearch(_ label: PlaceVocabulary.Label) -> Bool {
    normalizedSearch.isEmpty || PlaceLabel.normalized(label.name).contains(normalizedSearch)
  }

  private func makeModel() -> LabelPickerModel {
    let now = dateNow
    let makeID = uuid
    return LabelPickerModel(database: database, placeID: placeID, householdID: householdID,
      authorID: UUID(uuidString: currentPersonID), now: { now }, makeID: { makeID() })
  }

  private func create(facetID: UUID?) {
    Task {
      let model = makeModel()
      if await model.create(name: searchText, facetID: facetID) == nil { errorMessage = model.errorMessage }
    }
  }
}
