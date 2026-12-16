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
    PlaceLabelSuggestionOperations.unlabeledPlaces(allPlaces, assignments: assignments, householdID: householdID).count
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
      Section {
        ForEach(facets) { facet in facetRow(facet) }
        .onMove { offsets, offset in Task { await model?.moveFacets(fromOffsets: offsets, toOffset: offset) } }
        .onDelete { offsets in
          guard let index = offsets.first, facets.indices.contains(index), facets[index].seedKey == nil else { return }
          model?.destination = .deleteFacet(facets[index].id)
        }
      } header: {
        Text("Facets")
      } footer: {
        Text("Facets appear in this order everywhere. Tap Edit to reorder.")
      }
      ForEach(vocabulary.facets) { facet in
        labelSection(facet)
      }
      Section {
        ForEach(vocabulary.looseLabels) { label in labelRow(label) }
        Button("Add loose label", systemImage: "plus") { begin(.createLabel(facetID: nil)) }
      } header: {
        Text("Loose")
      } footer: {
        Text("Labels outside any facet, such as takeout or date night.")
      }
    }
    .navigationTitle("Labels")
    .toolbar {
#if os(iOS)
      ToolbarItemGroup(placement: .primaryAction) {
        EditButton()
        Button("Add facet", systemImage: "plus") { begin(.createFacet) }
      }
#else
      ToolbarItem(placement: .primaryAction) { Button("Add facet", systemImage: "plus") { begin(.createFacet) } }
#endif
    }
    .task {
      if model == nil {
        model = LabelsSettingsModel(householdID: householdID)
      }
    }
    .modifier(LabelsSettingsPrompts(model: $model, nameDraft: $nameDraft,
      deleteMessage: deletePromptMessage, deleteTitle: deletePromptTitle, namePrompt: namePrompt,
      saveName: saveName, deleteCurrent: deleteCurrent))
  }

  @ViewBuilder
  private func labelRow(_ label: PlaceVocabulary.Label) -> some View {
    NavigationLink {
      LabelDetailView(householdID: householdID, labelID: label.id)
    } label: {
      HStack {
      Text(label.name)
      Spacer()
      Text(label.placeCount.formatted()).foregroundStyle(.secondary)
      }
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
    Button {
      begin(.renameFacet(facet.id), name: facet.name)
    } label: {
      HStack {
        Text(facet.name)
        if facet.seedKey != nil { Text("Default").font(.caption).foregroundStyle(.secondary) }
        Spacer()
      }
    }
    .buttonStyle(.plain)
    .deleteDisabled(facet.seedKey != nil)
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

  private var namePrompt: LabelsSettingsModel.NamePrompt? {
    let facetName: String?
    if case let .createLabel(facetID?) = model?.destination {
      facetName = facets.first(where: { $0.id == facetID })?.name
    } else {
      facetName = nil
    }
    guard let destination = model?.destination else { return nil }
    return LabelsSettingsModel.namePrompt(for: destination, facetName: facetName)
  }

  private var deletePromptTitle: String {
    switch model?.destination {
    case let .deleteLabel(id): return "Delete \(labelByID[id]?.name ?? "label")?"
    case let .deleteFacet(id): return "Delete facet \(facets.first(where: { $0.id == id })?.name ?? "facet")?"
    default: return "Delete this item?"
    }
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
      if case .nameTaken = model?.destination { return }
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
            if model.suggestions.contains(where: { if case .existing = $0.value { true } else { false } }) {
              Button("Accept all") { Task { await model.acceptExisting(authorID: UUID(uuidString: currentPersonID)) } }
            }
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
  let deleteTitle: String
  let namePrompt: LabelsSettingsModel.NamePrompt?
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
      .alert(namePrompt?.title ?? "Label", isPresented: isNamePromptPresented) {
        TextField("Name", text: $nameDraft)
        Button(namePrompt?.buttonTitle ?? "Save", action: saveName)
        Button("Cancel", role: .cancel) { model?.destination = nil }
      }
      .confirmationDialog(deleteTitle, isPresented: isDeletePromptPresented, titleVisibility: .visible) {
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

private struct LabelDetailView: View {
  let householdID: UUID
  let labelID: UUID
  @FetchAll private var facets: [PlaceFacet]
  @FetchAll private var labels: [PlaceLabel]
  @FetchAll private var assignments: [PlaceLabelAssignment]
  @FetchAll private var places: [Place]
  @State private var model: LabelsSettingsModel?
  @State private var nameDraft = ""
  @FocusState private var nameIsFocused: Bool
  @Environment(\.dismiss) private var dismiss

  init(householdID: UUID, labelID: UUID) {
    self.householdID = householdID
    self.labelID = labelID
  }

  private var label: PlaceLabel? {
    labels.first { $0.id == labelID && $0.householdID == householdID }
  }
  private var householdFacets: [PlaceFacet] {
    facets.filter { $0.householdID == householdID }.sorted { $0.position < $1.position }
  }
  private var vocabulary: PlaceVocabulary {
    PlaceVocabulary.make(householdID: householdID, facets: facets, labels: labels, assignments: assignments)
  }
  private var placeNames: [String] {
    let placeIDs = Set(assignments.filter { $0.labelID == labelID }.map(\.placeID))
    return places.filter { placeIDs.contains($0.id) }.map(\.name).sorted(by: NameOrder.areInIncreasingOrder)
  }
  private var deleteTitle: String { "Delete \(label?.name ?? "label")?" }
  private var deleteMessage: String { "Leaves \(placeNames.count) places." }
  private var selectedFacet: UUID? {
    get { label?.facetID }
    nonmutating set {
      guard label != nil else { return }
      Task { await model?.moveLabel(labelID, toFacet: newValue) }
    }
  }

  var body: some View {
    List {
      Section {
        LabeledContent("Name") {
          TextField("Name", text: $nameDraft)
            .multilineTextAlignment(.trailing)
            .focused($nameIsFocused)
            .onSubmit(saveName)
            .accessibilityIdentifier("label-detail-name")
        }
        Picker("Facet", selection: Binding(get: { selectedFacet }, set: { selectedFacet = $0 })) {
          ForEach(householdFacets) { facet in Text(facet.name).tag(Optional(facet.id)) }
          Text("Loose").tag(nil as UUID?)
        }
        .pickerStyle(.menu)
      }
      Section("Places (\(placeNames.count))") {
        if placeNames.isEmpty {
          Text("No places yet.").foregroundStyle(.secondary)
        } else {
          ForEach(placeNames, id: \.self) { name in Text(name) }
        }
      }
      Section {
        Menu("Merge into…") {
          ForEach(vocabulary.facets) { facet in
            let targets = facet.labels.filter { $0.id != labelID }
            if !targets.isEmpty {
              Section(facet.name) {
                ForEach(targets) { target in Button(target.name) { merge(into: target.id) } }
              }
            }
          }
          let loose = vocabulary.looseLabels.filter { $0.id != labelID }
          if !loose.isEmpty {
            Section("Loose") {
              ForEach(loose) { target in Button(target.name) { merge(into: target.id) } }
            }
          }
        }
        Button("Delete label", role: .destructive) { model?.destination = .deleteLabel(labelID) }
      }
    }
    .navigationTitle(label?.name ?? "Label")
    .task {
      if model == nil { model = LabelsSettingsModel(householdID: householdID) }
      nameDraft = label?.name ?? ""
    }
    .onChange(of: label?.name) { _, value in
      guard !nameIsFocused, let value else { return }
      nameDraft = value
    }
    .onChange(of: nameIsFocused) { _, isFocused in
      if !isFocused { saveName() }
    }
    .onChange(of: label?.id) { _, value in
      if value == nil { dismiss() }
    }
    .confirmationDialog(deleteTitle, isPresented: isDeletePromptPresented, titleVisibility: .visible) {
      Button("Delete", role: .destructive) { deleteLabel() }
      Button("Cancel", role: .cancel) { model?.destination = nil }
    } message: { Text(deleteMessage) }
    .alert("A label with that name exists", isPresented: isNameTakenPresented) {
      Button("Merge") {
        if case let .nameTaken(source, target) = model?.destination {
          Task { await model?.mergeLabel(source, into: target); dismiss() }
        }
        model?.destination = nil
      }
      Button("Cancel", role: .cancel) { model?.destination = nil; nameDraft = label?.name ?? "" }
    } message: { Text("Merge this label into the one that already has the name?") }
    .alert("Couldn’t save labels", isPresented: Binding(
      get: { model?.errorMessage != nil }, set: { if !$0 { model?.clearError() } }
    )) {
      Button("OK", role: .cancel) { model?.clearError() }
    } message: { Text(model?.errorMessage ?? "") }
  }

  private var isDeletePromptPresented: Binding<Bool> {
    Binding(get: { if case .deleteLabel = model?.destination { true } else { false } },
      set: { if !$0 { model?.destination = nil } })
  }
  private var isNameTakenPresented: Binding<Bool> {
    Binding(get: { if case .nameTaken = model?.destination { true } else { false } },
      set: { if !$0 { model?.destination = nil } })
  }

  private func saveName() {
    guard let label, let model else { return }
    let trimmedName = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedName.isEmpty else { nameDraft = label.name; return }
    guard trimmedName != label.name else { return }
    Task {
      model.destination = .renameLabel(labelID)
      await model.renameLabel(labelID, to: trimmedName)
      if case .nameTaken = model.destination { return }
      model.destination = nil
      nameDraft = trimmedName
    }
  }

  private func merge(into targetID: UUID) {
    Task { await model?.mergeLabel(labelID, into: targetID); dismiss() }
  }

  private func deleteLabel() {
    Task { await model?.deleteLabel(labelID); dismiss() }
  }
}
