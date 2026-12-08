import BrightLightsPlaces
import BrightLightsSchema
import SQLiteData
import SwiftUI

struct PlaceCard: View {
  @Environment(\.dismiss) private var dismiss
  @FetchOne private var displayData: Data?
  let place: Place
  let content: PlaceCardContent
  let cover: PlaceImageCover?
  let onDeleteDroppedPin: () -> Void
  let onOpenPlace: () -> Void

  init(place: Place, content: PlaceCardContent, cover: PlaceImageCover?,
    onDeleteDroppedPin: @escaping () -> Void = {}, onOpenPlace: @escaping () -> Void) {
    self.place = place
    self.content = content
    self.cover = cover
    self.onDeleteDroppedPin = onDeleteDroppedPin
    self.onOpenPlace = onOpenPlace
    _displayData = FetchOne(wrappedValue: nil,
      PlaceImage.where { $0.placeID.eq(place.id) }.order(by: \.position).select { $0.display })
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        ZStack {
          Rectangle().fill(.quaternary)
          if let data = displayData ?? cover?.thumbnail, let image = BrightLightsImage.image(data: data) {
            image.resizable().scaledToFill()
          } else {
            Image(systemName: place.kind.symbol).font(.largeTitle).foregroundStyle(.secondary)
          }
        }
        .frame(height: 180).clipped()
        VStack(alignment: .leading, spacing: 8) {
          Text(content.name).font(.title2.weight(.semibold))
          Text([content.kind.rawValue.capitalized, content.standing, content.season]
            .compactMap { $0 }.joined(separator: " · "))
            .font(.subheadline).foregroundStyle(.secondary)
          if let factsSummary = content.factsSummary {
            Text(factsSummary).font(.subheadline).foregroundStyle(.secondary)
          }
          if let hoursSummary = content.hoursSummary {
            Text(hoursSummary).font(.subheadline).foregroundStyle(.secondary)
          }
        }
        if let entry = content.contextEntry {
          listEntry(entry, isContext: true)
        }
        ForEach(content.otherEntries) { entry in listEntry(entry, isContext: false) }
        if let url = place.websiteURL.flatMap(URL.init(string:)) {
          Link(destination: url) { Label("Website", systemImage: "safari") }
        }
        if let url = mapsURL { Link(destination: url) { Label("Open in Apple Maps", systemImage: "map") } }
        Button("Open place", systemImage: "arrow.up.right.square") {
          dismiss()
          Task { @MainActor in await Task.yield(); onOpenPlace() }
        }
        .buttonStyle(.borderedProminent)
        if place.mapItemIdentifier == nil && place.address == nil {
          Button("Delete", systemImage: "trash", role: .destructive) {
            dismiss()
            Task { @MainActor in await Task.yield(); onDeleteDroppedPin() }
          }
        }
      }
      .padding()
    }
    .frame(idealWidth: 360, idealHeight: 520)
    .presentationCompactAdaptation(.popover)
  }

  private var mapsURL: URL? {
    var components = URLComponents(string: "https://maps.apple.com/")
    components?.queryItems = [
      URLQueryItem(name: "q", value: place.name),
      URLQueryItem(name: "ll", value: "\(place.latitude),\(place.longitude)")
    ]
    return components?.url
  }

  @ViewBuilder
  private func listEntry(_ entry: PlaceCardContent.ListEntry, isContext: Bool) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      if let badge = entry.badge { Text(badge).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
      if let name = entry.name {
        Text("\(entry.rank.map { "\($0). " } ?? "")\(name)").font(.headline)
      }
      if let details = entry.details { Text(details).font(.subheadline).foregroundStyle(.secondary) }
      if let blurb = entry.blurb { Text(blurb).font(.body) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .background(isContext ? Color.accentColor.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
  }
}
