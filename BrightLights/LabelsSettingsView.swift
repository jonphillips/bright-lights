import BrightLightsPlaces
import BrightLightsSchema
import Sharing
import SQLiteData
import SwiftUI

struct LabelsSettingsView: View {
  let householdID: UUID
  @FetchAll private var allFacets: [PlaceFacet]
  @FetchAll private var allLabels: [PlaceLabel]
  @FetchAll private var assignments: [PlaceLabelAssignment]
  @FetchAll private var allPlaces: [Place]
  @State private var model: LabelsSettingsModel?
  @State private var nameDraft = ""

  private var facets: [PlaceFacet] {
    allFacets.filter { $0.householdID == householdID }.sorted { $0.position < $1.position }
  }
  private var vocabulary: PlaceVocabulary {
    PlaceVocabulary.make(householdID: householdID, facets: allFacets, labels: allLabels, assignments: assignments)
  }
  private var labelByID: [UUID: PlaceLabel] { Dictionary(uniqueKeysWithValues: allLabels.map { ($0.id, $0) }) }
  private var unlabeledCount: Int {
    let assigned = Set(assignments.compactMap { assignment in
      allLabels.first(where: { $0.id == assignment.labelID })?.householdID == householdID ? assignment.placeID : nil
    })
    return allPlaces.filter { $0.householdID == householdID && $0.standing != .notForUs && !assigned.contains($0.id) }.count
  }
  private var deletePromptMessage: String {
    if case .deleteFacet = model?.destination { return "Its labels become loose." }
    if case let .deleteLabel(id) = model?.destination {
      let placeIDs = Set(assignments.filter { $0.labelID == id }.map(\.placeID))
      return "Leaves \(placeIDs.count) places."
    }
    return ""
  }
  var body: some View {
    List {
      Section {
        Text("\(unlabeledCount) places have no labels")
          .foregroundStyle(.secondary)
        NavigationLink("Suggest labels for places with none") {
          LabelingPassView(householdID: householdID)
        }
      }
      Section("Facets") {
        ForEach(facets) { facet in facetRow(facet) }
        .onMove { offsets, offset in Task { await model?.moveFacets(fromOffsets: offsets, toOffset: offset) } }
      }
      ForEach(vocabulary.facets) { facet in
        labelSection(facet)
      }
      if !vocabulary.looseLabels.isEmpty {
        Section("Loose") { ForEach(vocabulary.looseLabels) { label in labelRow(label) } }
      }
    }
    .navigationTitle("Labels")
    .toolbar {
      ToolbarItem(placement: .primaryAction) { Button("Add facet", systemImage: "plus") { begin(.createFacet) } }
#if os(iOS)
      ToolbarItem(placement: .secondaryAction) { EditButton() }
#endif
    }
    .task {
      if model == nil {
        model = LabelsSettingsModel(householdID: householdID)
      }
    }
    .modifier(LabelsSettingsPrompts(model: $model, nameDraft: $nameDraft,
      deleteMessage: deletePromptMessage, saveName: saveName, deleteCurrent: deleteCurrent))
  }

  @ViewBuilder
  private func labelRow(_ label: PlaceVocabulary.Label) -> some View {
    HStack {
      Text(label.name)
      Spacer()
      Text(label.placeCount.formatted()).foregroundStyle(.secondary)
    }
    .contextMenu {
      Button("Rename") { begin(.renameLabel(label.id), name: label.name) }
      Menu("Merge into…") {
        ForEach(allLabels.filter { $0.householdID == householdID && $0.id != label.id }) { target in
          Button(target.name) { Task { await model?.mergeLabel(label.id, into: target.id) } }
        }
      }
      Menu("Move to…") {
        ForEach(facets.filter { $0.id != labelByID[label.id]?.facetID }) { facet in
          Button(facet.name) { Task { await model?.moveLabel(label.id, toFacet: facet.id) } }
        }
        if labelByID[label.id]?.facetID != nil { Button("Loose") { Task { await model?.moveLabel(label.id, toFacet: nil) } } }
      }
      Button("Delete", role: .destructive) { model?.destination = .deleteLabel(label.id) }
    }
    .swipeActions {
      Button("Delete", systemImage: "trash", role: .destructive) { model?.destination = .deleteLabel(label.id) }
    }
  }

  private func labelSection(_ facet: PlaceVocabulary.Facet) -> some View {
    Section {
      ForEach(facet.labels) { label in labelRow(label) }
      Button("Add label", systemImage: "plus") { begin(.createLabel(facetID: facet.id)) }
    } header: {
      Text(facet.name)
    }
  }

  private func facetRow(_ facet: PlaceFacet) -> some View {
    HStack {
      Text(facet.name)
      if facet.seedKey != nil { Text("Default").font(.caption).foregroundStyle(.secondary) }
      Spacer()
      Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
    }
    .contextMenu {
      Button("Rename") { begin(.renameFacet(facet.id), name: facet.name) }
#if os(macOS)
      if let index = facets.firstIndex(where: { $0.id == facet.id }) {
        Button("Move Up") { moveFacet(from: index, to: max(0, index - 1)) }.disabled(index == 0)
        Button("Move Down") { moveFacet(from: index, to: index + 2) }.disabled(index == facets.count - 1)
      }
#endif
      if facet.seedKey == nil {
        Button("Delete", role: .destructive) { model?.destination = .deleteFacet(facet.id) }
      }
    }
  }

  private func moveFacet(from index: Int, to offset: Int) {
    Task { await model?.moveFacets(fromOffsets: IndexSet(integer: index), toOffset: offset) }
  }

  private func begin(_ destination: LabelsSettingsModel.Destination, name: String = "") {
    nameDraft = name
    model?.destination = destination
  }

  private func saveName() {
    guard let destination = model?.destination else { return }
    Task {
      switch destination {
      case .createFacet: await model?.createFacet(nameDraft)
      case let .renameFacet(id): await model?.renameFacet(id, to: nameDraft)
      case let .createLabel(facetID): await model?.createLabel(nameDraft, facetID: facetID)
      case let .renameLabel(id): await model?.renameLabel(id, to: nameDraft)
      default: break
      }
      model?.destination = nil
    }
  }

  private func deleteCurrent() {
    guard let destination = model?.destination else { return }
    Task {
      switch destination {
      case let .deleteFacet(id): await model?.deleteFacet(id)
      case let .deleteLabel(id): await model?.deleteLabel(id)
      default: break
      }
      model?.destination = nil
    }
  }
}

private struct LabelingPassView: View {
  let householdID: UUID
  @State private var model: LabelingPassModel
  @FetchAll(PlaceImageCoverProjection.query) private var imageRows: [PlaceImageCoverRow]
  @Shared(.currentPersonID) private var currentPersonID = ""

  init(householdID: UUID) {
    self.householdID = householdID
    _model = State(initialValue: LabelingPassModel(householdID: householdID))
  }

  private var covers: [UUID: PlaceImageCover] { PlaceImageCoverProjection.make(imageRows) }
  var body: some View {
    Group {
      if model.isFinished {
        ContentUnavailableView("All caught up", systemImage: "tag", description: Text("Every place has labels."))
      } else if let place = model.place {
        List {
          Section {
            HStack(spacing: 12) {
              PlaceImageThumbnail(cover: covers[place.id], symbol: "mappin.and.ellipse")
              VStack(alignment: .leading) {
                Text(place.name).font(.headline)
                Text(place.kind.rawValue.capitalized).font(.subheadline).foregroundStyle(.secondary)
                if let address = place.address, !address.isEmpty { Text(address).font(.caption).foregroundStyle(.secondary) }
              }
            }
          }
          Section("Suggested labels") {
            if model.isLoading { Text("Suggesting labels…").font(.caption).foregroundStyle(.secondary) }
            ForEach(model.suggestions) { suggestion in
              suggestionButtons(suggestion)
            }
            if model.suggestions.isEmpty && !model.isLoading { Text("No suggestions for this place.").foregroundStyle(.secondary) }
          }
          Section {
            Button("Accept all") { Task { await model.acceptExisting(authorID: UUID(uuidString: currentPersonID)) } }
            Button("Next") { Task { await model.next() } }
          }
        }
      } else {
        ProgressView()
      }
    }
    .navigationTitle("Labeling pass")
    .task { await model.start() }
    .alert("Couldn't prepare the labeling pass", isPresented: Binding(
      get: { model.errorMessage != nil }, set: { if !$0 { model.clearError() } }
    )) {
      Button("OK", role: .cancel) { model.clearError() }
    } message: { Text(model.errorMessage ?? "") }
  }

  private func title(for suggestion: LabelSuggestion) -> String {
    switch suggestion.value {
    case let .existing(id):
      return model.vocabulary.facets.flatMap(\.labels).first(where: { $0.id == id })?.name
        ?? model.vocabulary.looseLabels.first(where: { $0.id == id })?.name ?? "Label"
    case let .new(name, _): return "New: \(name)"
    }
  }

  @ViewBuilder
  private func suggestionButtons(_ suggestion: LabelSuggestion) -> some View {
    Button(title(for: suggestion)) { Task { await model.accept(suggestion, authorID: UUID(uuidString: currentPersonID)) } }
    if case let .new(_, closest?) = suggestion.value, let name = labelName(closest) {
      Button("\(name)?") {
        let accepted = LabelSuggestion(facetID: suggestion.facetID, value: .existing(closest), source: suggestion.source)
        Task { await model.accept(accepted, authorID: UUID(uuidString: currentPersonID)) }
      }
    }
  }

  private func labelName(_ id: UUID) -> String? {
    model.vocabulary.facets.flatMap(\.labels).first(where: { $0.id == id })?.name
      ?? model.vocabulary.looseLabels.first(where: { $0.id == id })?.name
  }
}

private struct LabelsSettingsPrompts: ViewModifier {
  @Binding var model: LabelsSettingsModel?
  @Binding var nameDraft: String
  let deleteMessage: String
  let saveName: () -> Void
  let deleteCurrent: () -> Void

  private var isNamePromptPresented: Binding<Bool> {
    Binding(get: {
      switch model?.destination {
      case .createFacet, .renameFacet, .createLabel, .renameLabel: true
      default: false
      }
    }, set: { if !$0 { model?.destination = nil } })
  }
  private var isDeletePromptPresented: Binding<Bool> {
    Binding(get: {
      switch model?.destination {
      case .deleteFacet, .deleteLabel: true
      default: false
      }
    }, set: { if !$0 { model?.destination = nil } })
  }
  private var isNameTakenPresented: Binding<Bool> {
    Binding(get: {
      if case .nameTaken = model?.destination { return true }
      return false
    }, set: { if !$0 { model?.destination = nil } })
  }

  func body(content: Content) -> some View {
    content
      .alert("Label", isPresented: isNamePromptPresented) {
        TextField("Name", text: $nameDraft)
        Button("Save", action: saveName)
        Button("Cancel", role: .cancel) { model?.destination = nil }
      }
      .confirmationDialog("Delete this item?", isPresented: isDeletePromptPresented, titleVisibility: .visible) {
        Button("Delete", role: .destructive, action: deleteCurrent)
        Button("Cancel", role: .cancel) { model?.destination = nil }
      } message: { Text(deleteMessage) }
      .alert("A label with that name exists", isPresented: isNameTakenPresented) {
        Button("Merge") {
          if case let .nameTaken(source, target) = model?.destination {
            Task { await model?.mergeLabel(source, into: target) }
          }
          model?.destination = nil
        }
        Button("Cancel", role: .cancel) { model?.destination = nil }
      } message: { Text("Merge this label into the one that already has the name?") }
      .alert("Couldn’t save labels", isPresented: Binding(
        get: { model?.errorMessage != nil }, set: { if !$0 { model?.clearError() } }
      )) {
        Button("OK", role: .cancel) { model?.clearError() }
      } message: { Text(model?.errorMessage ?? "") }
  }
}
