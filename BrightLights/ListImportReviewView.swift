import BrightLightsPlaces
import BrightLightsSchema
import ChatAccessKit
import ImagingKit
import MapPlacesKit
import Sharing
import SQLiteData
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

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
  @State private var initialMatching: StagedPlaceMatching?
  @State private var confirmIncomplete = false
  let onImported: ((PlaceListImportResult, Bool) -> Void)?
  let onChatClaim: ((URL) -> Void)?

  init(payload: ListImportPayload, onImported: ((PlaceListImportResult, Bool) -> Void)? = nil) {
    self.onImported = onImported
    onChatClaim = nil
    _model = State(initialValue: ListImportModel(
      extraction: payload.extraction, matching: payload.matching, pageURL: payload.pageURL, addingTo: payload.targetListID
    ))
    _initialMatching = State(initialValue: nil)
  }

  init(chatContract: BLPlacesContract, fileURL: URL?, matching: StagedPlaceMatching? = nil,
    onChatClaim: ((URL) -> Void)? = nil) {
    onImported = nil
    self.onChatClaim = onChatClaim
    _model = State(initialValue: ListImportModel(chatContract: chatContract, fileURL: fileURL))
    _initialMatching = State(initialValue: matching)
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
      if let warning = model.rankWarning {
        Section {
          Label(warning, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
        }
      }
      if model.isChat {
        if model.isCrowdList, let source = model.crowdSource, case let .chat(title, _, _) = model.incoming.origin {
          Section {
            Text(title).font(.headline)
            Text(source.publisher).font(.subheadline).foregroundStyle(.secondary)
            Text("Becomes a list · \(model.crowdPlaceCount) places").font(.subheadline)
            Text(source.coverage == .whole ? "Whole thread read" : "Part of the thread read")
              .font(.caption).foregroundStyle(.secondary)
          }
        }
        if case let .chat(title, note, fileURL) = model.incoming.origin {
          Section {
            if !model.isCrowdList { Text(title).font(.headline) }
            if let note { Text(note).font(.subheadline).foregroundStyle(.secondary) }
            if let fileURL {
              Button("Dismiss", role: .destructive) { onChatClaim?(fileURL); dismiss() }
            }
          }
        }
      } else if let updatingList = model.updatingList {
        Section {
          Text(model.isAddingPage ? "Adding a page to \(updatingList.title)" : "Updating \(updatingList.title)").font(.headline)
          if model.knownUpdateCount > 0 {
            Text("\(model.knownUpdateCount) entries update without review.").font(.subheadline)
          }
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
        if !model.isChat {
          Button {
            if let householdID { model.chooseLabels(householdID: householdID) }
          } label: {
            LabeledContent("Labels for every place", value: chosenLabelNames(vocabulary).isEmpty ? "None" : chosenLabelNames(vocabulary))
          }
        }
      }
      Section(model.isChat ? "Review places" : (model.updatingList == nil ? "Review entries" : "New entries · \(model.rowsForReview.count)")) {
        if model.isChat, let progress = model.matchingProgress {
          Text(MatchingProgress.text(done: progress.done, total: progress.total,
            toCheck: progress.toCheck))
            .font(.caption).foregroundStyle(.secondary)
        }
        if !model.isChat {
          Text(model.ratingsFromText ? "Read from the page's structured data, ratings from its text" :
            (model.rung == .itemList ? "Read from the page's structured data" : "Read from the page's text"))
            .font(.caption).foregroundStyle(.secondary)
        }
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
    .navigationTitle(model.isChat ? "From Chat" : (model.updatingList == nil ? "Review list" : "Review update"))
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      ToolbarItem(placement: .confirmationAction) {
        Button(model.importButtonTitle) {
          if model.incompleteRankCount != nil { confirmIncomplete = true }
          else { importList() }
        }
          .disabled(!model.incoming.canImport || households.first == nil || model.isImporting)
      }
    }
    .task {
      if model.isChat, let householdID {
        await model.prepareChatReview(facets: facets, labels: labels, assignments: assignments,
          places: places, householdID: householdID, matching: initialMatching)
        model.applyBackgroundMatches()
      } else if !model.isChat {
        model.prepareReimport(lists: lists, entries: entries, places: places)
      }
    }
    .onChange(of: model.matchingProgress) { model.applyBackgroundMatches() }
    .onDisappear {
      if model.isPasteChat { Task { await model.cancelPasteMatching() } }
    }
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
    .alert("Import \(model.incoming.rows.count) of \(model.incompleteRankCount ?? 0)?", isPresented: $confirmIncomplete) {
      Button("Import anyway") { importList() }
      Button("Cancel", role: .cancel) {}
    }
    .alert(model.isChat ? "Couldn't import places" : "Couldn't import list", isPresented: Binding(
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
      if model.isChat {
        if let why = row.chatWhy { Text(why).font(.subheadline) }
      } else {
        if let details = row.entry.details { Text(details).font(.caption).foregroundStyle(.secondary) }
        Text("Rating: \(row.entry.rating ?? "—")").font(.caption).foregroundStyle(.secondary)
        if let address = row.entry.address { Text(address).font(.caption).foregroundStyle(.secondary) }
      }
      if let duplicateRank = model.duplicateRank(rowID: row.id) {
        Text("Same place as #\(duplicateRank)").font(.caption.weight(.semibold)).foregroundStyle(.orange)
      }
      if !model.isChat, let blurb = row.entry.blurb { Text(blurb).font(.caption).foregroundStyle(.secondary) }
      if model.isChat { chatDetails(for: row) }
      switch row.match {
      case let .matched(place, _):
        HStack {
          VStack(alignment: .leading) {
            Text(row.savedPlaceID == nil ? place.name : "Already ours · \(place.name)").font(.subheadline.weight(.medium))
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
      case .searching:
        HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Searching Maps…") }
          .font(.caption).foregroundStyle(.secondary)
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
        if model.isChat {
          _ = try await model.importChatButtonTapped(householdID: household.id,
            authorID: UUID(uuidString: currentPersonID))
          if case let .chat(_, _, fileURL) = model.incoming.origin, let fileURL { onChatClaim?(fileURL) }
          dismiss()
          return
        }
        let result = try await model.importButtonTapped(householdID: household.id,
          authorID: UUID(uuidString: currentPersonID))
        onImported?(result, model.updatingList != nil)
        dismiss()
      } catch { model.showError(error.localizedDescription) }
    }
  }

  @ViewBuilder
  private func chatDetails(for row: IncomingPlaceRow) -> some View {
    if let index = row.chatIndex, let place = model.crowdPlace(at: index) {
      if let count = CrowdCount.text(mentions: place.mentions, coverage: model.crowdSource?.coverage) {
        Text(count).font(.caption.weight(.semibold))
      }
      ForEach(Array(place.quotes.enumerated()), id: \.offset) { _, quote in
        if let url = quote.url.flatMap(URL.init(string:)) {
          Link("“\(quote.text)”", destination: url).font(.caption).foregroundStyle(.secondary)
        } else { Text("“\(quote.text)”").font(.caption).foregroundStyle(.secondary) }
      }
      if let dishes = CrowdDishLine.text(dishes: place.dishes,
        coverage: model.crowdSource?.coverage) {
        Text(dishes).font(.caption).foregroundStyle(.secondary)
      }
    }
    ForEach(row.chatLabels) { label in
      HStack(spacing: 8) {
        Toggle("\(label.existingLabelID == nil ? "New: " : "")\(label.name)", isOn: Binding(
          get: { row.chatLabels.first(where: { $0.id == label.id })?.accepted ?? false },
          set: { model.setChatLabel(rowID: row.id, labelID: label.id, accepted: $0) }
        ))
        if let closest = label.closestLabelName {
          Text("\(closest)?").font(.caption).foregroundStyle(.secondary)
        }
      }
    }
    if let index = row.chatIndex, let image = model.chatImages[index] {
      if let preview = chatPreviewImage(image) {
        preview.resizable().scaledToFit().frame(maxHeight: 180)
          .clipShape(RoundedRectangle(cornerRadius: 10))
      }
      if let host = row.chatImagePage.flatMap({ URL(string: $0)?.host }) {
        Text("Picture from \(host)").font(.caption).foregroundStyle(.secondary)
      }
      Button(row.acceptsChatImage ? "Remove picture" : "Add picture") {
        model.setAcceptsChatImage(rowID: row.id, !row.acceptsChatImage)
      }.font(.caption)
    }
  }

  private func chatPreviewImage(_ image: ProcessedImage) -> Image? {
#if os(iOS)
    guard let bitmap = UIImage(data: image.thumbnail) else { return nil }
    return Image(uiImage: bitmap)
#else
    guard let bitmap = NSImage(data: image.thumbnail) else { return nil }
    return Image(nsImage: bitmap)
#endif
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
