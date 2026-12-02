import BrightLightsSchema
import SQLiteData
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct PlaceImageThumbnail: View {
  @Selection struct Row: Identifiable {
    var id: UUID
    var thumbnail: Data
    var position: Int
    var createdAt: Date
  }

  @FetchAll private var rows: [Row]

  init(placeID: UUID, size: CGFloat = 44, symbol: String) {
    _rows = FetchAll(
      PlaceImage.where { $0.placeID.eq(placeID) }
        .order(by: \.position)
        .select { Row.Columns(id: $0.id, thumbnail: $0.thumbnail, position: $0.position, createdAt: $0.createdAt) }
    )
    self.size = size
    self.symbol = symbol
  }

  private let size: CGFloat
  private let symbol: String
  private var cover: Row? {
    rows.sorted {
      if $0.position != $1.position { return $0.position < $1.position }
      if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
      return $0.id.uuidString < $1.id.uuidString
    }.first
  }

  var body: some View {
    Group {
      if let cover, let image = BrightLightsImage.image(data: cover.thumbnail) {
        image.resizable().scaledToFill()
      } else {
        Image(systemName: symbol).foregroundStyle(.secondary)
      }
    }
    .frame(width: size, height: size)
    .background(.quaternary)
    .clipShape(RoundedRectangle(cornerRadius: 8))
    .accessibilityHidden(true)
  }
}
enum BrightLightsImage {
  static func image(data: Data) -> Image? {
    #if os(iOS)
      guard let image = UIImage(data: data) else { return nil }
      return Image(uiImage: image)
    #elseif os(macOS)
      guard let image = NSImage(data: data) else { return nil }
      return Image(nsImage: image)
    #else
      return nil
    #endif
  }
}
