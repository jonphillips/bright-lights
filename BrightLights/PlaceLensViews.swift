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
    let coverIDs = PlaceMosaic.coverIDs(places: mosaicPlaces, coverIDsByPlaceID: covers.mapValues(\.id))
    NavigationLink(value: ListsRoute.lens(lens.id)) {
      VStack(alignment: .leading, spacing: 8) {
        if coverIDs.count == 1, let coverID = coverIDs.first,
          let place = mosaicPlaces.first(where: { covers[$0.id]?.id == coverID }) {
          PlaceImageThumbnail(cover: covers[place.id], symbol: place.kind.symbol)
            .frame(maxWidth: .infinity).frame(height: 132)
        } else if !coverIDs.isEmpty {
          LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 3) {
          ForEach(coverIDs, id: \.self) { coverID in
              if let place = mosaicPlaces.first(where: { covers[$0.id]?.id == coverID }) {
                PlaceImageThumbnail(cover: covers[place.id], symbol: place.kind.symbol).frame(height: 68)
              }
          }
          }
        } else {
          Image(systemName: mosaicPlaces.first?.kind.symbol ?? "line.3.horizontal.decrease.circle")
            .frame(maxWidth: .infinity).frame(height: 132)
        }
        HStack(spacing: 10) {
          ZStack {
            Circle().stroke(.quaternary, lineWidth: 5)
            Circle().trim(from: 0, to: evaluation.score.total == 0 ? 0 : min(1, Double(evaluation.score.been) / Double(evaluation.score.total)))
              .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(evaluation.score.been)").font(.caption.weight(.semibold))
          }.frame(width: 38, height: 38)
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
  @Bindable var model: LensModel
  @State private var mapSelection: MapSelection<Place.ID>?
  @State private var nameDraft = ""
  @State private var shelfTitles: [UUID: String] = [:]
  @FocusState private var focusedShelfID: UUID?
  @State private var selectedFilter = ListPlaceFilter.all
  @State private var mapCamera: MapCameraPosition = .region(MKCoordinateRegion(
    center: CLLocationCoordinate2D(latitude: 40.72, longitude: -73.96), span: MKCoordinateSpan(latitudeDelta: 0.22, longitudeDelta: 0.22)
  ))
  @Shared(.appStorage("brightLightsPlaceOpenFilter")) private var openFilterRaw = ""
  @Shared(.currentPersonID) private var currentPersonIDString = ""
  @Dependency(\.date.now) private var dateNow
  let lensID: UUID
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
  private var beenBinding: Binding<Place?> {
    Binding(get: { if case let .been(place) = model.destination { place } else { nil } },
      set: { if $0 == nil { model.show(nil) } })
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
            // The fields leave with edit mode, so save what's still being typed.
            if let focusedShelfID { Task { await saveShelfTitle(focusedShelfID) } }
            if nameDraft != lens?.name { Task { await renameLens() } }
            model.doneButtonTapped()
          } else {
            model.editButtonTapped()
          }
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
    .sheet(item: beenBinding) { place in
      BeenSheet(place: place) { verdict, day, meal in Task { await recordBeen(place, verdict: verdict, visitDay: day, meal: meal) } }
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
    return ScrollView {
      VStack(alignment: .leading, spacing: 14) {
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
        if case let .broken(problems) = evaluation.base {
          ContentUnavailableView("This lens’s base names a label or list that’s gone", systemImage: "exclamationmark.triangle", description: Text(problems.map(problemName).joined(separator: ", ")))
        } else if model.browseMode == .map {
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
            } else if case let .broken(problems) = shelf.state {
              HStack {
                VStack(alignment: .leading) {
                  Text(shelf.title).font(.headline)
                  Text(problems.map(brokenShelfMessage).formatted()).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Remove", systemImage: "trash", role: .destructive) { Task { await removeShelf(shelf.shelf.id) } }
              }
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
        Annotation(place.name, coordinate: coordinate, anchor: .bottom) {
          Button { model.show(.card(place.id, .pin)) } label: {
            Image(systemName: place.kind.symbol).foregroundStyle(.white)
              .frame(width: 34, height: 34).background(PlacePinTint.color(for: place, today: dateNow), in: Circle())
          }
          .buttonStyle(.plain)
          .popover(item: cardDestination(for: place.id, anchor: .pin)) { destination in placeCard(destination) }
        }
        .annotationTitles(.hidden)
      }
    }
    .frame(minHeight: 420)
    .overlay { if visiblePlaces.isEmpty { ContentUnavailableView("No places to map", systemImage: "map") } }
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
    case .newer: "This shelf was made by a newer Bright Lights"
    }
  }

  private func editContent(_ lens: PlaceLens, _ evaluation: PlaceLensEvaluation) -> some View {
    let basePlaces: [Place] = if case let .places(rows) = evaluation.base { rows } else { [] }
    let suggestions = PlaceLensSuggestions.make(basePlaces: basePlaces,
      existingShelves: shelves.filter { $0.lensID == lensID }, context: context)
    let suggestionGroups = suggestions.reduce(into: [PlaceLensSuggestionGroup]()) { groups, suggestion in
      if !groups.contains(suggestion.group) { groups.append(suggestion.group) }
    }
    let list = List {
      Section("Lens") { TextField("Name", text: $nameDraft).onSubmit { Task { await renameLens() } }; Text("\(evaluation.score.been) of \(evaluation.score.total)") }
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
              Text(problems.map(PlaceLensEvaluation.problemTitle).formatted()).font(.caption).foregroundStyle(.secondary)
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

  private func placeRow(_ place: Place) -> some View {
    Button { model.show(.card(place.id, .row)) } label: { HStack { PlaceImageThumbnail(cover: covers[place.id], symbol: place.kind.symbol); Text(place.name).font(.headline); Spacer(); Text(place.standing == .notForUs ? "Not for us" : "").font(.caption).foregroundStyle(.secondary) } }
      .buttonStyle(.plain)
      .popover(item: cardDestination(for: place.id, anchor: .row)) { destination in placeCard(destination) }
      .swipeActions(edge: .trailing) {
        if case .toTry = place.standing {
          Button("Been", systemImage: "checkmark") { Task { await beginBeen(place) } }.tint(.green)
        }
      }
  }

  private func tile(_ place: Place) -> some View {
    Button { model.show(.card(place.id, .row)) } label: {
      VStack(alignment: .leading, spacing: 5) {
        PlaceImageThumbnail(cover: covers[place.id], symbol: place.kind.symbol).frame(width: 150, height: 100)
        Text(place.name).font(.caption).lineLimit(2)
        Circle().fill(PlacePinTint.color(for: place, today: dateNow)).frame(width: 8, height: 8)
      }
    }.buttonStyle(.plain)
      .popover(item: cardDestination(for: place.id, anchor: .row)) { destination in placeCard(destination) }
  }

  private func cardDestination(for placeID: UUID, anchor: PlaceCardAnchor) -> Binding<LensModel.Destination?> {
    Binding(get: {
      if case let .card(id, currentAnchor) = model.destination, id == placeID, currentAnchor == anchor { model.destination }
      else { nil }
    }, set: { if $0 == nil { model.show(nil) } })
  }

  @ViewBuilder private func placeCard(_ destination: LensModel.Destination) -> some View {
    if case let .card(id, _) = destination, let place = places.first(where: { $0.id == id }) {
      let linked = entries.filter { $0.placeID == id }.compactMap { entry in
        lists.first(where: { $0.id == entry.listID }).map { PlaceCardListEntry(entry: entry, list: $0) }
      }
      PlaceCard(place: place, content: PlaceCardContent(place: place, entries: linked, listContext: nil, today: dateNow), cover: covers[id]) {
        model.show(.openPlace(place))
      }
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

  private func count(_ state: PlaceLensPlaces) -> String {
    switch state {
    case let .places(rows): "\(rows.count)"
    case .empty: "0"
    case let .broken(problems): problems.map(PlaceLensEvaluation.problemTitle).formatted()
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
    guard !name.isEmpty else { nameDraft = lens?.name ?? ""; return }
    do { try await model.rename(id: lensID, name: name) }
    catch { model.show(.error(error.localizedDescription)) }
  }
  private func deleteLens() async { do { try await model.delete(id: lensID); router.listsPath.removeAll() } catch { model.show(.error(error.localizedDescription)) } }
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
  @State private var search = ""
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
  private var errorMessage: String? { if case let .error(message) = model.destination { message } else { nil } }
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
      }
      .navigationTitle("New lens")
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }
    .alert("Couldn't create lens", isPresented: Binding(
      get: { errorMessage != nil }, set: { if !$0 { model.show(nil) } }
    )) {
      Button("OK", role: .cancel) { model.show(nil) }
    } message: { if let errorMessage { Text(errorMessage) } }
  }
  private func create(_ name: String, _ query: PlaceQuery) async {
    guard let householdID else { return }
    do { let lens = try await model.create(householdID: householdID, name: name, query: query); created(lens) }
    catch { model.show(.error(error.localizedDescription)) }
  }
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
