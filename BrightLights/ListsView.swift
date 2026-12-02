import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import MapKit
import Sharing
import SQLiteData
import SwiftUI

struct ListsView: View {
  @Environment(AppRouter.self) private var router
  @FetchAll(PlaceList.order(by: \.title)) private var lists: [PlaceList]
  @FetchAll private var entries: [PlaceListEntry]
  @FetchAll private var places: [Place]
  @State private var model = ListsModel()
  @State private var renameTitle = ""
  @State private var renamePublisher = ""
  @State private var renameShortName = ""
  @Binding var path: [PlaceList.ID]

  init(path: Binding<[PlaceList.ID]>) { _path = path }

  var body: some View {
    List {
      if lists.isEmpty {
        ContentUnavailableView("No lists yet", systemImage: "list.number",
          description: Text("Open a page in Capture and choose Import as list."))
      }
      ForEach(lists) { list in
        NavigationLink(value: list.id) {
          let rows = entries.filter { $0.listID == list.id }
          let projection = PlaceListProjection(entries: rows, places: places)
          HStack(spacing: 14) {
            ZStack {
              Circle().stroke(.quaternary, lineWidth: 5)
              Circle().trim(from: 0, to: projection.score.total == 0 ? 0 :
                min(1, Double(projection.score.been) / Double(projection.score.total)))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
              Text("\(projection.score.been)").font(.caption.weight(.semibold))
            }.frame(width: 40, height: 40)
            VStack(alignment: .leading) {
              Text(PlaceListShortName.value(for: list)).font(.headline)
              let publisher = list.publisher?.trimmingCharacters(in: .whitespacesAndNewlines)
              Text("\(projection.score.been) of \(projection.score.total)" +
                (publisher.map { $0.isEmpty ? "" : " · \($0)" } ?? ""))
                .font(.caption).foregroundStyle(.secondary)
            }
          }
        }
        .contextMenu {
          Button("Rename") {
            renameTitle = list.title; renamePublisher = list.publisher ?? ""
            renameShortName = PlaceListShortName.value(for: list); model.show(.rename(list))
          }
          Button("Open page", systemImage: "safari") {
            if let url = URL(string: list.pageURL) { router.capture(url) }
          }
          Button("Delete list", systemImage: "trash", role: .destructive) { model.show(.delete(list)) }
        }
      }
    }
    .navigationTitle("Lists")
    .navigationDestination(for: PlaceList.ID.self) { listID in
      if let list = lists.first(where: { $0.id == listID }) {
        PlaceListDetailView(list: list)
      } else {
        ContentUnavailableView("List unavailable", systemImage: "list.number")
      }
    }
    .alert("Rename list", isPresented: Binding(get: { if case .rename = model.destination { true } else { false } }, set: { if !$0 { model.show(nil) } })) {
      TextField("Title", text: $renameTitle)
      TextField("Publisher", text: $renamePublisher)
      TextField("Short name", text: $renameShortName)
      Button("Save") { saveRename() }
      Button("Cancel", role: .cancel) { model.show(nil) }
    }
    .confirmationDialog("Delete this list? Its places will stay in Places.", isPresented: Binding(
      get: { if case .delete = model.destination { true } else { false } }, set: { if !$0 { model.show(nil) } }
    ), titleVisibility: .visible) {
      Button("Delete list", role: .destructive) { deleteList() }
      Button("Cancel", role: .cancel) { model.show(nil) }
    }
    .alert("Couldn't update list", isPresented: Binding(get: { if case .error = model.destination { true } else { false } }, set: { if !$0 { model.show(nil) } })) {
      Button("OK", role: .cancel) { model.show(nil) }
    } message: { if case let .error(message) = model.destination { Text(message) } }
  }

  private func saveRename() {
    guard case let .rename(renaming) = model.destination else { return }
    let title = renameTitle
    let trimmedPublisher = renamePublisher.trimmingCharacters(in: .whitespacesAndNewlines)
    let publisher = trimmedPublisher.isEmpty ? nil : trimmedPublisher
    let shortName = renameShortName
    Task {
      do {
        try await model.rename(listID: renaming.id, title: title, publisher: publisher, shortName: shortName)
      } catch { model.show(.error(error.localizedDescription)) }
      if case .rename = model.destination { model.show(nil) }
    }
  }

  private func deleteList() {
    guard case let .delete(deleting) = model.destination else { return }
    Task {
      do { try await model.delete(listID: deleting.id) }
      catch { model.show(.error(error.localizedDescription)) }
      if case .delete = model.destination { model.show(nil) }
    }
  }
}

private struct PlaceListDetailView: View {
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(AppRouter.self) private var router
  @FetchAll private var allEntries: [PlaceListEntry]
  @FetchAll private var places: [Place]
  @State private var model = ListsModel()
  @Shared(.currentPersonID) private var currentPersonIDString
  @Dependency(\.date.now) private var dateNow
  @State private var selectedFilter = ListPlaceFilter.all
  @State private var mapSelection: MapSelection<UUID>?
  @State private var placeForDetail: Place?
  @AppStorage("brightLightsListMapMode") private var compactModeRaw = ListDetailMode.list.rawValue
  @State private var mapCamera: MapCameraPosition = .region(MKCoordinateRegion(
    center: CLLocationCoordinate2D(latitude: 40.72, longitude: -73.96),
    span: MKCoordinateSpan(latitudeDelta: 0.22, longitudeDelta: 0.22)
  ))
  let list: PlaceList

  private var projection: PlaceListProjection {
    PlaceListProjection(entries: allEntries.filter { $0.listID == list.id }, places: places)
  }
  private var visibleRows: [PlaceListProjection.Row] {
    selectedFilter == .all ? projection.rows : projection.notYetRows
  }

  var body: some View {
    VStack(spacing: 0) {
      if horizontalSizeClass == .compact {
        Picker("List view", selection: $compactModeRaw) {
          ForEach(ListDetailMode.allCases, id: \.rawValue) { mode in Text(mode.title).tag(mode.rawValue) }
        }.pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 8)
        if ListDetailMode(rawValue: compactModeRaw) == .map { mapPane } else { listPane }
      } else {
        HStack(spacing: 0) {
          listPane.frame(minWidth: 320, idealWidth: 390, maxWidth: 480)
          Divider()
          mapPane
        }
      }
    }
    .navigationTitle(list.title)
    .sheet(item: $placeForDetail) { place in
      NavigationStack { PlaceDetailView(place: place, onOpenList: { openListAfterPlaceDetail($0) }) }
    }
    .sheet(item: Binding(get: { if case let .been(place) = model.destination { place } else { nil } },
      set: { if $0 == nil { model.show(nil) } })) { place in
      BeenSheet(place: place) { verdict, day, meal in recordBeen(place, verdict: verdict, visitDay: day, meal: meal) }
    }
    .alert("Couldn't update place", isPresented: Binding(get: { if case .error = model.destination { true } else { false } }, set: { if !$0 { model.show(nil) } })) {
      Button("OK", role: .cancel) { model.show(nil) }
    } message: { if case let .error(message) = model.destination { Text(message) } }
    .onChange(of: mapSelection) { _, selection in
      guard let id = selection?.value, let row = visibleRows.first(where: { $0.place.id == id }) else { return }
      placeForDetail = row.place
    }
  }

  private var listPane: some View {
    List {
      Section {
        Text("\(projection.score.been) of \(projection.score.total) · \(projection.score.ourPlaces) our places · \(projection.score.notForUs) not for us")
          .font(.subheadline.weight(.medium))
        Picker("Show", selection: $selectedFilter) {
          ForEach(ListPlaceFilter.allCases) { filter in Text(filter.title).tag(filter) }
        }.pickerStyle(.segmented)
      }
      Section {
        ForEach(visibleRows) { row in
          PlaceListRow(row: row, onBeen: { beginBeen(row.place) }, listBadge: nil)
            .contentShape(Rectangle())
            .contextMenu {
              Button("Open place") { placeForDetail = row.place }
              Button("Log visit") { model.show(.been(row.place)) }
            }
            .swipeActions(edge: .trailing) {
              if case .toTry = row.place.standing {
                Button("Been", systemImage: "checkmark") { beginBeen(row.place) }.tint(.green)
              }
            }
        }
      }
      if !projection.formerRows.isEmpty {
        Section("Formerly on the list") {
          ForEach(projection.formerRows) { entry in
            VStack(alignment: .leading) {
              Text("\(entry.rank.map { "\($0). " } ?? "")\(entry.nameAsListed)")
              Text("Left \((entry.leftOn ?? .now).formatted(date: .abbreviated, time: .omitted))")
                .font(.caption).foregroundStyle(.secondary)
            }
          }
        }
      }
    }
  }

  private var mapPane: some View {
    Map(position: $mapCamera, selection: $mapSelection) {
      ForEach(visibleRows) { row in
        Annotation(row.place.name, coordinate: CLLocationCoordinate2D(latitude: row.place.latitude, longitude: row.place.longitude), anchor: .bottom) {
          Group {
            if let rank = row.entry.rank {
              Text(String(rank)).font(.caption.weight(.bold))
            } else {
              Image(systemName: row.place.kind.symbol).font(.title3)
            }
          }
            .foregroundStyle(.white)
            .padding(row.entry.rank == nil ? 9 : 7)
            .background(pinColor(row.pinStyle), in: Circle())
            .opacity(isOutOfSeason(row.place) ? 0.5 : 1)
        }
        .tag(row.place.id)
      }
    }
    .overlay {
      if visibleRows.isEmpty { ContentUnavailableView("No places to map", systemImage: "map") }
    }
  }

  private func pinColor(_ style: PlaceListProjection.PinStyle) -> Color {
    switch style { case .been: .green; case .notYet: .accentColor; case .notForUs: .gray }
  }

  private func isOutOfSeason(_ place: Place) -> Bool {
    switch PlaceSeason.resolve(place.when, today: dateNow) {
    case .outOfSeason, .ended: true
    case .always, .inSeason: false
    }
  }

  private func openListAfterPlaceDetail(_ id: UUID) {
    router.openList(id)
  }

  private func beginBeen(_ place: Place) {
    let authorID = UUID(uuidString: currentPersonIDString)
    Task {
      do {
        try await model.markBeen(placeID: place.id, authorID: authorID)
        model.show(.been(place))
      } catch { model.show(.error(error.localizedDescription)) }
    }
  }

  private func recordBeen(_ place: Place, verdict: Verdict?, visitDay: Date? = nil, meal: Meal? = nil) {
    let authorID = UUID(uuidString: currentPersonIDString)
    Task {
      do {
        try await model.recordBeen(placeID: place.id, verdict: verdict, visitDay: visitDay, meal: meal, authorID: authorID)
        model.show(nil)
      } catch { model.show(.error(error.localizedDescription)) }
    }
  }
}

private struct PlaceListRow: View {
  let row: PlaceListProjection.Row
  let onBeen: () -> Void
  let listBadge: String?
  var body: some View {
    HStack(spacing: 10) {
      NavigationLink(destination: PlaceDetailView(place: row.place)) {
        HStack(spacing: 10) {
          Text(row.entry.rank.map(String.init) ?? "—").font(.caption.monospacedDigit()).frame(width: 34, alignment: .trailing)
          VStack(alignment: .leading, spacing: 3) {
            Text(row.entry.nameAsListed).font(.headline)
            if let details = row.entry.detailsAsListed { Text(details).font(.caption).foregroundStyle(.secondary) }
            if let listBadge { Text(listBadge).font(.caption).foregroundStyle(.secondary) }
            if let verdict = verdictText(row.place.standing) { Text(verdict).font(.caption).foregroundStyle(.secondary) }
          }
        }
      }
      Spacer()
      switch row.place.standing {
      case .tried: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
      case .notForUs: Text("Not for us").font(.caption).foregroundStyle(.secondary)
      case .toTry: Button(action: onBeen) { Image(systemName: "circle").font(.title3) }.buttonStyle(.plain).accessibilityLabel("Been")
      }
    }
  }

  private func verdictText(_ standing: PlaceStanding) -> String? {
    if case let .tried(verdict?) = standing {
      switch verdict { case .ourPlace: "Our place"; case .wouldReturn: "Would return"; case .onceWasEnough: "Once was enough" }
    } else { nil }
  }
}

private enum ListDetailMode: String, CaseIterable {
  case list
  case map
  var title: String { rawValue.capitalized }
}

private struct BeenSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var verdict: Verdict?
  @State private var logsVisit = false
  @State private var visitDay = Date.now
  @State private var meal: Meal?
  let place: Place
  let save: (Verdict?, Date?, Meal?) -> Void
  var body: some View {
    NavigationStack {
      Form {
        Section("Been") {
          Text(place.name)
          Picker("Verdict", selection: $verdict) {
            Text("Decide later").tag(Verdict?.none)
            ForEach(Verdict.allCases, id: \.self) { value in Text(verdictTitle(value)).tag(Verdict?.some(value)) }
          }
          Toggle("Log a visit", isOn: $logsVisit)
          if logsVisit {
            DatePicker("Day", selection: $visitDay, displayedComponents: .date)
            Picker("Meal", selection: $meal) {
              Text("Any time").tag(Meal?.none)
              ForEach(Meal.allCases, id: \.self) { value in Text(value.title).tag(Meal?.some(value)) }
            }
          }
        }
      }
      .navigationTitle("Been")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Later") { save(nil, nil, nil) } }
        ToolbarItem(placement: .confirmationAction) { Button("Save") { save(verdict, logsVisit ? visitDay : nil, logsVisit ? meal : nil) } }
      }
    }
  }
  private func verdictTitle(_ value: Verdict) -> String {
    switch value { case .ourPlace: "Our place"; case .wouldReturn: "Would return"; case .onceWasEnough: "Once was enough" }
  }
}

private enum ListPlaceFilter: String, CaseIterable, Identifiable {
  case all
  case notYet
  var id: Self { self }
  var title: String { self == .all ? "All" : "Not yet" }
}
