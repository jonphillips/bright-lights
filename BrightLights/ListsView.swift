import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import MapKit
import Sharing
import SQLiteData
import SwiftUI

struct ListsView: View {
  @Environment(AppRouter.self) private var router
  @Environment(BrowserModel.self) private var browserModel
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @FetchAll(PlaceList.order(by: \.title)) private var lists: [PlaceList]
  @FetchAll private var entries: [PlaceListEntry]
  @FetchAll private var places: [Place]
  @FetchAll private var lenses: [PlaceLens]
  @FetchAll private var shelves: [PlaceLensShelf]
  @FetchAll private var facets: [PlaceFacet]
  @FetchAll private var labels: [PlaceLabel]
  @FetchAll private var assignments: [PlaceLabelAssignment]
  @FetchAll(PlaceImageCoverProjection.query) private var imageRows: [PlaceImageCoverRow]
  @Shared(.currentPersonID) private var currentPersonIDString = ""
  @State private var model = ListsModel()
  @State private var renameTitle = ""
  @State private var renamePublisher = ""
  @State private var renameShortName = ""
  @State private var lensModel = LensModel()
  @State private var newLensPresented = false
  @State private var renameLensName = ""
  @Binding var path: [ListsRoute]

  init(path: Binding<[ListsRoute]>) { _path = path }

  var body: some View {
    let visibleLists = PlaceListSurvivors.uniqueLists(lists)
      .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    let entriesByList = PlaceListSurvivors.entriesBySurvivor(lists: lists, entries: entries)
    let visibleLenses = lenses.sorted { $0.position == $1.position ? $0.createdAt < $1.createdAt : $0.position < $1.position }
    let context = placeQueryContext
    let covers = PlaceImageCoverProjection.make(imageRows)
    return List {
      Section("Lists") {
      if visibleLists.isEmpty { ContentUnavailableView("No lists yet", systemImage: "list.number", description: Text("Open a page in Capture and choose Import as list.")) }
      LazyVGrid(columns: galleryColumns, alignment: .leading, spacing: 12) {
      ForEach(visibleLists) { list in
        NavigationLink(value: ListsRoute.list(list.id)) {
          let rows = entriesByList[list.id, default: []]
          let projection = PlaceListProjection(entries: rows, places: places)
          VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 3) {
              let coverIDs = PlaceMosaic.coverIDs(places: projection.rows.map(\.place), coverIDsByPlaceID: covers.mapValues(\.id))
              ForEach(coverIDs, id: \.self) { coverID in
                PlaceImageThumbnail(cover: covers.values.first(where: { $0.id == coverID }), symbol: "fork.knife")
                  .frame(maxWidth: .infinity).frame(height: 76)
              }
              if coverIDs.isEmpty { Image(systemName: projection.rows.first?.place.kind.symbol ?? "list.number").frame(maxWidth: .infinity).frame(height: 76) }
            }
            HStack(spacing: 10) {
              ZStack {
                Circle().stroke(.quaternary, lineWidth: 5)
                Circle().trim(from: 0, to: projection.score.total == 0 ? 0 : min(1, Double(projection.score.been) / Double(projection.score.total)))
                  .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                Text("\(projection.score.been)").font(.caption.weight(.semibold))
              }.frame(width: 36, height: 36)
              VStack(alignment: .leading) {
                Text(list.title).font(.headline)
                let publisher = list.publisher?.trimmingCharacters(in: .whitespacesAndNewlines)
                Text("\(projection.score.been) of \(projection.score.total)" + (publisher.map { $0.isEmpty ? "" : " · \($0)" } ?? ""))
                  .font(.caption).foregroundStyle(.secondary)
              }
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading).padding(10)
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
          .contentShape(Rectangle())
        }
        .contextMenu {
          Button("Rename") {
            renameTitle = list.title; renamePublisher = list.publisher ?? ""
            renameShortName = PlaceListShortName.value(for: list); model.show(.rename(list))
          }
          Button("Open page", systemImage: "safari") {
            if let url = URL(string: list.pageURL) { router.capture(url) }
          }
          Button("Add list photos", systemImage: "photo") { router.captureListPhotos(list) }
            .disabled(browserModel.isFetchingListPhotos)
          Button("Label places…", systemImage: "tag") { model.show(.labelPlaces(list)) }
          Button("Delete list", systemImage: "trash", role: .destructive) { model.show(.delete(list)) }
        }
      }
      }
      }
      Section("Lenses") {
        if visibleLenses.isEmpty {
          HStack { Image(systemName: "line.3.horizontal.decrease.circle"); VStack(alignment: .leading) { Text("Make a lens").font(.headline); Text("A saved way of browsing, like Chinese takeout").font(.caption).foregroundStyle(.secondary) }; Spacer(); Button("New lens") { newLensPresented = true } }
        }
        LazyVGrid(columns: galleryColumns, alignment: .leading, spacing: 12) {
        ForEach(visibleLenses) { lens in
          let evaluation = PlaceLensEvaluation(lens: lens, shelves: shelves.filter { $0.lensID == lens.id }, places: places, context: context)
          PlaceLensGalleryCard(lens: lens, evaluation: evaluation, covers: covers, context: context,
            rename: { renameLensName = lens.name; lensModel.show(.rename(lens)) },
            delete: { lensModel.show(.delete(lens)) })
          .listRowSeparator(.hidden)
        }
        }
      }
    }
    .navigationTitle("Lists")
    .toolbar { ToolbarItem(placement: .primaryAction) { Button("New lens", systemImage: "plus") { newLensPresented = true } } }
    .sheet(isPresented: $newLensPresented) {
      NewLensSheet { lens in newLensPresented = false; path = [.editLens(lens.id)] }
    }
    .sheet(item: Binding(get: {
      if case let .labelPlaces(list) = model.destination { list } else { nil }
    }, set: { if $0 == nil { model.show(nil) } })) { list in
      NavigationStack { ListLabelingSheet(list: list, authorID: UUID(uuidString: currentPersonIDString)) }
    }
    .navigationDestination(for: ListsRoute.self) { route in
      switch route {
      case let .list(listID):
        if let list = visibleLists.first(where: { $0.id == listID }) { PlaceListDetailView(list: list) }
        else { ContentUnavailableView("List unavailable", systemImage: "list.number") }
      case let .lens(lensID):
        PlaceLensDetailView(lensID: lensID) { target in path.append(.lensShelf(lensID, target)) }
      case let .editLens(lensID):
        PlaceLensDetailView(lensID: lensID, startsEditing: true) { target in path.append(.lensShelf(lensID, target)) }
      case let .lensShelf(lensID, target):
        LensShelfPlacesView(lensID: lensID, target: target)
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
    .alert("Rename lens", isPresented: Binding(get: { if case .rename = lensModel.destination { true } else { false } }, set: { if !$0 { lensModel.show(nil) } })) {
      TextField("Name", text: $renameLensName)
      Button("Save") { if case let .rename(lens) = lensModel.destination { Task { try? await lensModel.rename(id: lens.id, name: renameLensName); lensModel.show(nil) } } }
      Button("Cancel", role: .cancel) { lensModel.show(nil) }
    }
    .confirmationDialog("Delete this lens?", isPresented: Binding(get: { if case .delete = lensModel.destination { true } else { false } }, set: { if !$0 { lensModel.show(nil) } }), titleVisibility: .visible) {
      Button("Delete lens", role: .destructive) { if case let .delete(lens) = lensModel.destination { Task { try? await lensModel.delete(id: lens.id); lensModel.show(nil) } } }
      Button("Cancel", role: .cancel) { lensModel.show(nil) }
    }
    .alert("Couldn't update list", isPresented: Binding(get: { if case .error = model.destination { true } else { false } }, set: { if !$0 { model.show(nil) } })) {
      Button("OK", role: .cancel) { model.show(nil) }
    } message: { if case let .error(message) = model.destination { Text(message) } }
  }

  private var placeQueryContext: PlaceQueryContext {
    let householdID = places.first?.householdID ?? lists.first?.householdID
    let vocabulary = householdID.map { PlaceVocabulary.make(householdID: $0, facets: facets, labels: labels, assignments: assignments) } ?? .empty
    return PlaceQueryContext(vocabulary: vocabulary,
      labelIDs: Dictionary(grouping: assignments, by: \.placeID).mapValues { Set($0.map(\.labelID)) },
      memberships: PlaceListMembershipProjection.make(lists: lists, entries: entries), lists: lists)
  }

  private var galleryColumns: [GridItem] {
    horizontalSizeClass == .compact ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 280), alignment: .top)]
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
  @FetchAll private var allEntries: [PlaceListEntry]
  @FetchAll private var allLists: [PlaceList]
  @FetchAll private var places: [Place]
  @FetchAll(PlaceImageCoverProjection.query) private var placeImageRows: [PlaceImageCoverRow]
  @State private var model = ListsModel()
  @Shared(.currentPersonID) private var currentPersonIDString
  @Dependency(\.date.now) private var dateNow
  @State private var selectedFilter = ListPlaceFilter.all
  @Shared(.appStorage("brightLightsPlaceOpenFilter")) private var openFilterRaw = ""
  @State private var mapSelection: MapSelection<Place.ID>?
  @Shared(.appStorage("brightLightsListMapMode")) private var compactMode = ListDetailMode.list
  @State private var mapCamera: MapCameraPosition = .region(MKCoordinateRegion(
    center: CLLocationCoordinate2D(latitude: 40.72, longitude: -73.96),
    span: MKCoordinateSpan(latitudeDelta: 0.22, longitudeDelta: 0.22)
  ))
  let list: PlaceList

  private var openDay: PlaceFilter.OpenDay? {
    openFilterRaw.isEmpty ? nil : PlaceFilter.OpenDay(storedValue: openFilterRaw)
  }
  private var openFilterTitle: String { openDay.map { "Open · \($0.title)" } ?? "Open" }
  private var placeImageCovers: [UUID: PlaceImageCover] {
    PlaceImageCoverProjection.make(placeImageRows)
  }

  var body: some View {
    let entries = PlaceListSurvivors.entriesBySurvivor(lists: allLists, entries: allEntries)
    let projection = PlaceListProjection(entries: entries[list.id, default: []], places: places)
    let filteredRows = selectedFilter == .all ? projection.rows : projection.notYetRows
    let filter = PlaceFilter(today: dateNow, open: openDay)
    let visibleRows = filteredRows.filter { filter.passesOpenDay($0.place) }
    return VStack(spacing: 0) {
      if horizontalSizeClass == .compact {
        Picker("List view", selection: Binding($compactMode)) {
          ForEach(ListDetailMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
        }.pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 8)
        if compactMode == .map { mapPane(visibleRows: visibleRows) }
        else { listPane(projection: projection, visibleRows: visibleRows) }
      } else {
        HStack(spacing: 0) {
          listPane(projection: projection, visibleRows: visibleRows).frame(minWidth: 320, idealWidth: 390, maxWidth: 480)
          Divider()
          mapPane(visibleRows: visibleRows)
        }
      }
    }
    .navigationTitle(list.title)
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Menu {
          Button("Label places…", systemImage: "tag") { model.show(.labelPlaces(list)) }
        } label: { Label("List", systemImage: "ellipsis.circle") }
      }
    }
    .sheet(item: Binding(get: {
      if case let .labelPlaces(list) = model.destination { list } else { nil }
    }, set: { if $0 == nil { model.show(nil) } })) { list in
      NavigationStack { ListLabelingSheet(list: list, authorID: UUID(uuidString: currentPersonIDString)) }
    }
    .sheet(item: Binding(get: { if case let .openPlace(place) = model.destination { place } else { nil } },
      set: { if $0 == nil { model.show(nil) } })) { place in NavigationStack { PlaceDetailView(place: place) } }
    .sheet(item: Binding(get: { if case let .been(place) = model.destination { place } else { nil } },
      set: { if $0 == nil { model.show(nil) } })) { place in
      BeenSheet(place: place) { verdict, day, meal in recordBeen(place, verdict: verdict, visitDay: day, meal: meal) }
    }
    .alert("Couldn't update place", isPresented: Binding(get: { if case .error = model.destination { true } else { false } }, set: { if !$0 { model.show(nil) } })) {
      Button("OK", role: .cancel) { model.show(nil) }
    } message: { if case let .error(message) = model.destination { Text(message) } }
    .onChange(of: mapSelection) { _, selection in
      guard let selection else { return }
      if let id = selection.value, visibleRows.contains(where: { $0.place.id == id }) {
        model.show(.card(id, .pin))
      }
      mapSelection = nil
    }
  }

  private func listPane(projection: PlaceListProjection, visibleRows: [PlaceListProjection.Row]) -> some View {
    List {
      Section {
        Text("\(projection.score.been) of \(projection.score.total) · \(projection.score.ourPlaces) our places · \(projection.score.notForUs) not for us")
          .font(.subheadline.weight(.medium))
        HStack {
          Picker("Show", selection: $selectedFilter) {
            ForEach(ListPlaceFilter.allCases) { filter in Text(filter.title).tag(filter) }
          }.pickerStyle(.segmented)
          Menu(openFilterTitle) {
            Button("Any") { $openFilterRaw.withLock { $0 = "" } }
            Button("Today") { $openFilterRaw.withLock { $0 = "today" } }
            Divider()
            ForEach(PlaceFilter.OpenDay.weekdays, id: \.storedValue) { day in
              Button(day.title) { $openFilterRaw.withLock { $0 = day.storedValue } }
            }
          }
          .fixedSize()
        }
      }
      Section {
        let covers = placeImageCovers
        ForEach(visibleRows) { row in
          PlaceListRow(row: row, cover: covers[row.place.id], openDay: openDay, today: dateNow,
            onOpen: { model.show(.card(row.place.id, .row)) }, onBeen: { beginBeen(row.place) })
            .popover(item: cardDestination(for: row.place.id, anchor: .row)) { destination in
              card(for: destination, visibleRows: visibleRows)
            }
            .contentShape(Rectangle())
            .contextMenu {
              Button("Open place") { model.show(.openPlace(row.place)) }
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

  private func mapPane(visibleRows: [PlaceListProjection.Row]) -> some View {
    Map(position: $mapCamera, selection: $mapSelection) {
      ForEach(visibleRows) { row in
        let coordinate = CLLocationCoordinate2D(latitude: row.place.latitude, longitude: row.place.longitude)
        if case let .card(selectedID, _) = model.destination, selectedID == row.place.id {
          Annotation(row.place.name, coordinate: coordinate, anchor: .bottom) {
            Button { model.show(.card(row.place.id, .pin)) } label: {
              pin(row).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(item: cardDestination(for: row.place.id, anchor: .pin)) { destination in
              card(for: destination, visibleRows: visibleRows)
            }
          }
          .annotationTitles(.hidden)
          .tint(pinTint(row))
        } else {
          Group {
            switch row.pinGlyph {
            case let .rank(rank): Marker(row.place.name, monogram: Text(String(rank)), coordinate: coordinate)
            case let .symbol(symbol): Marker(row.place.name, systemImage: symbol, coordinate: coordinate)
            }
          }
          .tint(pinTint(row))
          .tag(MapSelection(row.place.id))
        }
      }
    }
    .overlay {
      if visibleRows.isEmpty { ContentUnavailableView("No places to map", systemImage: "map") }
    }
  }

  private func cardDestination(for placeID: UUID, anchor: PlaceCardAnchor) -> Binding<ListsModel.Destination?> {
    Binding(get: {
      if case let .card(id, currentAnchor) = model.destination, id == placeID, currentAnchor == anchor {
        model.destination
      } else { nil }
    }, set: { if $0 == nil { model.show(nil) } })
  }

  @ViewBuilder
  private func card(for destination: ListsModel.Destination, visibleRows: [PlaceListProjection.Row]) -> some View {
    if case let .card(id, _) = destination, let row = visibleRows.first(where: { $0.place.id == id }) {
      let linked = allEntries.filter { $0.placeID == id }.compactMap { entry in
        allLists.first(where: { $0.id == entry.listID }).map { PlaceCardListEntry(entry: entry, list: $0) }
      }
      PlaceCard(place: row.place, content: PlaceCardContent(place: row.place, entries: linked, listContext: list.id, today: dateNow),
        cover: placeImageCovers[id]) { model.show(.openPlace(row.place)) }
    }
  }

  private func pin(_ row: PlaceListProjection.Row) -> some View {
    VStack(spacing: -5) {
      Group {
        switch row.pinGlyph {
        case let .rank(rank): Text(String(rank)).font(.caption.weight(.bold))
        case let .symbol(symbol): Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
        }
      }
      .foregroundStyle(.white).frame(width: 34, height: 34).background(pinTint(row), in: Circle())
      Image(systemName: "triangle.fill").font(.system(size: 10)).rotationEffect(.degrees(180)).foregroundStyle(pinTint(row))
    }
    .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
  }

  private func pinTint(_ row: PlaceListProjection.Row) -> Color {
    let base: Color = switch row.pinStyle { case .been: .green; case .notYet: .accentColor; case .notForUs: .gray }
    switch PlaceSeason.resolve(row.place.when, today: dateNow) {
    case .outOfSeason, .ended: return base.opacity(0.5)
    case .always, .inSeason: return base
    }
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
  let cover: PlaceImageCover?
  let openDay: PlaceFilter.OpenDay?
  let today: Date
  let onOpen: () -> Void
  let onBeen: () -> Void
  var body: some View {
    HStack(spacing: 10) {
      Button(action: onOpen) {
        HStack(spacing: 10) {
          Text(row.entry.rank.map(String.init) ?? "—").font(.caption.monospacedDigit()).frame(width: 34, alignment: .trailing)
          PlaceImageThumbnail(cover: cover, symbol: row.place.kind.symbol)
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
              Text(row.entry.nameAsListed).font(.headline)
              if let rating = row.entry.ratingAsListed {
                Text("· \(rating)").font(.subheadline).foregroundStyle(.secondary)
              }
            }
            .accessibilityLabel(PlaceListRowText.nameAndRating(name: row.entry.nameAsListed, rating: row.entry.ratingAsListed))
            if let details = row.entry.detailsAsListed { Text(details).font(.caption).foregroundStyle(.secondary) }
            if let verdict = verdictText(row.place.standing) { Text(verdict).font(.caption).foregroundStyle(.secondary) }
            if let facts = PlaceFactsSummary.make(row.place.facts) { Text(facts).font(.caption).foregroundStyle(.secondary) }
            if row.place.facts.businessStatus == .closed {
              Text("Closed for good").font(.caption).foregroundStyle(.secondary)
            } else if PlaceFilter(today: today, open: openDay).hasUnknownHours(for: row.place) {
              Text("Hours unknown").font(.caption).foregroundStyle(.secondary)
            } else if let hours = PlaceFactsSummary.hoursLine(row.place.facts, hours: row.place.hours, today: today) {
              Text(hours).font(.caption).foregroundStyle(.secondary)
            }
          }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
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

enum ListPlaceFilter: String, CaseIterable, Identifiable {
  case all
  case notYet
  var id: Self { self }
  var title: String { self == .all ? "All" : "Not yet" }
}
