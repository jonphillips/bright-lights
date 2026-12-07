import BrightLightsPlaces
import BrightLightsSchema
import BrightLightsExtraction
import ChatAccessKit
import ImagingKit
import MapPlacesKit
import PageImagesKit
import Dependencies
import SQLiteData
import Sharing
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct ChatReviewRequest: Identifiable {
  let id = UUID()
  let contract: BLPlacesContract
  let fileURL: URL?
}

struct ChatPlacesReviewView: View {
  @Environment(\.dismiss) private var dismiss
  @FetchAll(Household.order(by: \.createdAt)) private var households: [Household]
  @FetchAll private var facets: [PlaceFacet]
  @FetchAll private var labels: [PlaceLabel]
  @FetchAll private var assignments: [PlaceLabelAssignment]
  @FetchAll private var savedPlaces: [Place]
  @Shared(.currentPersonID) private var currentPersonID = ""
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var dateNow
  @Dependency(\.uuid) private var uuid
  @Dependency(\.pictureFetchClient) private var pictureClient
  @Dependency(\.continuousClock) private var clock
  let request: ChatReviewRequest
  let onImported: () -> Void
  @State private var matches: [ListMatch] = []
  @State private var skipped: Set<Int> = []
  @State private var been: Set<Int> = []
  @State private var acceptedNewLabels: Set<String> = []
  @State private var acceptedImages: Set<Int> = []
  @State private var images: [Int: ProcessedImage] = [:]
  @State private var searchingIndex: Int?
  @State private var isImporting = false
  @State private var errorMessage: String?

  var body: some View {
    List {
      Section {
        Text(request.contract.title).font(.headline)
        if let note = request.contract.note, !note.isEmpty { Text(note).foregroundStyle(.secondary) }
      }
      ForEach(Array(request.contract.places.enumerated()), id: \.offset) { index, place in
        Section {
          HStack {
            Text(place.name).font(.headline)
            Spacer()
            Button(skipped.contains(index) ? "Undo" : "Skip") {
              if skipped.contains(index) { skipped.remove(index) } else { skipped.insert(index) }
            }.buttonStyle(.bordered).controlSize(.small)
          }
          Text(place.why).font(.subheadline)
          if !skipped.contains(index) { matchContent(index: index) }
          ForEach(Array(place.labels.enumerated()), id: \.offset) { _, label in
            let key = "\(label.facet ?? "")|\(label.label)"
            let exists = labels.contains { item in
              PlaceLabel.normalized(item.name) == PlaceLabel.normalized(label.label)
                && facets.first(where: { $0.id == item.facetID }).map { PlaceLabel.normalized($0.name) == PlaceLabel.normalized(label.facet ?? "") } == true
            }
            Toggle("\(exists ? "" : "New: ")\(label.label)", isOn: Binding(
              get: { exists || acceptedNewLabels.contains("\(index)|\(key)") },
              set: { value in
                let rowKey = "\(index)|\(key)"
                if value { acceptedNewLabels.insert(rowKey) } else { acceptedNewLabels.remove(rowKey) }
              }
            )).disabled(exists)
          }
          if place.image_url != nil {
            if let image = previewImage(for: index) {
              image.resizable().scaledToFit().frame(maxHeight: 180).clipShape(RoundedRectangle(cornerRadius: 10))
            }
            if let host = place.image_page.flatMap({ URL(string: $0)?.host }) {
              Text("Picture from \(host)").font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Include picture", isOn: Binding(get: { acceptedImages.contains(index) }, set: { value in
              if value { acceptedImages.insert(index) } else { acceptedImages.remove(index) }
            }))
          }
        }
      }
    }
    .navigationTitle("From Chat")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      ToolbarItem(placement: .confirmationAction) {
        Button("Import \(request.contract.places.indices.filter { !skipped.contains($0) }.count) places") { importPlaces() }
          .disabled(!canImport || isImporting || households.first == nil)
      }
    }
    .task { await prepareReview() }
    .sheet(isPresented: Binding(get: { searchingIndex != nil }, set: { if !$0 { searchingIndex = nil } })) {
      if let index = searchingIndex {
        NavigationStack {
          MapPlacePicker(initialQuery: request.contract.places[index].name, title: "Search Maps") { place in
            guard matches.indices.contains(index) else { return }
            matches[index] = .matched(place)
            searchingIndex = nil
          }
        }
      }
    }
    .alert("Couldn't import places", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
  }

  private var canImport: Bool {
    matches.count == request.contract.places.count && matches.indices.allSatisfy { index in
      skipped.contains(index) || { if case .matched = matches[index] { true } else { false } }()
    }
  }

  @ViewBuilder private func matchContent(index: Int) -> some View {
    if matches.indices.contains(index) {
      switch matches[index] {
      case let .matched(place):
        let existing = existingPlace(for: place)
        VStack(alignment: .leading) {
          Text(existing == nil ? "Match · \(place.name)" : "Already ours · \(place.name)").font(.subheadline)
          if let address = place.address { Text(address).font(.caption).foregroundStyle(.secondary) }
          if let existing {
            Text(standingDescription(existing.standing)).font(.caption).foregroundStyle(.secondary)
          }
        }
        let showsBeen = existing.map { place in
          if case .toTry = place.standing { true } else { false }
        } ?? true
        if showsBeen {
          Toggle("Been", isOn: Binding(get: { been.contains(index) }, set: { value in
            if value { been.insert(index) } else { been.remove(index) }
          }))
        }
      case let .uncertain(places):
        Text("Choose a match").foregroundStyle(.orange)
        ForEach(places, id: \.id) { candidate in
          Button(candidate.name + (candidate.address.map { " · \($0)" } ?? "")) { matches[index] = .matched(candidate) }
        }
        Button("Search Maps") { searchingIndex = index }
      case .notFound, .searchFailed:
        Text(matches[index] == .notFound ? "No Apple Maps match found" : "Apple Maps search failed").foregroundStyle(.orange)
        Button("Search Maps") { searchingIndex = index }
      }
    } else { ProgressView("Matching in Apple Maps…") }
  }

  private func prepareReview() async {
    let entries = request.contract.places.map {
      ExtractedListEntry(name: $0.name, area: $0.area, address: $0.address, imageURL: $0.image_url)
    }
    do { matches = try await ListMatching().match(entries).matches }
    catch { matches = entries.map { _ in .searchFailed } }
    matches = matches.map { result in
      guard case let .matched(mapPlace) = result, let saved = existingPlace(for: mapPlace) else { return result }
      return .matched(MapPlace(id: saved.id, name: saved.name, latitude: saved.latitude, longitude: saved.longitude,
        pointOfInterestCategory: saved.kind.rawValue, url: saved.websiteURL, address: saved.address,
        mapItemIdentifier: saved.mapItemIdentifier))
    }
    var rulesByHost: [String: RobotsRules] = [:]
    var delaysByHost: [String: TimeInterval] = [:]
    for (index, place) in request.contract.places.enumerated() where place.image_url != nil {
      guard let urlText = place.image_url, let url = URL(string: urlText) else { continue }
      do {
        guard let host = url.host?.lowercased() else { continue }
        let rules: RobotsRules
        if let cached = rulesByHost[host] { rules = cached }
        else {
          var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
          components.path = "/robots.txt"
          components.query = nil
          let response = try? await pictureClient.fetch(components.url!, nil)
          if response?.statusCode == 403 || response?.statusCode == 429 { continue }
          rules = RobotsRules(text: response.flatMap { $0.statusCode == 200 ? String(decoding: $0.data, as: UTF8.self) : nil } ?? "")
          rulesByHost[host] = rules
          delaysByHost[host] = max(1, rules.crawlDelay ?? 0)
        }
        guard rules.allows(url) else { continue }
        // List photo imports use this cap and honor each host's robots delay.
        try await clock.sleep(for: .milliseconds(Int64((delaysByHost[host] ?? 1) * 1_000)))
        let response = try await pictureClient.fetch(url, 10 * 1024 * 1024)
        guard (200..<300).contains(response.statusCode) else { continue }
        if let image = await Task.detached(priority: .userInitiated, operation: { ImageProcessing.process(response.data) }).value {
          images[index] = image
          acceptedImages.insert(index)
        }
      } catch { continue }
    }
  }

  private func existingPlace(for candidate: MapPlace) -> Place? {
    savedPlaces.first { saved in
      if let mapID = candidate.mapItemIdentifier, mapID == saved.mapItemIdentifier { return true }
      return abs(candidate.latitude - saved.latitude) < 0.0001 && abs(candidate.longitude - saved.longitude) < 0.0001
        && PlaceNameNormalization.normalized(candidate.name) == PlaceNameNormalization.normalized(saved.name)
    }
  }

  private func standingDescription(_ standing: PlaceStanding) -> String {
    switch standing {
    case .tried: "Been · already tried"
    case .notForUs: "Not for us"
    case .toTry: "To try"
    }
  }

  private func previewImage(for index: Int) -> Image? {
    guard let data = images[index]?.thumbnail else { return nil }
#if os(iOS)
    guard let image = UIImage(data: data) else { return nil }
    return Image(uiImage: image)
#else
    guard let image = NSImage(data: data) else { return nil }
    return Image(nsImage: image)
#endif
  }

  private func importPlaces() {
    guard let household = households.first else { return }
    isImporting = true
    Task {
      do {
        let chosen = Dictionary(uniqueKeysWithValues: request.contract.places.enumerated().map { index, place in
          (index, place.labels.filter { label in
            let exists = labels.contains { item in
              PlaceLabel.normalized(item.name) == PlaceLabel.normalized(label.label)
                && facets.first(where: { $0.id == item.facetID }).map { PlaceLabel.normalized($0.name) == PlaceLabel.normalized(label.facet ?? "") } == true
            }
            return exists || acceptedNewLabels.contains("\(index)|\(label.facet ?? "")|\(label.label)")
          })
        })
        let selectedImages = images.filter { acceptedImages.contains($0.key) }
        let reviewMatches = matches
        let reviewSkipped = skipped
        let reviewBeen = been
        let now = dateNow
        let authorID = UUID(uuidString: currentPersonID)
        let idGenerator = uuid
        try await database.write { db in
          _ = try PlaceStagingOperations.importStaged(request.contract, matches: reviewMatches, skipped: reviewSkipped,
            acceptedLabels: chosen, images: selectedImages, been: reviewBeen, householdID: household.id,
            authorID: authorID, now: now, ids: { idGenerator() }, in: db)
        }
        if let fileURL = request.fileURL {
          @Dependency(\.brightLightsPlacesChatAccessContainer) var container
          @Dependency(\.chatInboxFiles) var files
          let folder = try await container.resolveFolder()
          try await files.claim(folder, fileURL, ChatInboxModel.placesKind)
        }
        onImported(); dismiss()
      } catch { errorMessage = error.localizedDescription }
      isImporting = false
    }
  }
}

struct ChatInboxListView: View {
  @Environment(\.dismiss) private var dismiss
  @State private var review: ChatReviewRequest?
  @State private var errorMessage: String?
  @State private var isPasting = false
  let model: ChatInboxModel

  var body: some View {
    List {
      if let message = model.message {
        ContentUnavailableView("From Chat unavailable", systemImage: "icloud.slash", description: Text(message))
      } else if model.entries.isEmpty {
        ContentUnavailableView("No staged sets", systemImage: "bubble.left.and.text.bubble.right",
          description: Text("Sets staged by a chat will appear here."))
      }
      ForEach(model.entries) { entry in
        switch entry {
        case let .places(contract, staged, url):
          Button {
            review = ChatReviewRequest(contract: contract, fileURL: url)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text(contract.title).font(.headline)
              Text("\(contract.places.count) places · \(staged.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption).foregroundStyle(.secondary)
              if let note = contract.note { Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            }
          }.buttonStyle(.plain)
        case let .unreadable(url, reason):
          VStack(alignment: .leading) {
            Label("Unreadable chat set", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(reason).font(.caption).foregroundStyle(.secondary)
            Button("Dismiss") { Task { try? await model.claim(url) } }.font(.caption)
          }
        }
      }
    }
    .navigationTitle("From Chat")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
      ToolbarItem(placement: .primaryAction) { Button("Paste", systemImage: "doc.on.clipboard") { paste() } }
    }
    .task { await model.prepare() }
    .sheet(item: $review) { request in
      NavigationStack {
        ChatPlacesReviewView(request: request) {
          _ = request
        }
      }
    }
    .alert("From Chat", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
  }

  private func paste() {
    guard !isPasting else { return }
    isPasting = true
    defer { isPasting = false }
#if os(iOS)
    let text = UIPasteboard.general.string
#else
    let text = NSPasteboard.general.string(forType: .string)
#endif
    guard let text else { errorMessage = "The clipboard has no text."; return }
    do { review = ChatReviewRequest(contract: try BLPlacesContract.decode(text), fileURL: nil) }
    catch { errorMessage = error.localizedDescription }
  }
}
