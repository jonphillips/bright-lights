import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import ImagingKit
import PhotosUI
import SQLiteData
import SwiftUI

struct PlacePicturesSection: View {
  @FetchAll private var images: [PlaceImage]
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var dateNow
  @Dependency(\.uuid) private var uuid
  @State private var isFindingPicture = false
  @State private var pictureMessage: String?
  @State private var skippedPhotoCount = 0
  @State private var pickedPhotos: [PhotosPickerItem] = []
  @State private var showingPhotosPicker = false

  let place: Place

  init(place: Place) {
    self.place = place
    _images = FetchAll(PlaceImage.where { $0.placeID.eq(place.id) }.order(by: \.position))
  }

  private var orderedImages: [PlaceImage] { PlaceImageOrder.sorted(images) }

  var body: some View {
    Section("Pictures") {
      ForEach(Array(orderedImages.enumerated()), id: \.element.id) { index, image in
        PlaceImageRowView(image: image, source: sourceTitle(image), isCover: index == 0,
          makeCover: { makeCover(image) }, remove: { removeImage(image) })
      }
      .onMove(perform: moveImages)
      if canFindPicture {
        Button(action: findPicture) {
          if isFindingPicture { Label("Finding a picture…", systemImage: "hourglass") }
          else { Label("Find a picture", systemImage: "sparkle.magnifyingglass") }
        }
        .disabled(isFindingPicture)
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
    }
    .onChange(of: pickedPhotos) { _, items in
      guard !items.isEmpty else { return }
      Task { await photosSelected(items) }
    }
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
    Task { do { try await database.write { db in try PlaceImageOperations.makeCover(image.id, in: db) } }
      catch { pictureMessage = error.localizedDescription } }
  }

  private func removeImage(_ image: PlaceImage) {
    Task { do { try await database.write { db in try PlaceImageOperations.remove(image.id, in: db) } }
      catch { pictureMessage = error.localizedDescription } }
  }

  private func moveImages(from source: IndexSet, to destination: Int) {
    Task { do { try await database.write { db in
      try PlaceImageOperations.move(placeID: place.id, fromOffsets: source, toOffset: destination, in: db)
    } } catch { pictureMessage = error.localizedDescription } }
  }

  private func findPicture() {
    isFindingPicture = true
    pictureMessage = nil
    skippedPhotoCount = 0
    Task {
      defer { isFindingPicture = false }
      do {
        let result = try await PlacePictureFinder().find(websiteURL: place.websiteURL)
        if orderedImages.contains(where: { $0.sourceURL == result.imageURL.absoluteString }) {
          pictureMessage = "That's already one of this place's pictures."
          return
        }
        let now = dateNow
        let id = uuid()
        _ = try await database.write { db in
          try PlaceImageOperations.add(result.image, to: place.id, source: .website,
            sourceURL: result.imageURL.absoluteString, now: now, id: id, in: db)
        }
      } catch { pictureMessage = error.localizedDescription }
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
  @FetchAll private var images: [PlaceImage]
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
        .frame(height: 285)
        .listRowInsets(EdgeInsets())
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
    VStack(spacing: 8) {
      if let display = BrightLightsImage.image(data: image.display) {
        display.resizable().scaledToFit().frame(maxHeight: 250)
      }
      Text(source).font(.caption).foregroundStyle(.secondary)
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
    .contextMenu {
      if !isCover { Button("Make cover", systemImage: "photo.badge.checkmark", action: makeCover) }
      Button("Remove", systemImage: "trash", role: .destructive, action: remove)
    }
    .swipeActions { Button("Remove", systemImage: "trash", role: .destructive, action: remove) }
  }
}
