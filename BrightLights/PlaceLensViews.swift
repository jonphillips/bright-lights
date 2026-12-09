import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import MapKit
import Sharing
import SQLiteData
import SwiftUI

private enum LensBrowseMode: String, CaseIterable, Identifiable {
  case shelves
  case map
  var id: Self { self }
  var title: String { rawValue.capitalized }
}

struct PlaceLensGalleryCard: View {
  let lens: PlaceLens
  let evaluation: PlaceLensEvaluation
  let covers: [UUID: PlaceImageCover]
  let context: PlaceQueryContext
  let rename: () -> Void
  let delete: () -> Void
  var body: some View {
    NavigationLink(value: ListsRoute.lens(lens.id)) {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 3) {
          let places = visiblePlaces
          let coverIDs = PlaceMosaic.coverIDs(places: places, coverIDsByPlaceID: covers.mapValues(\.id))
          ForEach(coverIDs, id: \.self) { coverID in
            PlaceImageThumbnail(cover: covers.values.first(where: { $0.id == coverID }), symbol: "fork.knife")
              .frame(maxWidth: .infinity).frame(height: 72)
          }
          if coverIDs.isEmpty { Image(systemName: places.first?.kind.symbol ?? "line.3.horizontal.decrease.circle").frame(maxWidth: .infinity).frame(height: 72) }
        }
        Text(lens.name).font(.headline)
        Text("\(evaluation.score.been) of \(evaluation.score.total) · \(baseTitle)")
          .font(.caption).foregroundStyle(.secondary).lineLimit(2)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(10)
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
    .buttonStyle(.plain)
    .contextMenu {
      Button("Rename", systemImage: "pencil", action: rename)
      Button("Delete", systemImage: "trash", role: .destructive, action: delete)
    }
  }

  private var visiblePlaces: [Place] {
    if case let .places(places) = evaluation.base { places } else { [] }
  }
  private var baseTitle: String {
    (try? PlaceQuery.decode(lens.baseQuery)).map { PlaceLensEvaluation.queryTitle($0, context: context) } ?? "Needs repair"
  }
}

struct PlaceLensDetailView: View {
  @Environment(AppRouter.self) private var router
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @FetchAll private var lenses: [PlaceLens]
  @FetchAll private var shelves: [PlaceLensShelf]
  @FetchAll private var places: [Place]
  @FetchAll private var facets: [PlaceFacet]
  @FetchAll private var labels: [PlaceLabel]
  @FetchAll private var assignments: [PlaceLabelAssignment]
  @FetchAll private var lists: [PlaceList]
  @FetchAll private var entries: [PlaceListEntry]
  @FetchAll(PlaceImageCoverProjection.query) private var imageRows: [PlaceImageCoverRow]
  @State private var model = LensModel()
  @State private var isEditing = false
  @State private var browseMode = LensBrowseMode.shelves
  @State private var mapSelection: MapSelection<Place.ID>?
  @State private var nameDraft = ""
  @State private var selectedFilter = ListPlaceFilter.all
  @State private var mapCamera: MapCameraPosition = .region(MKCoordinateRegion(
    center: CLLocationCoordinate2D(latitude: 40.72, longitude: -73.96), span: MKCoordinateSpan(latitudeDelta: 0.22, longitudeDelta: 0.22)
  ))
  @Shared(.appStorage("brightLightsPlaceOpenFilter")) private var openFilterRaw = ""
  @Dependency(\.date.now) private var dateNow
  let lensID: UUID
  var startsEditing = false
  let selectShelf: (LensShelfRoute) -> Void

  private var lens: PlaceLens? { lenses.first(where: { $0.id == lensID }) }
  private var context: PlaceQueryContext {
    let vocabulary = lens.map { PlaceVocabulary.make(householdID: $0.householdID, facets: facets, labels: labels, assignments: assignments) } ?? .empty
    return PlaceQueryContext(vocabulary: vocabulary, labelIDs: Dictionary(grouping: assignments, by: \.placeID).mapValues { Set($0.map(\.labelID)) },
      memberships: PlaceListMembershipProjection.make(lists: lists, entries: entries), lists: lists)
  }
  private var evaluation: PlaceLensEvaluation? {
    guard let lens else { return nil }
    return PlaceLensEvaluation(lens: lens, shelves: shelves.filter { $0.lensID == lensID }, places: places, context: context)
  }
  private var covers: [UUID: PlaceImageCover] { PlaceImageCoverProjection.make(imageRows) }
  private var openDay: PlaceFilter.OpenDay? { openFilterRaw.isEmpty ? nil : PlaceFilter.OpenDay(storedValue: openFilterRaw) }
  private var errorMessage: String? { if case let .error(message) = model.destination { message } else { nil } }
  private var errorPresented: Binding<Bool> {
    Binding(get: { self.errorMessage != nil }, set: { value in if !value { self.model.show(nil) } })
  }
  private var deletePresented: Binding<Bool> {
    Binding(get: { if case .delete = self.model.destination { true } else { false } },
      set: { value in if !value { self.model.show(nil) } })
  }
  private var openPlaceBinding: Binding<Place?> {
    Binding(get: {
      guard case let .openPlace(place) = self.model.destination else { return nil }
      return place
    }, set: { value in if value == nil { self.model.show(nil) } })
  }

  var body: some View {
    Group {
      if let lens, let evaluation {
        content(lens, evaluation)
      } else { ContentUnavailableView("Lens unavailable", systemImage: "line.3.horizontal.decrease.circle") }
    }
    .navigationTitle(lens?.name ?? "Lens")
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button(isEditing ? "Done" : "Edit", systemImage: isEditing ? "checkmark" : "pencil") {
          if isEditing { isEditing = false } else { nameDraft = lens?.name ?? ""; isEditing = true }
        }
      }
      ToolbarItem {
        Menu {
          if let lens { Button("Delete lens", systemImage: "trash", role: .destructive) { model.show(.delete(lens)) } }
        } label: { Image(systemName: "ellipsis.circle") }
      }
    }
    .confirmationDialog("Delete this lens?", isPresented: deletePresented, titleVisibility: .visible) {
      Button("Delete lens", role: .destructive) { Task { await deleteLens() } }
    }
    .alert("Couldn't update lens: \(errorMessage ?? "Unknown error")", isPresented: errorPresented) {
      Button("OK", role: .cancel) { model.show(nil) }
    }
    .sheet(item: openPlaceBinding) { place in
      NavigationStack { PlaceDetailView(place: place) }
    }
    .onAppear {
      if startsEditing { isEditing = true; nameDraft = lens?.name ?? "" }
    }
    .onChange(of: mapSelection) { _, selection in
      guard let id = selection?.value, let place = places.first(where: { $0.id == id }) else { return }
      model.show(.openPlace(place)); mapSelection = nil
    }
  }

  @ViewBuilder private func content(_ lens: PlaceLens, _ evaluation: PlaceLensEvaluation) -> some View {
    if isEditing {
      editContent(lens, evaluation)
    } else {
      browseContent(lens, evaluation)
    }
  }

  private func browseContent(_ lens: PlaceLens, _ evaluation: PlaceLensEvaluation) -> some View {
    let basePlaces: [Place] = if case let .places(rows) = evaluation.base { rows } else { [] }
    let visible = filtered(basePlaces)
    return ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        Text("\(evaluation.score.been) of \(evaluation.score.total) · \(evaluation.score.ourPlaces) our places · \(evaluation.score.notForUs) not for us")
          .font(.subheadline.weight(.medium))
        HStack {
          Picker("Show", selection: $selectedFilter) { ForEach(ListPlaceFilter.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
          Menu(openFilterRaw.isEmpty ? "Open" : "Open · \(openDay?.title ?? "")") {
            Button("Any") { $openFilterRaw.withLock { $0 = "" } }
            Button("Today") { $openFilterRaw.withLock { $0 = "today" } }
            ForEach(PlaceFilter.OpenDay.weekdays, id: \.storedValue) { day in Button(day.title) { $openFilterRaw.withLock { $0 = day.storedValue } } }
          }.fixedSize()
        }
        Picker("Lens view", selection: $browseMode) {
          ForEach(LensBrowseMode.allCases) { mode in Text(mode.title).tag(mode) }
        }.pickerStyle(.segmented)
        if case let .broken(problems) = evaluation.base {
          ContentUnavailableView("This lens’s base names a label or list that’s gone", systemImage: "exclamationmark.triangle", description: Text(problems.map(problemName).joined(separator: ", ")))
        } else if browseMode == .map {
          lensMap(visible)
        } else if evaluation.shelves.isEmpty {
          ForEach(visible) { placeRow($0) }
        } else {
          ForEach(evaluation.shelves) { shelf in
            if case let .places(rows) = shelf.state {
              let filteredRows = filtered(rows)
              if !filteredRows.isEmpty {
                VStack(alignment: .leading) {
                  HStack { Text(shelf.title).font(.headline); Text("\(filteredRows.count)").foregroundStyle(.secondary); Spacer(); Button("See all") { selectShelf(.shelf(shelf.id)) } }
                  if horizontalSizeClass == .compact { ForEach(filteredRows.prefix(5)) { placeRow($0) }; if filteredRows.count > 5 { Button("See all") { selectShelf(.shelf(shelf.id)) } } }
                  else { ScrollView(.horizontal) { HStack(alignment: .top) { ForEach(filteredRows) { tile($0) } }.padding(.vertical, 4) } }
                }.padding(.vertical, 4)
              }
            } else if case .broken = shelf.state {
              HStack { Text(shelf.title); Text("Its label is gone").foregroundStyle(.secondary); Spacer(); Text("Remove") }
            }
          }
          if lens.showsRemainder && !filtered(evaluation.remainder).isEmpty {
            let rows = filtered(evaluation.remainder)
            VStack(alignment: .leading) {
              HStack { Text("Everything else").font(.headline); Text("\(rows.count)").foregroundStyle(.secondary); Spacer(); Button("See all") { selectShelf(.remainder) } }
              if horizontalSizeClass == .compact { ForEach(rows.prefix(5)) { placeRow($0) } }
              else { ScrollView(.horizontal) { HStack { ForEach(rows) { tile($0) } } } }
            }
          }
        }
      }.padding()
    }
  }

  private func lensMap(_ visiblePlaces: [Place]) -> some View {
    Map(position: $mapCamera, selection: $mapSelection) {
      ForEach(visiblePlaces) { place in
        let coordinate = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
        Marker(place.name, systemImage: place.kind.symbol, coordinate: coordinate)
          .tint(place.standing == .notForUs ? .gray : (ifTried(place) ? .green : .accentColor))
          .tag(MapSelection(place.id))
      }
    }
    .frame(minHeight: 420)
    .overlay { if visiblePlaces.isEmpty { ContentUnavailableView("No places to map", systemImage: "map") } }
  }

  private func ifTried(_ place: Place) -> Bool { if case .tried = place.standing { true } else { false } }

  private func editContent(_ lens: PlaceLens, _ evaluation: PlaceLensEvaluation) -> some View {
    let basePlaces: [Place] = if case let .places(rows) = evaluation.base { rows } else { [] }
    let suggestions = PlaceLensSuggestions.make(basePlaces: basePlaces,
      existingShelves: shelves.filter { $0.lensID == lensID }, context: context)
    let list = List {
      Section("Lens") { TextField("Name", text: $nameDraft).onSubmit { Task { await renameLens() } }; Text("\(evaluation.score.been) of \(evaluation.score.total)") }
      Section("Suggested shelves") {
        ForEach(suggestions) { suggestion in Button("\(suggestion.name)  \(suggestion.count)") { Task { await add(suggestion.query) } } }
      }
      Section("Shelves") {
        ForEach(evaluation.shelves) { shelf in
          HStack { TextField("Shelf name", text: Binding(get: { shelf.shelf.title ?? shelf.title }, set: { value in Task { await renameShelf(shelf.shelf.id, value) } }))
            Text(count(shelf.state)).foregroundStyle(.secondary)
            Button(role: .destructive) { Task { await removeShelf(shelf.shelf.id) } } label: { Image(systemName: "minus.circle") }
          }
        }
        #if os(iOS)
          .reorderable()
        #else
          .onMove(perform: moveShelves)
        #endif
      }
      Section("Everything else") {
        Toggle("Show Everything else", isOn: Binding(get: { lens.showsRemainder }, set: { value in Task { await setRemainder(value) } }))
        Text("\(evaluation.remainder.count) places").foregroundStyle(.secondary)
      }
    }
    #if os(iOS)
      return list
        .environment(\.editMode, .constant(.active))
        .reorderContainer(for: PlaceLensShelfEvaluation.self) { difference in
          reorderShelves(difference, displayed: evaluation.shelves)
        }
    #else
      return list
    #endif
  }

  private func filtered(_ rows: [Place]) -> [Place] {
    rows.filter { place in
      (selectedFilter == .all || { if case .toTry = place.standing { true } else { false } }()) && PlaceFilter(today: dateNow, open: openDay).passesOpenDay(place)
    }
  }

  private func placeRow(_ place: Place) -> some View {
    Button { model.show(.openPlace(place)) } label: { HStack { PlaceImageThumbnail(cover: covers[place.id], symbol: place.kind.symbol); Text(place.name).font(.headline); Spacer(); Text(place.standing == .notForUs ? "Not for us" : "").font(.caption).foregroundStyle(.secondary) } }.buttonStyle(.plain)
  }

  private func tile(_ place: Place) -> some View {
    Button { model.show(.openPlace(place)) } label: {
      VStack(alignment: .leading) { PlaceImageThumbnail(cover: covers[place.id], symbol: place.kind.symbol).frame(width: 150, height: 100); Text(place.name).font(.caption).lineLimit(2) }
    }.buttonStyle(.plain)
  }

  private func problemName(_ problem: PlaceLensQueryProblem) -> String {
    switch problem {
    case let .missingLabel(id): context.vocabulary.facets.flatMap(\.labels).first(where: { $0.id == id })?.name ?? "Missing label"
    case let .missingList(id): context.lists.first(where: { $0.id == id }).map(PlaceListShortName.value(for:)) ?? "Missing list"
    case .unreadable: "This lens couldn’t be read"
    case .newer: "Made by a newer Bright Lights"
    }
  }

  private func count(_ state: PlaceLensPlaces) -> String { if case let .places(rows) = state { "\(rows.count)" } else if case .empty = state { "0" } else { "Needs repair" } }
  private func renameLens() async { do { try await model.rename(id: lensID, name: nameDraft) } catch { model.show(.error(error.localizedDescription)) } }
  private func deleteLens() async { do { try await model.delete(id: lensID); router.listsPath.removeAll() } catch { model.show(.error(error.localizedDescription)) } }
  private func setRemainder(_ value: Bool) async { do { try await model.setShowsRemainder(id: lensID, value: value) } catch { model.show(.error(error.localizedDescription)) } }
  private func add(_ query: PlaceQuery) async { do { try await model.addShelf(lensID: lensID, query: query) } catch { model.show(.error(error.localizedDescription)) } }
  private func renameShelf(_ id: UUID, _ title: String) async { do { try await model.renameShelf(id: id, title: title) } catch { model.show(.error(error.localizedDescription)) } }
  private func removeShelf(_ id: UUID) async { do { try await model.removeShelf(id: id) } catch { model.show(.error(error.localizedDescription)) } }
  private func moveShelves(from source: IndexSet, to destination: Int) {
    let displayed = evaluation?.shelves ?? []
    var rows = displayed
    let moved = source.sorted().map { rows[$0] }
    for index in source.sorted(by: >) { rows.remove(at: index) }
    let offset = max(0, min(rows.count, destination - source.filter { $0 < destination }.count))
    rows.insert(contentsOf: moved, at: offset)
    guard rows.map(\.id) != displayed.map(\.id) else { return }
    Task {
      do { try await model.reorderShelves(rows.map(\.id), lensID: lensID) }
      catch { model.show(.error(error.localizedDescription)) }
    }
  }

  #if os(iOS)
    private func reorderShelves(
      _ difference: ReorderDifference<UUID, ReorderableSingleCollectionIdentifier>,
      displayed: [PlaceLensShelfEvaluation]
    ) {
      let movingIDs = Set(difference.sources)
      var rows = displayed.filter { !movingIDs.contains($0.id) }
      let moving = displayed.filter { movingIDs.contains($0.id) }
      switch difference.destination.position {
      case let .before(id):
        let index = rows.firstIndex(where: { $0.id == id }) ?? rows.endIndex
        rows.insert(contentsOf: moving, at: index)
      case .end:
        rows.append(contentsOf: moving)
      }
      guard rows.map(\.id) != displayed.map(\.id) else { return }
      Task {
        do { try await model.reorderShelves(rows.map(\.id), lensID: lensID) }
        catch { model.show(.error(error.localizedDescription)) }
      }
    }
  #endif
}

struct NewLensSheet: View {
  @Environment(\.dismiss) private var dismiss
  @FetchAll private var households: [Household]
  @FetchAll private var places: [Place]
  @FetchAll private var facets: [PlaceFacet]
  @FetchAll private var labels: [PlaceLabel]
  @FetchAll private var assignments: [PlaceLabelAssignment]
  @State private var search = ""
  @State private var model = LensModel()
  let created: (PlaceLens) -> Void
  private var householdID: UUID? { places.first?.householdID ?? households.first?.id }
  private var vocabulary: PlaceVocabulary { householdID.map { PlaceVocabulary.make(householdID: $0, facets: facets, labels: labels, assignments: assignments) } ?? .empty }
  private var offers: [(String, PlaceQuery, Int)] {
    let context = PlaceQueryContext(vocabulary: vocabulary, labelIDs: [:], memberships: [:])
    let counts = PlaceQueryCounts(query: .init(), places: places, context: context)
    let kinds = PlaceKind.allCases.map { ($0.rawValue.capitalized, PlaceQuery(kinds: [$0]), counts.kinds[$0, default: 0]) }
    let labels = (vocabulary.facets.flatMap(\.labels) + vocabulary.looseLabels).map { ($0.name, PlaceQuery(labelIDs: [$0.id]), $0.placeCount) }
    return (kinds + labels).filter { $0.0.localizedCaseInsensitiveContains(search) }
  }
  var body: some View {
    NavigationStack {
      List {
        Section { TextField("Search", text: $search) }
        Section { ForEach(offers, id: \.0) { title, query, count in Button("\(title)  ·  \(count)") { Task { await create(title, query) } } } }
      }
      .navigationTitle("New lens")
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }
  }
  private func create(_ name: String, _ query: PlaceQuery) async {
    guard let householdID else { return }
    do { let lens = try await model.create(householdID: householdID, name: name, query: query); created(lens) }
    catch { model.show(.error(error.localizedDescription)) }
  }
}

struct LensShelfPlacesView: View {
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @FetchAll private var lenses: [PlaceLens]
  @FetchAll private var shelves: [PlaceLensShelf]
  @FetchAll private var places: [Place]
  @FetchAll private var facets: [PlaceFacet]
  @FetchAll private var labels: [PlaceLabel]
  @FetchAll private var assignments: [PlaceLabelAssignment]
  @FetchAll private var lists: [PlaceList]
  @FetchAll private var entries: [PlaceListEntry]
  @FetchAll(PlaceImageCoverProjection.query) private var imageRows: [PlaceImageCoverRow]
  @State private var selectedFilter = ListPlaceFilter.all
  @State private var compactMode = LensBrowseMode.shelves
  @State private var mapCamera: MapCameraPosition = .region(MKCoordinateRegion(
    center: CLLocationCoordinate2D(latitude: 40.72, longitude: -73.96), span: MKCoordinateSpan(latitudeDelta: 0.22, longitudeDelta: 0.22)
  ))
  @State private var mapSelection: MapSelection<Place.ID>?
  @State private var selectedPlace: Place?
  @Shared(.appStorage("brightLightsPlaceOpenFilter")) private var openFilterRaw = ""
  @Dependency(\.date.now) private var dateNow
  let lensID: UUID
  let target: LensShelfRoute

  private var context: PlaceQueryContext {
    let householdID = lenses.first(where: { $0.id == lensID })?.householdID
    let vocabulary = householdID.map { PlaceVocabulary.make(householdID: $0, facets: facets, labels: labels, assignments: assignments) } ?? .empty
    return PlaceQueryContext(vocabulary: vocabulary, labelIDs: Dictionary(grouping: assignments, by: \.placeID).mapValues { Set($0.map(\.labelID)) },
      memberships: PlaceListMembershipProjection.make(lists: lists, entries: entries), lists: lists)
  }
  private var evaluation: PlaceLensEvaluation? {
    guard let lens = lenses.first(where: { $0.id == lensID }) else { return nil }
    return PlaceLensEvaluation(lens: lens, shelves: shelves.filter { $0.lensID == lensID }, places: places, context: context)
  }
  private var selectedPlaces: [Place] {
    guard let evaluation else { return [] }
    switch target {
    case let .shelf(id):
      guard let state = evaluation.shelves.first(where: { $0.id == id })?.state, case let .places(rows) = state else { return [] }
      return rows
    case .remainder: return evaluation.remainder
    }
  }
  private var title: String {
    switch target {
    case let .shelf(id): evaluation?.shelves.first(where: { $0.id == id })?.title ?? "Shelf"
    case .remainder: "Everything else"
    }
  }

  var body: some View {
    let visible = selectedPlaces.filter { place in
      let notYet = { if case .toTry = place.standing { true } else { false } }()
      let open = openFilterRaw.isEmpty ? nil : PlaceFilter.OpenDay(storedValue: openFilterRaw)
      return (selectedFilter == .all || notYet) && PlaceFilter(today: dateNow, open: open).passesOpenDay(place)
    }
    let listPane = List {
      Section {
        Text("\(visible.count) places")
        HStack {
          Picker("Show", selection: $selectedFilter) { ForEach(ListPlaceFilter.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
          Menu(openFilterRaw.isEmpty ? "Open" : "Open") {
            Button("Any") { $openFilterRaw.withLock { $0 = "" } }
            Button("Today") { $openFilterRaw.withLock { $0 = "today" } }
            ForEach(PlaceFilter.OpenDay.weekdays, id: \.storedValue) { day in Button(day.title) { $openFilterRaw.withLock { $0 = day.storedValue } } }
          }
        }
      }
      ForEach(visible) { place in
        HStack { PlaceImageThumbnail(cover: PlaceImageCoverProjection.make(imageRows)[place.id], symbol: place.kind.symbol); Text(place.name) }
      }
    }
    return VStack(spacing: 0) {
      if horizontalSizeClass == .compact {
        Picker("Shelf view", selection: $compactMode) {
          Text("Places").tag(LensBrowseMode.shelves)
          Text("Map").tag(LensBrowseMode.map)
        }.pickerStyle(.segmented).padding()
        if compactMode == .map { mapPane(visible) } else { listPane }
      } else {
        HStack(spacing: 0) { listPane.frame(minWidth: 320, idealWidth: 390, maxWidth: 480); Divider(); mapPane(visible) }
      }
    }
    .navigationTitle(title)
    .sheet(item: $selectedPlace) { place in NavigationStack { PlaceDetailView(place: place) } }
    .onChange(of: mapSelection) { _, selection in
      guard let id = selection?.value else { return }
      selectedPlace = places.first(where: { $0.id == id }); mapSelection = nil
    }
  }

  private func mapPane(_ rows: [Place]) -> some View {
    Map(position: $mapCamera, selection: $mapSelection) {
      ForEach(rows) { place in
        Marker(place.name, systemImage: place.kind.symbol,
          coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude))
          .tag(MapSelection(place.id))
      }
    }
    .overlay { if rows.isEmpty { ContentUnavailableView("No places to map", systemImage: "map") } }
  }
}
