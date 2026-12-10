import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import MapKit
import Sharing
import SQLiteData
import SwiftUI

struct PlaceLensGalleryCard: View {
  let lens: PlaceLens
  let evaluation: PlaceLensEvaluation
  let covers: [UUID: PlaceImageCover]
  let context: PlaceQueryContext
  let rename: () -> Void
  let delete: () -> Void
  var body: some View {
    let mosaicPlaces = orderedPlaces
    NavigationLink(value: ListsRoute.lens(lens.id, startsInEditMode: false)) {
      VStack(alignment: .leading, spacing: 8) {
        GalleryMosaic(places: mosaicPlaces, covers: covers, height: 132, fallbackSymbol: "line.3.horizontal.decrease.circle")
        HStack(spacing: 10) {
          PlaceScoreRing(score: evaluation.score, diameter: 38)
          VStack(alignment: .leading, spacing: 3) {
            Text(lens.name).font(.headline)
            Text("\(evaluation.score.been) of \(evaluation.score.total)").font(.caption.weight(.medium))
            Text(baseTitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
          }
        }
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

  private var orderedPlaces: [Place] {
    let shelfPlaces = evaluation.shelves.flatMap { shelf -> [Place] in
      if case let .places(places) = shelf.state { places } else { [] }
    }
    return shelfPlaces + evaluation.remainder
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
  @State private var model: LensModel
  @State private var nameDraft = ""
  @State private var shelfTitles: [UUID: String] = [:]
  @FocusState private var focusedShelfID: UUID?
  @State private var selectedFilter = ListPlaceFilter.all
  @State private var deleteWasRequested = false
  @State private var deleteDialogDidDismiss = false
  @State private var deleteFinished = false
  @State private var pendingOpenListID: UUID?
  @State private var mapCamera: MapCameraPosition = .region(MKCoordinateRegion(
    center: CLLocationCoordinate2D(latitude: 40.72, longitude: -73.96), span: MKCoordinateSpan(latitudeDelta: 0.22, longitudeDelta: 0.22)
  ))
  @Shared(.appStorage("brightLightsPlaceOpenFilter")) private var openFilterRaw = ""
  @Shared(.currentPersonID) private var currentPersonIDString = ""
  @Dependency(\.date.now) private var dateNow
  let lensID: UUID
  let selectShelf: (LensShelfRoute) -> Void

  init(lensID: UUID, startsInEditMode: Bool = false, selectShelf: @escaping (LensShelfRoute) -> Void) {
    self.lensID = lensID
    self.selectShelf = selectShelf
    _model = State(initialValue: LensModel(isEditing: startsInEditMode))
  }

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
  private var selectedPinID: UUID? {
    if case let .card(id, .pin) = model.destination { id } else { nil }
  }
  private var errorMessage: String? { if case let .error(message) = model.destination { message } else { nil } }
  private var errorPresented: Binding<Bool> {
    Binding(get: { self.errorMessage != nil }, set: { value in if !value { self.model.show(nil) } })
  }
  private var deletePresented: Binding<Bool> {
    Binding(get: { if case .delete = self.model.destination { true } else { false } },
      set: { value in
        if !value, case let .delete(lens) = model.destination {
          model.dismiss(.delete(lens))
          if deleteWasRequested {
            deleteDialogDidDismiss = true
            finishDeleteIfReady()
          }
        }
      })
  }
  private var openPlaceBinding: Binding<Place?> {
    Binding(get: {
      guard case let .openPlace(place) = self.model.destination else { return nil }
      return place
    }, set: { value in
      if value == nil, case let .openPlace(place) = model.destination { model.dismiss(.openPlace(place)) }
    })
  }
  private var beenBinding: Binding<Place?> {
    Binding(get: { if case let .been(place) = model.destination { place } else { nil } },
      set: { value in
        if value == nil, case let .been(place) = model.destination { model.dismiss(.been(place)) }
      })
  }
  private var querySheetBinding: Binding<LensModel.Destination?> {
    Binding(get: {
      switch model.destination {
      case .query: model.destination
      default: nil
      }
    }, set: { value in if value == nil { model.show(nil) } })
  }

  var body: some View {
    Group {
      if let lens, let evaluation {
        content(lens, evaluation)
      } else { ContentUnavailableView("Lens unavailable", systemImage: "line.3.horizontal.decrease.circle") }
    }
    .navigationTitle(lens?.name ?? "Lens")
    .onChange(of: model.isEditing, initial: true) { _, editing in if editing { nameDraft = lens?.name ?? "" } }
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button(model.isEditing ? "Done" : "Edit", systemImage: model.isEditing ? "checkmark" : "pencil") {
          if model.isEditing {
            Task { await finishEditing() }
          } else {
            model.editButtonTapped()
          }
        }
      }
      ToolbarItem {
        Menu {
          if let lens, canFix(lens.baseQuery) {
            Button("Edit base…", systemImage: "slider.horizontal.3") { openBaseEditor(lens) }
          }
          if let lens { Button("Delete lens", systemImage: "trash", role: .destructive) { model.show(.delete(lens)) } }
        } label: { Image(systemName: "ellipsis.circle") }
      }
    }
    .confirmationDialog("Delete this lens?", isPresented: deletePresented, titleVisibility: .visible) {
      Button("Delete lens", role: .destructive) { requestDeleteLens() }
    }
    .alert("Couldn't update lens: \(errorMessage ?? "Unknown error")", isPresented: errorPresented) {
      Button("OK", role: .cancel) { model.show(nil) }
    }
    .sheet(item: openPlaceBinding, onDismiss: {
      if let id = pendingOpenListID { pendingOpenListID = nil; router.openList(id) }
    }) { place in
      NavigationStack { PlaceDetailView(place: place, onOpenList: { pendingOpenListID = $0 }) }
    }
    .sheet(item: beenBinding) { place in
      BeenSheet(place: place) { verdict, day, meal in Task { await recordBeen(place, verdict: verdict, visitDay: day, meal: meal) } }
    }
    .sheet(item: querySheetBinding) { destination in
      querySheetContent(destination)
    }
  }

  @ViewBuilder private func content(_ lens: PlaceLens, _ evaluation: PlaceLensEvaluation) -> some View {
    if model.isEditing {
      editContent(lens, evaluation)
    } else {
      browseContent(lens, evaluation)
    }
  }

  private func browseContent(_ lens: PlaceLens, _ evaluation: PlaceLensEvaluation) -> some View {
    let basePlaces: [Place] = if case let .places(rows) = evaluation.base { rows } else { [] }
    let visible = filtered(basePlaces)
    return Group {
      if case let .broken(problems) = evaluation.base {
        VStack(spacing: 12) {
          ContentUnavailableView(brokenBaseTitle(problems), systemImage: "exclamationmark.triangle",
            description: Text(problems.map(problemName).joined(separator: ", ")))
          if canFix(lens.baseQuery) { Button("Fix", systemImage: "wrench") { openBaseEditor(lens) } }
          else { Text("Made by a newer Bright Lights. Update to edit it.").font(.caption).foregroundStyle(.secondary) }
        }
      } else if model.browseMode == .map {
        lensMap(visible, evaluation: evaluation, lens: lens)
      } else {
        List {
          Section { browseHeader(lens, evaluation) }
          if evaluation.shelves.isEmpty {
            Section("Places") { ForEach(visible) { placeRow($0, anchor: .base) } }
          } else {
            ForEach(evaluation.shelves) { shelf in
              if case let .places(rows) = shelf.state {
                let filteredRows = filtered(rows)
                if !filteredRows.isEmpty {
                  Section {
                    if horizontalSizeClass == .compact {
                      ForEach(filteredRows.prefix(5)) { placeRow($0, anchor: .shelf(shelf.id)) }
                      seeAllButton(.shelf(shelf.id))
                    } else {
                      ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 12) {
                          ForEach(filteredRows) { tile($0, anchor: .shelf(shelf.id)) }
                        }
                        .padding(.vertical, 4)
                      }
                      .listRowSeparator(.hidden)
                    }
                  } header: {
                    shelfHeader(title: shelf.title, count: filteredRows.count,
                      seeAll: horizontalSizeClass == .regular ? .shelf(shelf.id) : nil)
                  }
                }
              } else if case let .broken(problems) = shelf.state {
                Section {
                  Text(problems.map(brokenShelfMessage).formatted()).font(.caption).foregroundStyle(.secondary)
                  if canFix(shelf.shelf.query) { Button("Fix", systemImage: "wrench") { openShelfEditor(shelf.shelf) } }
                  Button("Remove shelf", systemImage: "trash", role: .destructive) { Task { await removeShelf(shelf.shelf.id) } }
                } header: { Text(shelf.title) }
              }
            }
            if lens.showsRemainder {
              let remainder = filtered(evaluation.remainder)
              if !remainder.isEmpty {
                Section {
                  if horizontalSizeClass == .compact {
                    ForEach(remainder.prefix(5)) { placeRow($0, anchor: .remainder) }
                    seeAllButton(.remainder)
                  } else {
                    ScrollView(.horizontal) {
                      HStack(alignment: .top, spacing: 12) {
                        ForEach(remainder) { tile($0, anchor: .remainder) }
                      }
                      .padding(.vertical, 4)
                    }
                    .listRowSeparator(.hidden)
                  }
                } header: {
                  shelfHeader(title: "Everything else", count: remainder.count,
                    seeAll: horizontalSizeClass == .regular ? .remainder : nil)
                }
              }
            }
          }
        }
      }
    }
  }

  private func browseHeader(_ lens: PlaceLens, _ evaluation: PlaceLensEvaluation) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(baseTitle(lens)).font(.headline)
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
      Picker("Lens view", selection: $model.browseMode) {
        ForEach(PlaceLensBrowseMode.allCases) { mode in Text(mode.title).tag(mode) }
      }.pickerStyle(.segmented)
    }
  }

  @ViewBuilder private func shelfHeader(title: String, count: Int, seeAll: LensShelfRoute?) -> some View {
    HStack {
      Text(title)
      Text("\(count)").foregroundStyle(.secondary)
      Spacer()
      if let seeAll { seeAllButton(seeAll) }
    }
  }

  private func seeAllButton(_ route: LensShelfRoute) -> some View {
    Button("See all", systemImage: "arrow.up.right") { selectShelf(route) }
  }

  private func lensMap(_ visiblePlaces: [Place], evaluation: PlaceLensEvaluation, lens: PlaceLens) -> some View {
    let rows = visiblePlaces.map { PlaceDetailRow(id: $0.id, entry: nil, place: $0) }
    return VStack(spacing: 8) {
      browseHeader(lens, evaluation).padding(.horizontal)
      PlaceListMapPane(visibleRows: rows, today: dateNow, selectedPlaceID: selectedPinID,
        camera: $mapCamera, onSelect: { model.show(.card($0, .pin)) }, onDismiss: { model.show(nil) }) { row in
          placeCard(for: row.place)
        }
        .frame(minHeight: 420)
    }
  }

  private func baseTitle(_ lens: PlaceLens) -> String {
    guard let query = try? PlaceQuery.decode(lens.baseQuery) else { return "Needs repair" }
    return PlaceLensEvaluation.queryTitle(query, context: context)
  }

  private func brokenShelfMessage(_ problem: PlaceLensQueryProblem) -> String {
    switch problem {
    case .missingLabel: "Its label is gone"
    case .missingList: "Its list is gone"
    case .unreadable: "This shelf couldn’t be read"
    case .newer: "Made by a newer Bright Lights. Update to edit it."
    }
  }

  private func brokenBaseTitle(_ problems: [PlaceLensQueryProblem]) -> String {
    if problems.contains(where: { if case .newer = $0 { true } else { false } }) {
      return "This lens’s base was made by a newer Bright Lights"
    }
    if problems.contains(where: { if case .unreadable = $0 { true } else { false } }) {
      return "This lens’s base couldn’t be read"
    }
    return "This lens’s base names a label or list that’s gone"
  }

  private func editContent(_ lens: PlaceLens, _ evaluation: PlaceLensEvaluation) -> some View {
    let basePlaces: [Place] = if case let .places(rows) = evaluation.base { rows } else { [] }
    let suggestions = PlaceLensSuggestions.make(basePlaces: basePlaces,
      existingShelves: shelves.filter { $0.lensID == lensID }, context: context)
    let suggestionGroups = suggestions.reduce(into: [PlaceLensSuggestionGroup]()) { groups, suggestion in
      if !groups.contains(suggestion.group) { groups.append(suggestion.group) }
    }
    let list = List {
      Section("Lens") {
        TextField("Name", text: $nameDraft).onSubmit { Task { await renameLens() } }
        Text("\(evaluation.score.been) of \(evaluation.score.total)")
        if case .broken = evaluation.base {
          if canFix(lens.baseQuery) { Button("Fix base", systemImage: "wrench") { openBaseEditor(lens) } }
          else { Text("Made by a newer Bright Lights. Update to edit it.").font(.caption).foregroundStyle(.secondary) }
        }
      }
      Section("Suggested shelves") {
        ForEach(suggestionGroups) { group in
          VStack(alignment: .leading, spacing: 6) {
            Text(group.title).font(.subheadline.weight(.medium))
            ScrollView(.horizontal) {
              HStack {
                ForEach(suggestions.filter { $0.group == group }) { suggestion in
                  Button("\(suggestion.name) \(suggestion.count)") { Task { await add(suggestion.query) } }
                    .buttonStyle(.bordered).controlSize(.small)
                }
              }
            }
          }
        }
        Button("Custom shelf…", systemImage: "slider.horizontal.3") { openCustomShelf(lens) }
          .disabled(!canFix(lens.baseQuery))
      }
      Section("Shelves") {
        ForEach(evaluation.shelves) { shelf in
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              TextField(derivedTitle(for: shelf.shelf), text: Binding(
                get: { shelfTitles[shelf.id, default: shelf.shelf.title ?? ""] },
                set: { shelfTitles[shelf.id] = $0 }
              ))
              .focused($focusedShelfID, equals: shelf.id)
              .onSubmit { Task { await saveShelfTitle(shelf.id) } }
              Text(count(shelf.state)).font(.caption).foregroundStyle(.secondary)
            }
            if case let .places(rows) = shelf.state {
              HStack {
                ForEach(rows.prefix(4)) { place in
                  PlaceImageThumbnail(cover: covers[place.id], symbol: place.kind.symbol).frame(width: 48, height: 36)
                }
              }
            } else if case let .broken(problems) = shelf.state {
              Text(problems.map(brokenShelfMessage).formatted()).font(.caption).foregroundStyle(.secondary)
              if canFix(shelf.shelf.query) { Button("Fix", systemImage: "wrench") { openShelfEditor(shelf.shelf) } }
            }
          }
          .contextMenu {
            if model.isEditing, canFix(shelf.shelf.query) {
              Button("Edit shelf…", systemImage: "slider.horizontal.3") { openShelfEditor(shelf.shelf) }
            }
          }
          .swipeActions(edge: .trailing) {
            Button("Remove", systemImage: "trash", role: .destructive) { Task { await removeShelf(shelf.shelf.id) } }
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
        .onAppear {
          shelfTitles = Dictionary(uniqueKeysWithValues: evaluation.shelves.map { ($0.id, $0.shelf.title ?? "") })
        }
        .onChange(of: focusedShelfID) { previous, current in
          guard let previous, previous != current else { return }
          Task { await saveShelfTitle(previous) }
        }
    #else
      return list
        .onAppear {
          shelfTitles = Dictionary(uniqueKeysWithValues: evaluation.shelves.map { ($0.id, $0.shelf.title ?? "") })
        }
        .onChange(of: focusedShelfID) { previous, current in
          guard let previous, previous != current else { return }
          Task { await saveShelfTitle(previous) }
        }
    #endif
  }

  private func filtered(_ rows: [Place]) -> [Place] {
    rows.filter { place in
      (selectedFilter == .all || { if case .toTry = place.standing { true } else { false } }()) && PlaceFilter(today: dateNow, open: openDay).passesOpenDay(place)
    }
  }

  private func placeRow(_ place: Place, anchor: LensCardAnchor) -> some View {
    let row = PlaceDetailRow(id: place.id, entry: nil, place: place)
    return PlaceListRow(row: row, cover: covers[place.id], openDay: openDay, today: dateNow,
      onOpen: { model.show(.card(place.id, anchor)) }, onBeen: { Task { await beginBeen(place) } })
      .popover(item: cardDestination(for: place.id, anchor: anchor)) { destination in placeCard(destination) }
      .swipeActions(edge: .trailing) {
        if case .toTry = place.standing {
          Button("Been", systemImage: "checkmark") { Task { await beginBeen(place) } }.tint(.green)
        }
      }
  }

  private func tile(_ place: Place, anchor: LensCardAnchor) -> some View {
    Button { model.show(.card(place.id, anchor)) } label: {
      VStack(alignment: .leading, spacing: 5) {
        PlaceImageThumbnail(cover: covers[place.id], symbol: place.kind.symbol)
          .frame(width: 150, height: 100)
        Text(place.name).font(.caption).lineLimit(2).frame(width: 150, alignment: .leading)
        Circle().fill(PlacePinTint.color(for: place, today: dateNow)).frame(width: 8, height: 8)
          .accessibilityLabel(standingLabel(place.standing))
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .popover(item: cardDestination(for: place.id, anchor: anchor)) { destination in placeCard(destination) }
  }

  private func standingLabel(_ standing: PlaceStanding) -> String {
    switch standing {
    case .toTry: "Not yet tried"
    case .tried: "Tried"
    case .notForUs: "Not for us"
    }
  }

  private func cardDestination(for placeID: UUID, anchor: LensCardAnchor) -> Binding<LensModel.Destination?> {
    Binding(get: {
      if case let .card(id, currentAnchor) = model.destination, id == placeID, currentAnchor == anchor { model.destination }
      else { nil }
    }, set: { value in if value == nil { model.dismiss(.card(placeID, anchor)) } })
  }

  @ViewBuilder private func placeCard(_ destination: LensModel.Destination) -> some View {
    if case let .card(id, _) = destination, let place = places.first(where: { $0.id == id }) {
      let linked = entries.filter { $0.placeID == id }.compactMap { entry in
        lists.first(where: { $0.id == entry.listID }).map { PlaceCardListEntry(entry: entry, list: $0) }
      }
      PlaceCard(place: place, content: PlaceCardContent(place: place, entries: linked, listContext: nil, today: dateNow), cover: covers[id]) {
        Task { await model.openPlaceAfterCardDismissal(place) }
      }
    }
  }

  private func placeCard(for place: Place) -> some View {
    let linked = entries.filter { $0.placeID == place.id }.compactMap { entry in
      lists.first(where: { $0.id == entry.listID }).map { PlaceCardListEntry(entry: entry, list: $0) }
    }
    return PlaceCard(place: place, content: PlaceCardContent(place: place, entries: linked, listContext: nil, today: dateNow), cover: covers[place.id]) {
      Task { await model.openPlaceAfterCardDismissal(place) }
    }
  }

  private func beginBeen(_ place: Place) async {
    do {
      try await model.markBeen(placeID: place.id, authorID: UUID(uuidString: currentPersonIDString))
      model.show(.been(place))
    } catch { model.show(.error(error.localizedDescription)) }
  }

  private func recordBeen(_ place: Place, verdict: Verdict?, visitDay: Date?, meal: Meal?) async {
    do {
      try await model.recordBeen(placeID: place.id, verdict: verdict, visitDay: visitDay, meal: meal,
        authorID: UUID(uuidString: currentPersonIDString))
      model.show(nil)
    } catch { model.show(.error(error.localizedDescription)) }
  }

  private func problemName(_ problem: PlaceLensQueryProblem) -> String { PlaceLensEvaluation.problemTitle(problem) }

  @ViewBuilder private func querySheetContent(_ destination: LensModel.Destination) -> some View {
    switch destination {
    case let .query(sheetModel):
      PlaceQuerySheet(model: sheetModel, lensModel: model) { _ in }
    default:
      EmptyView()
    }
  }

  private func openBaseEditor(_ lens: PlaceLens) {
    model.editBaseButtonTapped(lens, places: places, context: context)
  }

  private func openShelfEditor(_ shelf: PlaceLensShelf) {
    guard let evaluation else { return }
    model.editShelfButtonTapped(shelf, evaluation: evaluation, context: context)
  }

  private func openCustomShelf(_ lens: PlaceLens) {
    guard let evaluation else { return }
    model.customShelfButtonTapped(lens, evaluation: evaluation, context: context)
  }

  private func canFix(_ rawQuery: String) -> Bool {
    PlaceQuerySheetModel.isRepairable(rawQuery)
  }

  private func count(_ state: PlaceLensPlaces) -> String {
    switch state {
    case let .places(rows): "\(rows.count)"
    case .empty: "0"
    case .broken: ""
    }
  }
  private func derivedTitle(for shelf: PlaceLensShelf) -> String {
    guard let query = try? PlaceQuery.decode(shelf.query) else { return "Shelf" }
    return PlaceLensEvaluation.queryTitle(query, context: context)
  }
  private func saveShelfTitle(_ id: UUID) async {
    do { try await model.renameShelf(id: id, title: shelfTitles[id, default: ""]) }
    catch { model.show(.error(error.localizedDescription)) }
  }
  private func renameLens() async {
    let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    let effectiveName = name.isEmpty ? (lens?.name ?? "") : name
    guard !effectiveName.isEmpty else { return }
    nameDraft = effectiveName
    guard effectiveName != lens?.name else { return }
    do { try await model.rename(id: lensID, name: effectiveName) }
    catch { model.show(.error(error.localizedDescription)) }
  }
  private func finishEditing() async {
    for id in shelfTitles.keys {
      await saveShelfTitle(id)
    }
    await renameLens()
    model.doneButtonTapped()
  }
  private func requestDeleteLens() {
    deleteWasRequested = true
    Task {
      do {
        try await model.delete(id: lensID)
        deleteFinished = true
        finishDeleteIfReady()
      } catch {
        deleteWasRequested = false
        model.show(.error(error.localizedDescription))
      }
    }
  }

  private func finishDeleteIfReady() {
    guard deleteWasRequested, deleteDialogDidDismiss, deleteFinished else { return }
    router.listsPath.removeAll()
  }
  private func setRemainder(_ value: Bool) async { do { try await model.setShowsRemainder(id: lensID, value: value) } catch { model.show(.error(error.localizedDescription)) } }
  private func add(_ query: PlaceQuery) async { do { try await model.addShelf(lensID: lensID, query: query) } catch { model.show(.error(error.localizedDescription)) } }
  private func renameShelf(_ id: UUID, _ title: String) async { do { try await model.renameShelf(id: id, title: title) } catch { model.show(.error(error.localizedDescription)) } }
  private func removeShelf(_ id: UUID) async {
    do { try await model.removeShelf(id: id) }
    catch { model.show(.error(error.localizedDescription)) }
  }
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
  @FetchAll private var lists: [PlaceList]
  @FetchAll private var entries: [PlaceListEntry]
  @State private var search = ""
  @State private var customQueryModel: PlaceQuerySheetModel?
  let model: LensModel
  let created: (PlaceLens) -> Void
  private var householdID: UUID? { places.first?.householdID ?? households.first?.id }
  private var vocabulary: PlaceVocabulary { householdID.map { PlaceVocabulary.make(householdID: $0, facets: facets, labels: labels, assignments: assignments) } ?? .empty }
  private var offers: [NewLensOfferGroup] {
    let context = PlaceQueryContext(vocabulary: vocabulary, labelIDs: [:], memberships: [:])
    let counts = PlaceQueryCounts(query: .init(), places: places, context: context)
    let kinds = PlaceKind.allCases.map { kind in
      NewLensOffer(name: kind.rawValue.capitalized, query: PlaceQuery(kinds: [kind]), count: counts.kinds[kind, default: 0])
    }
    let facets = vocabulary.facets.map { facet in
      NewLensOfferGroup(id: "facet-\(facet.id)", title: facet.name, offers: facet.labels.map { label in
        NewLensOffer(name: label.name, query: PlaceQuery(labelIDs: [label.id]), count: label.placeCount)
      })
    }
    let loose = vocabulary.looseLabels.map { label in
      NewLensOffer(name: label.name, query: PlaceQuery(labelIDs: [label.id]), count: label.placeCount)
    }
    let groups = [NewLensOfferGroup(id: "kinds", title: "Kinds", offers: kinds),
      NewLensOfferGroup(id: "loose", title: "Other labels", offers: loose)]
    let allGroups = [groups[0]] + facets + [groups[1]]
    return allGroups.map { group in
        NewLensOfferGroup(id: group.id, title: group.title,
          offers: group.offers.filter { $0.name.localizedCaseInsensitiveContains(search) })
      }
      .filter { !$0.offers.isEmpty }
  }
  var body: some View {
    NavigationStack {
      List {
        Section { TextField("Search", text: $search) }
        ForEach(offers) { group in
          Section(group.title) {
            ForEach(group.offers) { offer in
              Button("\(offer.name) · \(offer.count)") { Task { await create(offer.name, offer.query) } }
            }
          }
        }
        Section {
          Button("Custom…", systemImage: "slider.horizontal.3") {
            guard let householdID else { return }
            customQueryModel = PlaceQuerySheetModel(target: .newLens(householdID), scope: places,
              context: queryContext)
          }
        }
      }
      .navigationTitle("New lens")
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }
    .sheet(item: $customQueryModel) { sheetModel in
      PlaceQuerySheet(model: sheetModel, lensModel: model, onCreated: created)
    }
  }
  private var queryContext: PlaceQueryContext {
    PlaceQueryContext(vocabulary: vocabulary,
      labelIDs: Dictionary(grouping: assignments, by: \.placeID).mapValues { Set($0.map(\.labelID)) },
      memberships: PlaceListMembershipProjection.make(lists: lists, entries: entries), lists: lists)
  }
  private func create(_ name: String, _ query: PlaceQuery) async {
    guard let householdID else { return }
    do { let lens = try await model.create(householdID: householdID, name: name, query: query); created(lens) }
    catch { model.show(.error(error.localizedDescription)) }
  }
}

struct PlaceQuerySheet: View {
  @Environment(\.dismiss) private var dismiss
  @Bindable var model: PlaceQuerySheetModel
  let lensModel: LensModel
  let onCreated: (PlaceLens) -> Void

  var body: some View {
    NavigationStack {
      List {
        if let note = model.note {
          Section { Label(note, systemImage: "exclamationmark.triangle").font(.callout) }
        }
        Section("Name") {
          TextField("Match place names", text: Binding(get: { model.nameMatch }, set: model.setText))
        }
        if model.isShelf {
          Section("Shelf title") { TextField("Leave empty to use the query", text: $model.shelfTitle) }
        }
        Section("Places") { Text("\(model.matchingCount) places") }
        if !model.missingProblems.isEmpty {
          Section("Remove missing values to save") {
            ForEach(model.missingProblems) { problem in
              Button {
                model.remove(problem)
              } label: {
                Label(missingTitle(problem), systemImage: "xmark.circle.fill")
                  .foregroundStyle(.red)
              }
              .buttonStyle(.plain)
            }
          }
        }
        queryChoices
      }
      .navigationTitle(title)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", action: save).disabled(!model.canSave)
        }
      }
    }
  }

  @ViewBuilder private var queryChoices: some View {
    let counts = model.counts
    Section("Kind") {
      chipGrid(PlaceKind.allCases.map { kind in
        QueryChoiceChip(id: "kind-\(kind.rawValue)", title: kind.rawValue.capitalized, count: counts.kinds[kind, default: 0],
          isSelected: model.query.kinds.contains(kind), action: { model.toggle(kind) })
      })
    }
    if model.showsMeals {
      Section("Meal") {
        chipGrid(Meal.allCases.map { meal in
          QueryChoiceChip(id: "meal-\(meal.rawValue)", title: meal.title, count: counts.meals[meal, default: 0],
            isSelected: model.query.meals.contains(meal), action: { model.toggle(meal) })
        })
      }
    }
    Section("Standing") {
      chipGrid(PlaceQueryStanding.allCases.map { standing in
        QueryChoiceChip(id: "standing-\(standing.rawValue)", title: standing.title, count: counts.standings[standing, default: 0],
          isSelected: model.query.standings.contains(standing), action: { model.toggle(standing) })
      })
    }
    if !model.context.lists.isEmpty {
      Section("Lists") {
        chipGrid(model.context.lists.sorted { PlaceListShortName.value(for: $0).localizedStandardCompare(PlaceListShortName.value(for: $1)) == .orderedAscending }
          .map { list in
            QueryChoiceChip(id: "list-\(list.id)", title: PlaceListShortName.value(for: list), count: counts.lists[list.id, default: 0],
              isSelected: model.query.listIDs.contains(list.id), action: { model.toggleList(list.id) })
          })
      }
    }
    ForEach(model.context.vocabulary.facets) { facet in
      Section(facet.name) {
        chipGrid(facet.labels.map { label in
          QueryChoiceChip(id: "label-\(label.id)", title: label.name, count: counts.labels[label.id, default: 0],
            isSelected: model.query.labelIDs.contains(label.id), action: { model.toggleLabel(label.id) })
        })
      }
    }
    if !model.context.vocabulary.looseLabels.isEmpty {
      Section("Other labels") {
        chipGrid(model.context.vocabulary.looseLabels.map { label in
          QueryChoiceChip(id: "label-\(label.id)", title: label.name, count: counts.labels[label.id, default: 0],
            isSelected: model.query.labelIDs.contains(label.id), action: { model.toggleLabel(label.id) })
        })
      }
    }
  }

  private func chipGrid(_ chips: [QueryChoiceChip]) -> some View {
    return LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 8) {
      ForEach(chips) { chip in
        Button(action: chip.action) {
          HStack(spacing: 8) {
            Text(chip.title).lineLimit(1)
            Spacer(minLength: 0)
            Text("\(chip.count)").monospacedDigit()
          }
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(chip.isSelected ? .accentColor : .gray)
        .opacity(chip.count == 0 && !chip.isSelected ? 0.45 : 1)
      }
    }
    .padding(.vertical, 4)
  }

  private var title: String {
    switch model.target {
    case .base: "Edit base"
    case .shelf: "Edit shelf"
    case .customShelf: "Custom shelf"
    case .newLens: "Custom lens"
    }
  }

  private func missingTitle(_ problem: PlaceQueryProblem) -> String {
    switch problem { case .missingLabel: "Missing label"; case .missingList: "Missing list" }
  }

  private func save() {
    Task {
      do {
        let lens = try await model.save(using: lensModel)
        switch model.target {
        case .newLens: break
        case .base, .shelf, .customShelf: lensModel.show(nil)
        }
        dismiss()
        if let lens { onCreated(lens) }
      } catch { lensModel.show(.error(error.localizedDescription)) }
    }
  }
}

private extension PlaceQueryStanding {
  var title: String {
    switch self { case .toTry: "To try"; case .tried: "Tried"; case .notForUs: "Not for us" }
  }
}

private struct QueryChoiceChip: Identifiable {
  var id: String
  var title: String
  var count: Int
  var isSelected: Bool
  var action: () -> Void
}

private struct NewLensOffer: Identifiable {
  var name: String
  var query: PlaceQuery
  var count: Int
  var id: String { (try? query.encode()) ?? name }
}

private struct NewLensOfferGroup: Identifiable {
  var id: String
  var title: String
  var offers: [NewLensOffer]
}
