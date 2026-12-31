import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import ImagingKit
import IssueReporting
import PhotosUI
import SQLiteData
import SwiftUI

struct PlacePicturesSection: View {
  @FetchAll(PlaceImage.none) private var images: [PlaceImage]
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var dateNow
  @Dependency(\.uuid) private var uuid
  @State private var isFindingPictures = false
  @State private var pictureMessage: String?
  @State private var localImageOrder: [UUID]?
  @State private var skippedPhotoCount = 0
  @State private var pickedPhotos: [PhotosPickerItem] = []
  @State private var showingPhotosPicker = false

  let place: Place

  init(place: Place) {
    self.place = place
    _images = FetchAll(PlaceImage.where { $0.placeID.eq(place.id) }.order(by: \.position))
  }

  private var orderedImages: [PlaceImage] { PlaceImageOrder.displayed(images, localOrder: localImageOrder) }

  var body: some View {
    #if DEBUG
      let _ = ResponsivenessWorkload.current.map { _ in Self._logChanges() }
    #endif
    Section {
      ForEach(Array(orderedImages.enumerated()), id: \.element.id) { index, image in
        PlaceImageRowView(image: image, source: sourceTitle(image), isCover: index == 0,
          makeCover: { makeCover(image) }, remove: { removeImage(image) })
      }
      .onMove(perform: moveImages)
      if canFindPicture {
        Button(action: findPictures) {
          if isFindingPictures { Label("Finding pictures…", systemImage: "hourglass") }
          else { Label("Find pictures", systemImage: "sparkle.magnifyingglass") }
        }
        .disabled(isFindingPictures)
      }
      if hasPhotoRoom {
        Button {
          pictureMessage = nil
          skippedPhotoCount = 0
          showingPhotosPicker = true
        } label: {
          Label("Add from Photos", systemImage: "photo.on.rectangle.angled")
        }
        .photosPicker(isPresented: $showingPhotosPicker, selection: $pickedPhotos,
          maxSelectionCount: photoRoom, matching: .images)
      }
      if let pictureMessage { Text(pictureMessage).font(.footnote).foregroundStyle(.secondary) }
      if skippedPhotoCount > 0 { Text(skippedPhotoSummary).font(.footnote).foregroundStyle(.secondary) }
    } header: {
      Text("Pictures")
    } footer: {
      Text("Tap a picture to make it the cover.")
    }
    .onChange(of: pickedPhotos) { _, items in
      guard !items.isEmpty else { return }
      Task { await photosSelected(items) }
    }
    .onChange(of: images.map(\.id)) { localImageOrder = nil }
  }

  private var canFindPicture: Bool {
    orderedImages.count < PlaceImageOperations.limit && URL(string: place.websiteURL ?? "") != nil
  }
  private var photoRoom: Int { max(0, PlaceImageOperations.limit - orderedImages.count) }
  private var hasPhotoRoom: Bool { photoRoom > 0 }
  private var skippedPhotoSummary: String {
    let noun = skippedPhotoCount == 1 ? "photo" : "photos"
    return "Skipped \(skippedPhotoCount) \(noun) that could not be read."
  }

  private func sourceTitle(_ image: PlaceImage) -> String {
    switch image.sourceKind {
    case .photos: return "From Photos"
    case .list: return "From a list"
    case .chat: return "From a chat"
    case .website:
      let host = URL(string: place.websiteURL ?? "")?.host?.replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
      return "From \(host ?? "website")"
    }
  }

  private func makeCover(_ image: PlaceImage) {
    localImageOrder = [image.id] + orderedImages.map(\.id).filter { $0 != image.id }
    if PlacePictureControlOperations.makeCover(image.id, using: database) {
      pictureMessage = nil
    } else {
      localImageOrder = nil
      pictureMessage = "Couldn't update pictures."
    }
  }

  private func removeImage(_ image: PlaceImage) {
    localImageOrder = orderedImages.map(\.id).filter { $0 != image.id }
    if PlacePictureControlOperations.remove(image.id, using: database) {
      pictureMessage = nil
    } else {
      localImageOrder = nil
      pictureMessage = "Couldn't update pictures."
    }
  }

  private func moveImages(from source: IndexSet, to destination: Int) {
    var order = orderedImages.map(\.id)
    order.move(fromOffsets: source, toOffset: destination)
    localImageOrder = order
    if PlacePictureControlOperations.move(
      placeID: place.id, from: source, to: destination, using: database
    ) {
      pictureMessage = nil
    } else {
      localImageOrder = nil
      pictureMessage = "Couldn't update pictures."
    }
  }

  private func findPictures() {
    isFindingPictures = true
    pictureMessage = nil
    skippedPhotoCount = 0
    let skipping = Set(orderedImages.compactMap(\.sourceURL))
    let limit = PlaceImageOperations.limit - orderedImages.count
    let idGenerator = uuid
    let makeID: @Sendable () -> UUID = { idGenerator() }
    Task {
      defer { isFindingPictures = false }
      do {
        let results = try await PlacePictureFinder().find(
          websiteURL: place.websiteURL, skipping: skipping, limit: limit
        )
        guard !results.isEmpty else {
          pictureMessage = "No new pictures on the website."
          return
        }
        let foundImages = results.map {
          PlaceImageOperations.FoundImage(image: $0.image, sourceURL: $0.imageURL)
        }
        let now = dateNow
        let added = try await database.write { db in
          try PlaceImageOperations.addFound(foundImages, to: place.id, source: .website,
            now: now, makeID: makeID, in: db)
        }
        if added.isEmpty { pictureMessage = "No new pictures on the website." }
      } catch PlacePictureFinder.Failure.noPicture {
        pictureMessage = "No new pictures on the website."
      } catch {
        pictureMessage = error.localizedDescription
      }
    }
  }

  private func photosSelected(_ items: [PhotosPickerItem]) async {
    pictureMessage = nil
    skippedPhotoCount = 0
    await addPhotos(items)
  }

  private func addPhotos(_ items: [PhotosPickerItem]) async {
    guard !items.isEmpty else { return }
    var skipped = 0
    for item in items.prefix(photoRoom) {
      guard let data = try? await item.loadTransferable(type: Data.self),
        let processed = await Task.detached(priority: .userInitiated, operation: { ImageProcessing.process(data) }).value else {
        skipped += 1
        continue
      }
      do {
        let now = dateNow
        let id = uuid()
        _ = try await database.write { db in
          try PlaceImageOperations.add(processed, to: place.id, source: .photos, now: now, id: id, in: db)
        }
      } catch PlaceImageError.full {
        pictureMessage = PlaceImageError.full.localizedDescription
        break
      } catch { skipped += 1 }
    }
    skippedPhotoCount = skipped
    pickedPhotos = []
  }
}

struct PlacePicturesHeader: View {
  @FetchAll(PlaceImage.none) private var images: [PlaceImage]
  let place: Place

  init(place: Place) {
    self.place = place
    _images = FetchAll(PlaceImage.where { $0.placeID.eq(place.id) }.order(by: \.position))
  }

  private var orderedImages: [PlaceImage] { PlaceImageOrder.sorted(images) }

  var body: some View {
    if !orderedImages.isEmpty {
      Section {
        TabView {
          ForEach(orderedImages) { image in
            PlaceImagePage(image: image, source: sourceTitle(image))
          }
        }
        #if os(iOS)
          .tabViewStyle(.page)
        #endif
        .frame(height: 180)
        .clipped()
        .listRowInsets(EdgeInsets())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("place-pictures-header")
      }
    }
  }

  private func sourceTitle(_ image: PlaceImage) -> String {
    switch image.sourceKind {
    case .photos: return "From Photos"
    case .list: return "From a list"
    case .chat: return "From a chat"
    case .website:
      let host = URL(string: place.websiteURL ?? "")?.host?.replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
      return "From \(host ?? "website")"
    }
  }
}

private struct PlaceImagePage: View {
  let image: PlaceImage
  let source: String

  var body: some View {
    GeometryReader { geometry in
      ZStack(alignment: .bottom) {
        Rectangle().fill(.quaternary)
        if let display = BrightLightsImage.image(data: image.display) {
          display.resizable().scaledToFill()
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        Text(source).font(.caption).foregroundStyle(.primary)
          .padding(.horizontal, 9).padding(.vertical, 5)
          .background(.regularMaterial, in: Capsule())
          .padding(10)
      }
      .frame(width: geometry.size.width, height: geometry.size.height)
    }
  }
}

private struct PlaceImageRowView: View {
  let image: PlaceImage
  let source: String
  let isCover: Bool
  let makeCover: () -> Void
  let remove: () -> Void

  var body: some View {
    Button {
      if !isCover { makeCover() }
    } label: {
      HStack(spacing: 12) {
        if let thumbnail = BrightLightsImage.image(data: image.thumbnail) {
          thumbnail.resizable().scaledToFill().frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 7))
        }
        VStack(alignment: .leading, spacing: 4) {
          if isCover { Text("Cover").font(.caption.weight(.semibold)) }
          Text(source).font(.subheadline).foregroundStyle(isCover ? Color.primary : Color.secondary)
        }
      }
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("place-image-row-\(image.id.uuidString)")
    .contextMenu {
      if !isCover { Button("Make cover", systemImage: "photo.badge.checkmark", action: makeCover) }
      Button("Remove", systemImage: "trash", role: .destructive, action: remove)
    }
    .swipeActions { Button("Remove", systemImage: "trash", role: .destructive, action: remove) }
  }
}

/// The picture controls' writes, synchronous on the main actor so the rows and the fetch agree within the gesture.
@MainActor
enum PlacePictureControlOperations {
  static func makeCover(_ id: UUID, using database: any DatabaseWriter) -> Bool {
    withErrorReporting("Couldn't update pictures.") {
      try database.write { db in try PlaceImageOperations.makeCover(id, in: db) }
    } != nil
  }

  static func move(placeID: UUID, from offsets: IndexSet, to destination: Int, using database: any DatabaseWriter) -> Bool {
    withErrorReporting("Couldn't update pictures.") {
      try database.write { db in
        try PlaceImageOperations.move(placeID: placeID, fromOffsets: offsets, toOffset: destination, in: db)
      }
    } != nil
  }

  static func remove(_ id: UUID, using database: any DatabaseWriter) -> Bool {
    withErrorReporting("Couldn't update pictures.") {
      try database.write { db in try PlaceImageOperations.remove(id, in: db) }
    } != nil
  }
}
