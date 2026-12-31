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
  @State private var renameLensName = ""
  @Binding var path: [ListsRoute]

  init(path: Binding<[ListsRoute]>) { _path = path }

  var body: some View {
    #if DEBUG
      let _ = ResponsivenessWorkload.current.map { _ in Self._logChanges() }
    #endif
    galleryContent
    .navigationTitle("Lists")
    .toolbar { newLensToolbar }
    .sheet(item: newLensSheetBinding, content: newLensSheetContent)
    .sheet(item: Binding(get: {
      if case let .labelPlaces(list) = model.destination { list } else { nil }
    }, set: { if $0 == nil { model.show(nil) } })) { list in
      NavigationStack { ListLabelingSheet(list: list, authorID: UUID(uuidString: currentPersonIDString)) }
    }
    .navigationDestination(for: ListsRoute.self, destination: listsDestination)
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
      Button("Save") { if case let .rename(lens) = lensModel.destination { Task { await renameLens(lens, name: renameLensName) } } }
      Button("Cancel", role: .cancel) { lensModel.show(nil) }
    }
    .confirmationDialog("Delete this lens?", isPresented: Binding(get: { if case .delete = lensModel.destination { true } else { false } }, set: { if !$0 { lensModel.show(nil) } }), titleVisibility: .visible) {
      Button("Delete lens", role: .destructive) { if case let .delete(lens) = lensModel.destination { Task { await deleteLens(lens) } } }
      Button("Cancel", role: .cancel) { lensModel.show(nil) }
    }
    .alert("Couldn't update list", isPresented: Binding(get: { if case .error = model.destination { true } else { false } }, set: { if !$0 { model.show(nil) } })) {
      Button("OK", role: .cancel) { model.show(nil) }
    } message: { if case let .error(message) = model.destination { Text(message) } }
    .alert("Couldn't create or update lens", isPresented: Binding(get: { if case .error = lensModel.destination { true } else { false } }, set: { if !$0 { lensModel.show(nil) } })) {
      Button("OK", role: .cancel) { lensModel.show(nil) }
    } message: { if case let .error(message) = lensModel.destination { Text(message) } }
  }

  private var visibleLists: [PlaceList] {
    PlaceListSurvivors.uniqueLists(lists).sorted { NameOrder.areInIncreasingOrder($0.title, $1.title) }
  }

  private var entriesByList: [UUID: [PlaceListEntry]] {
    PlaceListSurvivors.entriesBySurvivor(lists: lists, entries: entries)
  }

  private var visibleLenses: [PlaceLens] { PlaceLensOperations.ordered(lenses) }

  private var tally: [PlaceListTally.Row] {
    PlaceListTally.make(lists: lists, entries: entries, places: places)
  }

  @ViewBuilder private func listsDestination(_ route: ListsRoute) -> some View {
    switch route {
    case let .list(id): listDestination(id: id)
    case .severalLists:
      let rows = tally
      let places = rows.map(\.place)
      PlaceListDetailView(list: nil, scopedPlaces: places, scopedTitle: "On several lists",
        scopedScore: PlaceListScore(places: places), scopedLines: Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.line) }))
    case let .lens(id, startsInEditMode):
      PlaceLensDetailView(lensID: id, startsInEditMode: startsInEditMode) { target in path.append(.lensShelf(id, target)) }
    case let .lensShelf(id, target): lensShelfDestination(id: id, target: target)
    }
  }

  @ViewBuilder private func listDestination(id: UUID) -> some View {
    if let list = visibleLists.first(where: { $0.id == id }) { PlaceListDetailView(list: list) }
    else { ContentUnavailableView("List unavailable", systemImage: "list.number") }
  }

  @ViewBuilder private func lensShelfDestination(id: UUID, target: LensShelfRoute) -> some View {
    if let lens = visibleLenses.first(where: { $0.id == id }) {
      let evaluation = PlaceLensEvaluation(lens: lens, shelves: shelves.filter { $0.lensID == id }, places: places, context: placeQueryContext)
      let selectedPlaces = shelfPlaces(target, evaluation: evaluation)
      PlaceListDetailView(list: nil, scopedPlaces: selectedPlaces, scopedTitle: shelfTitle(target, evaluation: evaluation), scopedScore: PlaceListScore(places: selectedPlaces))
    } else { ContentUnavailableView("Shelf unavailable", systemImage: "rectangle.stack") }
  }

  private var galleryContent: some View {
    let covers = PlaceImageCoverProjection.make(imageRows)
    let tallyPlaces = tally.map(\.place)
    return ScrollView {
      LazyVStack(alignment: .leading, spacing: 24) {
        Section {
          if visibleLists.isEmpty {
            ContentUnavailableView("No lists yet", systemImage: "list.number",
              description: Text("Open a page in Capture and choose Import as list."))
          }
          LazyVGrid(columns: galleryColumns, alignment: .leading, spacing: 12) {
            if !tallyPlaces.isEmpty {
              let score = PlaceListScore(places: tallyPlaces)
              NavigationLink(value: ListsRoute.severalLists) {
                GalleryCard(title: "On several lists", score: score, places: tallyPlaces, covers: covers)
              }
              .buttonStyle(.plain)
              .accessibilityIdentifier("several-lists-card")
            }
            ForEach(visibleLists) { list in
              listGalleryCard(list, entries: entriesByList[list.id, default: []], covers: covers)
            }
          }
        }
        Section {
          if visibleLenses.isEmpty {
            HStack {
              Image(systemName: "line.3.horizontal.decrease.circle")
              VStack(alignment: .leading) {
                Text("Make a lens").font(.headline)
                Text("A saved way of browsing, like Chinese takeout").font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              Button("New lens") { lensModel.newLensButtonTapped() }
            }
          }
          LazyVGrid(columns: galleryColumns, alignment: .leading, spacing: 12) {
            ForEach(visibleLenses) { lens in lensGalleryCard(lens) }
          }
        } header: {
          Text("Lenses").font(.title2.weight(.semibold))
        }
      }
      .padding()
    }
  }

  @ToolbarContentBuilder private var newLensToolbar: some ToolbarContent {
    ToolbarItem(placement: .primaryAction) {
      Button("New lens", systemImage: "plus", action: lensModel.newLensButtonTapped)
    }
  }

  private var newLensSheetBinding: Binding<LensModel.Destination?> {
    Binding<LensModel.Destination?>(
      get: { if case .newLens = lensModel.destination { .newLens } else { nil } },
      set: { value in if value == nil { lensModel.show(nil) } }
    )
  }

  private func newLensSheetContent(_ destination: LensModel.Destination) -> some View {
    NewLensSheet(model: lensModel) { lens in path = [.lens(lens.id, startsInEditMode: true)] }
  }

  private func listGalleryCard(_ list: PlaceList, entries: [PlaceListEntry], covers: [UUID: PlaceImageCover]) -> some View {
    let projection = PlaceListProjection(entries: entries, places: places)
    let publisher = list.publisher?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return NavigationLink(value: ListsRoute.list(list.id)) {
      GalleryCard(title: list.title, detail: publisher.isEmpty ? nil : publisher, publisherIcon: list.publisherIcon,
        score: projection.score, places: projection.rows.map(\.place), covers: covers)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("list-gallery-\(list.id)")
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

  private func lensGalleryCard(_ lens: PlaceLens) -> some View {
    let context = placeQueryContext
    let covers = PlaceImageCoverProjection.make(imageRows)
    let lensShelves = shelves.filter { $0.lensID == lens.id }
    let evaluation = PlaceLensEvaluation(lens: lens, shelves: lensShelves, places: places, context: context)
    return PlaceLensGalleryCard(lens: lens, evaluation: evaluation, covers: covers, context: context,
      rename: { renameLensName = lens.name; lensModel.show(.rename(lens)) },
      delete: { lensModel.show(.delete(lens)) })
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

  private func shelfPlaces(_ target: LensShelfRoute, evaluation: PlaceLensEvaluation) -> [Place] {
    switch target {
    case let .shelf(id):
      guard let state = evaluation.shelves.first(where: { $0.id == id })?.state, case let .places(rows) = state else { return [] }
      return rows
    case .remainder: return evaluation.remainder
    }
  }

  private func shelfTitle(_ target: LensShelfRoute, evaluation: PlaceLensEvaluation) -> String {
    switch target {
    case let .shelf(id): evaluation.shelves.first(where: { $0.id == id })?.title ?? "Shelf"
    case .remainder: "Everything else"
    }
  }

  private func renameLens(_ lens: PlaceLens, name: String) async {
    do { try await lensModel.rename(id: lens.id, name: name); lensModel.show(nil) }
    catch { lensModel.show(.error(error.localizedDescription)) }
  }

  private func deleteLens(_ lens: PlaceLens) async {
    do { try await lensModel.delete(id: lens.id); lensModel.show(nil) }
    catch { lensModel.show(.error(error.localizedDescription)) }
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

struct PublisherIcon: View {
  let data: Data

  var body: some View {
    if let image = BrightLightsImage.image(data: data) {
      image.resizable().scaledToFit()
        .frame(width: 20, height: 20)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .accessibilityHidden(true)
    }
  }
}

struct GalleryCard: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let title: String
  var detail: String? = nil
  var publisherIcon: Data? = nil
  let score: PlaceListScore
  let places: [Place]
  let covers: [UUID: PlaceImageCover]
  var fallbackSymbol = "list.number"

  private var count: String { "\(score.been) of \(score.total)" }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      GalleryMosaic(places: places, covers: covers, fallbackSymbol: fallbackSymbol)
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .top, spacing: 8) {
          if dynamicTypeSize.isAccessibilitySize {
            Text(title).font(.headline).foregroundStyle(.primary)
              .frame(maxWidth: .infinity, alignment: .leading)
          } else {
            Text(title).font(.headline).foregroundStyle(.primary)
              .lineLimit(2, reservesSpace: true)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          PlaceScoreRing(score: score, diameter: 38)
        }
        HStack(spacing: 4) {
          if let publisherIcon { PublisherIcon(data: publisherIcon) }
          if let detail {
            Text(detail).lineLimit(1)
            Text("·").fixedSize()
          }
          Text(count).fixedSize()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(minHeight: 20, alignment: .leading)
      }
      .padding(12)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(.regularMaterial)
    .clipShape(RoundedRectangle(cornerRadius: 14))
    .contentShape(RoundedRectangle(cornerRadius: 14))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(([title] + (detail.map { [$0] } ?? []) + ["\(count) been"]).joined(separator: ", ")))
  }
}

struct GalleryMosaic: View {
  let places: [Place]
  let covers: [UUID: PlaceImageCover]
  let fallbackSymbol: String

  private var coverIDs: [UUID] {
    PlaceMosaic.coverIDs(places: places, coverIDsByPlaceID: covers.mapValues(\.id))
  }

  var body: some View {
    GeometryReader { geometry in
      let images = coverIDs.compactMap { id -> (id: UUID, image: Image)? in
        guard let cover = covers.values.first(where: { $0.id == id }),
          let image = BrightLightsImage.image(data: cover.thumbnail)
        else { return nil }
        return (id, image)
      }
      let frames = PlaceMosaic.frames(count: images.count, size: geometry.size)
      if images.isEmpty {
        Image(systemName: places.first?.kind.symbol ?? fallbackSymbol)
          .font(.largeTitle)
          .foregroundStyle(.secondary)
          .frame(width: geometry.size.width, height: geometry.size.height)
          .background(.quaternary)
      } else {
        ZStack(alignment: .topLeading) {
          ForEach(Array(zip(images, frames)), id: \.0.id) { item, frame in
            item.image.resizable().scaledToFill()
              .frame(width: frame.width, height: frame.height)
              .clipped()
              .contentShape(Rectangle())
              .position(x: frame.midX, y: frame.midY)
          }
        }
      }
    }
    .aspectRatio(1.5, contentMode: .fit)
    .clipped()
    .accessibilityHidden(true)
  }
}

struct PlaceScoreRing: View {
  let score: PlaceListScore
  let diameter: CGFloat
  private var progress: Double { score.total == 0 ? 0 : min(1, Double(score.been) / Double(score.total)) }

  var body: some View {
    ZStack {
      Circle().stroke(.quaternary, lineWidth: 5)
      Circle().trim(from: 0, to: progress)
        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
      Text("\(score.been)").font(.caption.weight(.semibold))
    }.frame(width: diameter, height: diameter)
  }
}

private struct PlaceListDetailView: View {
  @Environment(AppRouter.self) private var router
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @FetchAll private var allEntries: [PlaceListEntry]
  @FetchAll private var allLists: [PlaceList]
  @FetchAll private var places: [Place]
  @FetchAll(PlaceImageCoverProjection.query) private var placeImageRows: [PlaceImageCoverRow]
  @State private var model = ListsModel()
  @Shared(.currentPersonID) private var currentPersonIDString
  @Dependency(\.date.now) private var dateNow
  @FetchAll private var everyPlace: [Place]
  @State private var showingAddPlace = false
  @State private var pendingAddPlace: Place?
  @State private var selectedAddPlace: Place?
  @State private var selectedFilter = ListPlaceFilter.all
  @State private var pendingOpenListID: UUID?
  @Shared(.appStorage("brightLightsPlaceOpenFilter")) private var openFilterRaw = ""
  @Shared(.appStorage("brightLightsListMapMode")) private var compactMode = ListDetailMode.list
  @State private var mapCamera: MapCameraPosition = .region(MKCoordinateRegion(
    center: CLLocationCoordinate2D(latitude: 40.72, longitude: -73.96),
    span: MKCoordinateSpan(latitudeDelta: 0.22, longitudeDelta: 0.22)
  ))
  let list: PlaceList?
  var scopedPlaces: [Place]? = nil
  var scopedTitle: String? = nil
  var scopedScore: PlaceListScore? = nil
  var scopedLines: [Place.ID: String]? = nil
  private var openDay: PlaceFilter.OpenDay? {
    openFilterRaw.isEmpty ? nil : PlaceFilter.OpenDay(storedValue: openFilterRaw)
  }
  private var openFilterTitle: String { openDay.map { "Open · \($0.title)" } ?? "Open" }
  private var listRatings: [String] {
    guard let list else { return [] }
    return PlaceListSurvivors.entriesBySurvivor(lists: allLists, entries: allEntries)[list.id, default: []]
      .filter { $0.leftOn == nil }.compactMap(\.ratingAsListed)
  }
  private var columnTitle: Bool {
    #if os(iOS)
      horizontalSizeClass == .regular && UIDevice.current.userInterfaceIdiom == .pad
    #else
      false
    #endif
  }
  private var placeImageCovers: [UUID: PlaceImageCover] {
    PlaceImageCoverProjection.make(placeImageRows)
  }

  var body: some View {
    let entries = PlaceListSurvivors.entriesBySurvivor(lists: allLists, entries: allEntries)
    let projection = PlaceListProjection(entries: list.map { entries[$0.id, default: []] } ?? [], places: places,
      coverage: list?.coverage)
    let rows: [PlaceDetailRow] = if let scopedPlaces {
      scopedPlaces.map { PlaceDetailRow(id: $0.id, entry: nil, place: $0, coverage: nil, listsLine: scopedLines?[$0.id]) }
    } else {
      projection.rows.map { PlaceDetailRow(id: $0.id, entry: $0.entry, place: $0.place, coverage: list?.coverage) }
    }
    let filteredRows = selectedFilter == .all ? rows : rows.filter { if case .toTry = $0.place.standing { true } else { false } }
    let filter = PlaceFilter(today: dateNow, open: openDay)
    let visibleRows = filteredRows.filter { filter.passesOpenDay($0.place) }
    return PlaceMapSplitView(place: dossierPlace, onClose: { model.show(nil) }, list: {
      VStack(spacing: 0) {
        if horizontalSizeClass == .compact {
          Picker("List view", selection: Binding($compactMode)) {
            ForEach(ListDetailMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
          }.pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 8)
          if compactMode == .map { mapPane(visibleRows: visibleRows) }
          else { listPane(score: scopedScore ?? projection.score, formerRows: projection.formerRows, visibleRows: visibleRows) }
        } else {
          listPane(score: scopedScore ?? projection.score, formerRows: projection.formerRows, visibleRows: visibleRows)
        }
      }
    }, map: { mapPane(visibleRows: visibleRows) }, onOpenList: { id in
      model.show(nil)
      router.openList(id)
    }, listContext: list?.id)
    .navigationTitle(list?.title ?? scopedTitle ?? "Places")
    .modifier(ListColumnTitle(enabled: columnTitle))
    .toolbar {
      if let list {
      ToolbarItem(placement: .primaryAction) {
        Menu {
          if list.coverage == nil { Button("Add a place…", systemImage: "plus") { showingAddPlace = true } }
          Button("Label places…", systemImage: "tag") { model.show(.labelPlaces(list)) }
        } label: { Label("List", systemImage: "ellipsis.circle") }
      }
      }
    }
    .sheet(item: Binding(get: {
      if case let .labelPlaces(list) = model.destination { list } else { nil }
    }, set: { if $0 == nil { model.show(nil) } })) { list in
      NavigationStack { ListLabelingSheet(list: list, authorID: UUID(uuidString: currentPersonIDString)) }
    }
    .sheet(item: Binding(get: { if case let .openPlace(place) = model.destination { place } else { nil } },
      set: { value in
        if value == nil, case let .openPlace(place) = model.destination { model.dismiss(.openPlace(place)) }
      }), onDismiss: {
        if let id = pendingOpenListID { pendingOpenListID = nil; router.openList(id) }
      }) { place in
        NavigationStack { PlaceDetailView(place: place, onOpenList: { pendingOpenListID = $0 }) }
          .accessibilityElement(children: .contain)
          .accessibilityIdentifier("place-detail-sheet")
      }
    .sheet(item: Binding(get: { if case let .been(place) = model.destination { place } else { nil } },
      set: { value in
        if value == nil, case let .been(place) = model.destination { model.dismiss(.been(place)) }
      })) { place in
      BeenSheet(place: place) { verdict, day, meal in recordBeen(place, verdict: verdict, visitDay: day, meal: meal) }
    }
    .sheet(item: Binding(get: { if case let .mergePlace(place) = model.destination { place } else { nil } },
      set: { if $0 == nil, case .mergePlace = model.destination { model.show(nil) } })) { place in
      NavigationStack {
        PlaceMergePicker(place: place) { kept in
          model.show(nil)
          router.openPlace(kept.id)
        }
      }
    }
    .sheet(item: Binding(get: { if case let .editEntry(entry) = model.destination { entry } else { nil } },
      set: { if $0 == nil, case .editEntry = model.destination { model.show(nil) } })) { entry in
      if let list {
        NavigationStack {
          ListEntryEditor(fields: .init(entry), pages: PlaceListPages.pages(of: list, entries: allEntries.filter { $0.listID == list.id }), ratings: listRatings) { fields in
            try await model.editEntry(entryID: entry.id, fields: fields)
          }
        }
      }
    }
    .sheet(isPresented: $showingAddPlace, onDismiss: { pendingAddPlace = selectedAddPlace; selectedAddPlace = nil }) {
      if let list {
        NavigationStack {
          ListPlacePicker(places: everyPlace.filter { $0.householdID == list.householdID },
            currentIDs: Set(allEntries.filter { $0.listID == list.id && $0.leftOn == nil }.map(\.placeID)),
            householdID: list.householdID) { place in
              selectedAddPlace = place
              showingAddPlace = false
            }
        }
      }
    }
    .sheet(item: $pendingAddPlace) { place in
      if let list {
        NavigationStack {
          ListEntryEditor(fields: .init(nameAsListed: place.name),
            pages: PlaceListPages.pages(of: list, entries: allEntries.filter { $0.listID == list.id }), ratings: listRatings) { fields in
              try await model.addEntry(fields, placeID: place.id, listID: list.id)
            }
        }
      }
    }
    .alert("Couldn't update place", isPresented: Binding(get: { if case .error = model.destination { true } else { false } }, set: { if !$0 { model.show(nil) } })) {
      Button("OK", role: .cancel) { model.show(nil) }
    } message: { if case let .error(message) = model.destination { Text(message) } }
  }

  private func listPane(score: PlaceListScore, formerRows: [PlaceListEntry], visibleRows: [PlaceDetailRow]) -> some View {
    List {
      Section {
        if columnTitle {
          Text(list?.title ?? scopedTitle ?? "Places")
            .font(.largeTitle.bold())
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("list-column-title")
        }
        if let list, let url = URL(string: list.pageURL),
          let host = url.host, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
          let displayHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
          Button { router.capture(url) } label: {
            HStack {
              if let icon = list.publisherIcon { PublisherIcon(data: icon) }
              Text("\(list.publisher ?? displayHost) · \(displayHost)")
              Image(systemName: "arrow.up.right").font(.caption)
            }
          }
        }
        if let list, let publisher = list.publisher, list.coverage != nil {
          Text("Read by chat from \(publisher) · \(list.importedAt.formatted(.dateTime.month(.abbreviated).day()))\(list.coverage == .partial ? " · part of the thread" : "")")
            .font(.caption).foregroundStyle(.secondary)
        }
        Text("\(score.been) of \(score.total) · \(score.ourPlaces) our places · \(score.notForUs) not for us")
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
            onOpen: { model.show(.dossier(row.place.id)) }, onBeen: { beginBeen(row.place) })
            .id(row.place.id)
            .listRowBackground(dossierPlace?.id == row.place.id ? Color.accentColor.opacity(0.08) : nil)
            .contentShape(Rectangle())
            .contextMenu {
              Button("Open place") { model.show(.openPlace(row.place)) }
              Button("Log visit") { model.show(.been(row.place)) }
              Button("Same place as…", systemImage: "arrow.triangle.merge") { model.show(.mergePlace(row.place)) }
              if let entry = row.entry {
                Button("Edit Entry…") {
                  model.show(.editEntry(entry))
                }
              }
            }
            .swipeActions(edge: .trailing) {
              if case .toTry = row.place.standing {
                Button("Been", systemImage: "checkmark") { beginBeen(row.place) }.tint(.green)
              }
            }
        }
      }
      if !formerRows.isEmpty {
        Section("Formerly on the list") {
          ForEach(formerRows) { entry in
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

  private var dossierPlace: Place? {
    guard case let .dossier(id) = model.destination else { return nil }
    return places.first { $0.id == id }
  }

  private func mapPane(visibleRows: [PlaceDetailRow]) -> some View {
    PlaceListMapPane(visibleRows: visibleRows, today: dateNow, selectedPlaceID: dossierPlace?.id,
      camera: $mapCamera, filterKey: [selectedFilter.rawValue, openFilterRaw],
      onSelect: { model.show(.dossier($0)) }, focusedPlace: dossierPlace)
      .mapStyle(.standard(pointsOfInterest: .excludingAll))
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

struct PlaceDetailRow: Identifiable {
  let id: UUID
  let entry: PlaceListEntry?
  let place: Place
  let coverage: CrowdCoverage?
  var listsLine: String? = nil
  var pinGlyph: PlaceListProjection.PinGlyph {
    .make(entry: entry, kind: place.kind, coverage: coverage)
  }
}

enum PlacePinTint {
  static func color(for place: Place, today: Date) -> Color {
    let base: Color = switch place.standing { case .tried: .green; case .toTry: .accentColor; case .notForUs: .gray }
    return switch PlaceSeason.resolve(place.when, today: today) {
    case .outOfSeason, .ended: base.opacity(0.5)
    case .always, .inSeason: base
    }
  }
}

struct PlaceListMapPane: View {
  let visibleRows: [PlaceDetailRow]
  let today: Date
  let selectedPlaceID: UUID?
  @Binding var camera: MapCameraPosition
  let filterKey: [String]
  let onSelect: (UUID) -> Void
  var focusedPlace: Place? = nil
  private var mapRows: [PlaceDetailRow] {
    guard let focusedPlace, !visibleRows.contains(where: { $0.place.id == focusedPlace.id }) else { return visibleRows }
    return visibleRows + [PlaceDetailRow(id: focusedPlace.id, entry: nil, place: focusedPlace, coverage: nil)]
  }
  @State private var region: MKCoordinateRegion?
  @State private var mapSize: CGSize = .zero
  @State private var selectedSinceFraming = false

  var body: some View {
    Map(position: $camera) {
      ForEach(mapRows.filter { $0.place.id != selectedPlaceID }) { row in pinAnnotation(row) }
      if let row = mapRows.first(where: { $0.place.id == selectedPlaceID }) {
        pinAnnotation(row)
      }
    }
    .onMapCameraChange(frequency: .onEnd) { region = $0.region }
    .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
      mapSize = size
      if selectedPlaceID == nil && !camera.positionedByUser && !selectedSinceFraming { framePlaces() }
    }
    .onChange(of: filterKey, initial: true) { _, _ in
      selectedSinceFraming = false
      withAnimation { framePlaces() }
    }
    .onChange(of: selectedPlaceID) { _, id in
      if let place = mapRows.first(where: { $0.place.id == id })?.place {
        selectedSinceFraming = true
        PlaceMapFocus.pan(to: place, camera: $camera, region: region)
      }
    }
    .overlay {
      if visibleRows.isEmpty { ContentUnavailableView("No places to map", systemImage: "map").allowsHitTesting(false) }
    }
  }

  private func framePlaces() {
    let places = mapRows.map(\.place)
    guard let region = PlaceMapFraming.region(latitudes: places.map(\.latitude), longitudes: places.map(\.longitude))
    else { return }
    let fitted = PlaceMapFraming.fitted(region, width: mapSize.width, height: mapSize.height)
    camera = .region(MKCoordinateRegion(
      center: CLLocationCoordinate2D(latitude: fitted.latitude, longitude: fitted.longitude),
      span: MKCoordinateSpan(latitudeDelta: fitted.latitudeDelta, longitudeDelta: fitted.longitudeDelta)))
  }

  private func pinAnnotation(_ row: PlaceDetailRow) -> some MapContent {
    Annotation(row.place.name, coordinate: CLLocationCoordinate2D(latitude: row.place.latitude, longitude: row.place.longitude), anchor: .bottom) {
      Button { onSelect(row.place.id) } label: { pin(row) }
        .buttonStyle(.plain)
        .accessibilityIdentifier("lists-map-pin-\(row.place.id.uuidString)")
    }
    .annotationTitles(.hidden)
  }

  private func pin(_ row: PlaceDetailRow) -> some View {
    VStack(spacing: -5) {
      Group {
        switch row.pinGlyph {
        case let .rank(rank): Text(String(rank)).font(.caption.weight(.bold))
        case let .count(count): Text(count).font(.system(size: 8, weight: .bold))
        case let .symbol(symbol): Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
        }
      }
      .foregroundStyle(.white).frame(width: selectedPlaceID == row.place.id ? 48 : 34, height: selectedPlaceID == row.place.id ? 48 : 34).background(selectedPlaceID == row.place.id ? Color.accentColor : PlacePinTint.color(for: row.place, today: today), in: Circle())
      .overlay { Circle().strokeBorder(.white, lineWidth: selectedPlaceID == row.place.id ? 2 : 0) }
      Image(systemName: "triangle.fill").font(.system(size: 10)).rotationEffect(.degrees(180)).foregroundStyle(selectedPlaceID == row.place.id ? .accentColor : PlacePinTint.color(for: row.place, today: today))
    }
    .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
  }
}

/// Takes the title out of the bar when the column shows it. The bar keeps its name for Back and accessibility.
private struct ListColumnTitle: ViewModifier {
  let enabled: Bool
  func body(content: Content) -> some View {
    #if os(iOS)
      content.toolbar(removing: enabled ? .title : nil).navigationBarTitleDisplayMode(enabled ? .inline : .automatic)
    #else
      content
    #endif
  }
}

struct PlaceListRow: View {
  let row: PlaceDetailRow
  let cover: PlaceImageCover?
  let openDay: PlaceFilter.OpenDay?
  let today: Date
  let onOpen: () -> Void
  let onBeen: () -> Void
  var body: some View {
    HStack(spacing: 10) {
      Button(action: onOpen) {
        HStack(spacing: 10) {
          Text(CrowdCount.text(mentions: row.entry?.mentions, coverage: row.coverage) ?? row.entry?.rank.map(String.init) ?? "")
            .font(.caption.monospacedDigit()).frame(width: 34, alignment: .trailing)
          PlaceImageThumbnail(cover: cover, symbol: row.place.kind.symbol)
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
              Text(row.place.name).font(.headline)
              if let rating = row.entry?.ratingAsListed {
                Text("· \(rating)").font(.subheadline).foregroundStyle(.secondary)
              }
            }
            .accessibilityLabel(PlaceListRowText.nameAndRating(name: row.place.name, rating: row.entry?.ratingAsListed))
            if let entry = row.entry, PlaceListNames.differ(place: row.place.name, listed: entry.nameAsListed) {
              Text("Listed as \(entry.nameAsListed)").font(.caption).foregroundStyle(.secondary)
            }
            if let listsLine = row.listsLine {
              Text(listsLine).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            if let details = row.entry?.detailsAsListed { Text(details).font(.caption).foregroundStyle(.secondary) }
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

struct BeenSheet: View {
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
