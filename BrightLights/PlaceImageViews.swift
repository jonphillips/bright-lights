import BrightLightsSchema
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct PlaceImageThumbnail: View {
  let cover: PlaceImageCover?
  private let size: CGFloat
  private let symbol: String

  init(cover: PlaceImageCover?, size: CGFloat = 44, symbol: String) {
    self.cover = cover
    self.size = size
    self.symbol = symbol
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
