import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import SQLiteData
import Sharing
import SwiftUI

struct PlaceActionRow: View {
  let place: Place
  let onSetStanding: (PlaceStanding) -> Void
  let onLogVisit: () -> Void
  let onAddToStay: () -> Void
  let onMaps: () -> Void
  let onWebsite: (() -> Void)?

  private var standingTitle: String {
    switch place.standing {
    case .toTry(.high): "High priority"
    case .toTry(.normal): "To try"
    case .toTry(.someday): "Someday"
    case .notForUs: "Not for us"
    case .tried(nil): "Tried"
    case .tried(.ourPlace): "Our place"
    case .tried(.wouldReturn): "Would return"
    case .tried(.onceWasEnough): "Once was enough"
    }
  }

  private var standingSymbol: String {
    switch place.standing {
    case .toTry(.high): "exclamationmark.circle"
    case .toTry(.normal): "bookmark"
    case .toTry(.someday): "clock"
    case .notForUs: "xmark.circle"
    case .tried(nil): "checkmark"
    case .tried(.ourPlace): "heart"
    case .tried(.wouldReturn): "arrow.uturn.backward"
    case .tried(.onceWasEnough): "hand.thumbsdown"
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Menu {
          Section("Interest") {
            standingButton("High priority", symbol: "exclamationmark.circle", value: .toTry(.high))
            standingButton("To try", symbol: "bookmark", value: .toTry(.normal))
            standingButton("Someday", symbol: "clock", value: .toTry(.someday))
            standingButton("Not for us", symbol: "xmark.circle", value: .notForUs)
          }
          Section("Evaluate") {
            standingButton("Tried", symbol: "checkmark", value: .tried(nil))
            standingButton("Our place", symbol: "heart", value: .tried(.ourPlace))
            standingButton("Would return", symbol: "arrow.uturn.backward", value: .tried(.wouldReturn))
            standingButton("Once was enough", symbol: "hand.thumbsdown", value: .tried(.onceWasEnough))
          }
        } label: {
          HStack(spacing: 4) {
            Image(systemName: standingSymbol)
            Text(standingTitle).lineLimit(1)
            Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
          }
            // The chip keeps its full title; the icon buttons share what's left and scale their captions.
            .fixedSize()
            .font(.caption.weight(.medium))
            .padding(.horizontal, 9).padding(.vertical, 7)
            .background(.quaternary, in: Capsule())
        }
        .accessibilityIdentifier("place-standing-menu")
        action("Add to stay", symbol: "calendar.badge.plus", action: onAddToStay)
        action("Log visit", symbol: "checkmark.circle", action: onLogVisit)
      }
      HStack(spacing: 16) {
        link("Maps", symbol: "map", action: onMaps)
        if let onWebsite { link("Website", symbol: "safari", action: onWebsite) }
      }
    }
  }

  private func standingButton(_ title: String, symbol: String, value: PlaceStanding) -> some View {
    Button { onSetStanding(value) } label: {
      if place.standing == value { Label(title, systemImage: "checkmark") }
      else { Label(title, systemImage: symbol) }
    }
  }

  private func action(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 3) {
        Image(systemName: symbol)
        Text(title).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
      }
      .frame(maxWidth: .infinity)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
  }

  private func link(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
    }
    .buttonStyle(.borderless)
    .accessibilityLabel(title)
  }
}

struct PlaceCard: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @FetchOne private var displayData: Data?
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var dateNow
  @Dependency(\.uuid) private var uuid
  @Shared(.currentPersonID) private var currentPersonIDString
  @State private var showingVisit = false
  @State private var showingAddToStay = false
  @State private var errorMessage: String?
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
    ViewThatFits(in: .vertical) {
      cardContent
      ScrollView { cardContent }
    }
    .frame(width: 360)
    .presentationCompactAdaptation(.popover)
    .sheet(isPresented: $showingVisit) {
      NavigationStack { LogPlaceVisitView(place: place, onSave: logVisit) }
    }
    .sheet(isPresented: $showingAddToStay) {
      NavigationStack { AddPlaceToStayView(place: place) }
    }
    .alert("Couldn't save visit", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
  }

  private var cardContent: some View {
    VStack(alignment: .leading, spacing: 14) {
      ZStack {
        Rectangle().fill(.quaternary)
        if let data = displayData ?? cover?.thumbnail, let image = BrightLightsImage.image(data: data) {
          image.resizable().scaledToFill()
        } else {
          Image(systemName: place.kind.symbol).font(.largeTitle).foregroundStyle(.secondary)
        }
      }
      .frame(height: 150).clipped()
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
      PlaceActionRow(place: place, onSetStanding: setStanding, onLogVisit: { showingVisit = true },
        onAddToStay: { showingAddToStay = true }, onMaps: openMaps, onWebsite: websiteAction)
      if let note = place.note, !note.isEmpty {
        Text(note).font(.subheadline).lineLimit(4).frame(maxWidth: .infinity, alignment: .leading)
      }
      if let entry = content.contextEntry { listEntry(entry, isContext: true) }
      ForEach(content.otherEntries) { entry in listEntry(entry, isContext: false) }
      Button("Details", systemImage: "info.circle", action: openDetails)
        .buttonStyle(.bordered)
      if place.mapItemIdentifier == nil && place.address == nil {
        Button("Delete", systemImage: "trash", role: .destructive) {
          dismiss()
          Task { @MainActor in await Task.yield(); onDeleteDroppedPin() }
        }
      }
    }
    .padding()
  }

  private var mapsURL: URL? {
    var components = URLComponents(string: "https://maps.apple.com/")
    components?.queryItems = [URLQueryItem(name: "q", value: place.name),
      URLQueryItem(name: "ll", value: "\(place.latitude),\(place.longitude)")]
    return components?.url
  }

  private var websiteAction: (() -> Void)? {
    guard let url = place.websiteURL.flatMap(URL.init(string:)) else { return nil }
    return { openURL(url) }
  }

  private func openMaps() { if let mapsURL { openURL(mapsURL) } }

  private func openDetails() {
    dismiss()
    Task { @MainActor in await Task.yield(); onOpenPlace() }
  }

  private func setStanding(_ standing: PlaceStanding) {
    let authorID = UUID(uuidString: currentPersonIDString)
    let now = dateNow
    let id = place.id
    Task {
      do { try await database.write { db in try PlaceOperations.setStanding(standing, authorID: authorID, now: now, for: id, in: db) } }
      catch { errorMessage = error.localizedDescription }
    }
  }

  private func logVisit(_ day: Date, _ meal: Meal?, _ note: String, _ verdict: Verdict?) {
    let visit = PlaceVisit(id: uuid(), placeID: place.id, day: day, meal: meal,
      note: note.isEmpty ? nil : note, authorID: UUID(uuidString: currentPersonIDString), createdAt: dateNow)
    Task {
      do { try await database.write { db in try PlaceOperations.logVisit(visit, verdict: verdict, in: db) } }
      catch { errorMessage = error.localizedDescription }
    }
  }

  @ViewBuilder
  private func listEntry(_ entry: PlaceCardContent.ListEntry, isContext: Bool) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      if let badge = entry.badge { Text(badge).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
      if let name = entry.name { Text("\(entry.rank.map { "\($0). " } ?? "")\(name)").font(.headline) }
      if let details = entry.details { Text(details).font(.subheadline).foregroundStyle(.secondary) }
      if let blurb = entry.blurb { Text(blurb).font(.body) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .background(isContext ? Color.accentColor.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
  }
}
