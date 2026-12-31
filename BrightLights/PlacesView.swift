import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import MapKit
import MapPlacesKit
import IssueReporting
import SQLiteData
import Sharing
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct PlacesView: View {
  @Environment(\.scenePhase) private var scenePhase
  @FetchAll private var households: [Household]
  @FetchAll(Place.order(by: \.name)) private var places: [Place]
  @FetchAll(PlaceVisit.order(by: \.day)) private var visits: [PlaceVisit]
  @FetchAll private var placeLists: [PlaceList]
  @FetchAll private var placeListEntries: [PlaceListEntry]
  @FetchAll private var placeFacets: [PlaceFacet]
  @FetchAll private var placeLabels: [PlaceLabel]
  @FetchAll private var allLabelAssignments: [PlaceLabelAssignment]
  @FetchAll(PlaceImageCoverProjection.query) private var placeImageRows: [PlaceImageCoverRow]
  @State private var sharingStates: [UUID: HouseholdSharing] = [:]
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(AppRouter.self) private var router
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var dateNow
  @Dependency(\.uuid) private var uuid
  @Shared(.currentPersonID) private var currentPersonIDString
  @State private var apartmentRadius: NearRadius?
  @State private var destination: PlaceDestination?
  @State private var pendingOpenListID: UUID?
  @State private var chatInbox = ChatInboxModel()
  @State private var showingChatInbox = false
  @State private var selectedChatReview: ChatReviewRequest?
  @State private var deletingPlace: Place?
  #if os(iOS)
  @State private var location = DeviceLocationModel()
  @State private var nearbyCoordinate: DeviceCoordinate?
  #endif
  @State private var mapCamera: MapCameraPosition = .region(Self.initialMapRegion)
  @State private var visibleMapRegion: MKCoordinateRegion? = Self.initialMapRegion
  @State private var mapSearch = MapPlaceSearchModel(viewport: MapPlaceViewport(region: Self.initialMapRegion))
  @State private var mapSelection: MapSelection<Place.ID>?
  @State private var compactPresentation: PlacePane = .list
  @State private var placeSearch = ""
  @State private var mapsQuery = ""
  @State private var mapPressStartedAt: Date?
  @State private var mapPressStartLocation: CGPoint?
  @State private var didOpenResponsivenessPlace = false
  @State private var activeLabelAssignments: [PlaceLabelAssignment] = []
  @State private var errorMessage: String?
  @Shared(.appStorage("brightLightsPlaceKindFilter")) private var kindFilterRaw = PlaceFilter.Kind.all.rawValue
  @Shared(.appStorage("brightLightsPlaceMealFilter")) private var mealFilterRaw = PlaceFilter.MealChoice.any.rawValue
  @Shared(.appStorage("brightLightsPlaceOpenFilter")) private var openFilterRaw = ""
  @Shared(.appStorage("brightLightsPlaceStandingFilter")) private var standingFilterRaw = PlaceFilter.Standing.everything.rawValue
  @Shared(.appStorage("brightLightsShowNotForUsPlaces")) private var includesNotForUs = false
  @Shared(.appStorage("brightLightsHideOutOfSeason")) private var hidesOutOfSeason = false
  @Shared(.appStorage("brightLightsOnlyTryingForTable")) private var onlyTryingForTable = false
  @Shared(.appStorage("brightLightsPlaceListFilter")) private var listFilterRaw = PlaceFilter.ListChoice.anyPlace.storedValue
  @Shared(.appStorage("brightLightsPlaceLabelFilter")) private var labelFilterRaw = ""

  static let initialMapRegion = MKCoordinateRegion(
    center: CLLocationCoordinate2D(latitude: 40.72, longitude: -73.96),
    span: MKCoordinateSpan(latitudeDelta: 0.22, longitudeDelta: 0.22)
  )

  private var household: Household? {
    guard !households.isEmpty else { return nil }
    return Household.survivor(in: households) { sharingStates[$0.id, default: .private] }
  }
  private var projection: PlaceCheckSheet {
    if isSearchingPlaces, let household {
      return .searching(places, householdID: household.id, query: placeSearch, visits: visits,
        filter: placeFilter, today: dateNow)
    }
    return PlaceCheckSheet(places: householdPlaces, visits: visits, filter: placeFilter, today: dateNow)
  }
  private var isSearchingPlaces: Bool {
    horizontalSizeClass == .compact && compactPresentation == .list
      && !placeSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
  private var placeImageCovers: [UUID: PlaceImageCover] {
    PlaceImageCoverProjection.make(placeImageRows)
  }
  private var vocabulary: PlaceVocabulary {
    guard let household else { return .empty }
    return PlaceVocabulary.make(householdID: household.id, facets: placeFacets, labels: placeLabels,
      assignments: activeLabelAssignments)
  }
  private var selectedLabelIDs: Set<UUID> {
    Set(labelFilterRaw.split(separator: ",").compactMap { UUID(uuidString: String($0)) })
  }
  private var neighborhoodFacetIDs: Set<UUID> {
    Set(placeFacets.filter { $0.seedKey == .neighborhood }.map(\.id))
  }
  private var neighborhoodLabelIDs: Set<UUID> {
    Set(placeLabels.filter { $0.facetID.map(neighborhoodFacetIDs.contains) == true }.map(\.id))
  }
  private var neighborhoodLabels: [PlaceLabel] {
    let placeIDs = Set(householdPlaces.map(\.id))
    let assignedIDs = Set(allLabelAssignments.filter { placeIDs.contains($0.placeID) }.map(\.labelID))
    return placeLabels.filter { neighborhoodLabelIDs.contains($0.id) && assignedIDs.contains($0.id) }
  }
  private var neighborhoodOrder: NeighborhoodLabelOrder { NeighborhoodFilter.order(neighborhoodLabels) }
  private var chosenNeighborhoodLabels: [PlaceLabel] {
    placeLabels.filter { neighborhoodLabelIDs.contains($0.id) && selectedLabelIDs.contains($0.id) }
  }

  private var placeFilter: PlaceFilter {
    PlaceFilter(
      kind: kindFilter, meal: mealFilter, standing: standingFilter,
      includesNotForUs: includesNotForUs, hidesOutOfSeason: hidesOutOfSeason, onlyTryingForTable: onlyTryingForTable,
      listChoice: listChoice, memberships: listMemberships, lists: placeLists, today: dateNow,
      selectedLabelIDs: selectedLabelIDs,
      labelIDs: Dictionary(grouping: activeLabelAssignments, by: \.placeID).mapValues { Set($0.map(\.labelID)) },
      vocabulary: vocabulary, open: openDay, near: nearness
    )
  }
  #if os(iOS)
  private var nearRadius: NearRadius? { location.nearRadius }
  #endif

  private var nearness: PlaceNearness? {
    if let apartmentRadius, let apartment = household?.apartment {
      return PlaceNearness(latitude: apartment.latitude, longitude: apartment.longitude, radius: apartmentRadius)
    }
    #if os(iOS)
    guard let nearRadius, let nearbyCoordinate else { return nil }
    return PlaceNearness(latitude: nearbyCoordinate.latitude, longitude: nearbyCoordinate.longitude, radius: nearRadius)
    #else
    return nil
    #endif
  }
  private var assignmentQueryLabelIDs: Set<UUID> {
    guard !selectedLabelIDs.isEmpty, let household else { return [] }
    let vocabulary = PlaceVocabulary.make(householdID: household.id, facets: placeFacets, labels: placeLabels,
      assignments: [])
    return Set(vocabulary.survivorIDs.compactMap { rawID, survivorID in
      selectedLabelIDs.contains(survivorID) ? rawID : nil
    })
  }
  private var listMemberships: [UUID: [PlaceListMembership]] {
    PlaceListMembershipProjection.make(lists: placeLists, entries: placeListEntries)
  }
  private var uniquePlaceLists: [PlaceList] { PlaceListSurvivors.uniqueLists(placeLists) }
  private var listChoice: PlaceFilter.ListChoice {
    PlaceFilter.ListChoice(storedValue: listFilterRaw, lists: uniquePlaceLists)
  }
  private var kindFilter: PlaceFilter.Kind {
    get { PlaceFilter.Kind(rawValue: kindFilterRaw) ?? .all }
    nonmutating set { $kindFilterRaw.withLock { $0 = newValue.rawValue } }
  }
  private var mealFilter: PlaceFilter.MealChoice {
    get { PlaceFilter.MealChoice(rawValue: mealFilterRaw) ?? .any }
    nonmutating set { $mealFilterRaw.withLock { $0 = newValue.rawValue } }
  }
  private var openDay: PlaceFilter.OpenDay? {
    get { openFilterRaw.isEmpty ? nil : PlaceFilter.OpenDay(storedValue: openFilterRaw) }
    nonmutating set { $openFilterRaw.withLock { $0 = newValue?.storedValue ?? "" } }
  }
  private var standingFilter: PlaceFilter.Standing {
    get { PlaceFilter.Standing(rawValue: standingFilterRaw) ?? .everything }
    nonmutating set { $standingFilterRaw.withLock { $0 = newValue.rawValue } }
  }
  private var framingKey: PlaceMapFilterKey {
    PlaceMapFilterKey(kind: kindFilterRaw, meal: mealFilterRaw, standing: standingFilterRaw,
      open: openFilterRaw, list: listFilterRaw, labels: labelFilterRaw,
      includesNotForUs: includesNotForUs, hidesOutOfSeason: hidesOutOfSeason, onlyTryingForTable: onlyTryingForTable)
  }
  private func frameMap() {
    let pins = PlaceMapPins.visiblePlaces(filteredPlaces: projection.filteredPlaces, cardPlace: openMapCardPlace)
    if apartmentRadius != nil, let apartment = household?.apartment,
      let region = MKCoordinateRegion.framing(pins, latitude: apartment.latitude, longitude: apartment.longitude) {
      withAnimation { mapCamera = .region(region) }
      return
    }
    #if os(iOS)
    if nearRadius != nil, let nearbyCoordinate {
      if let region = MKCoordinateRegion.framing(pins, including: nearbyCoordinate) {
        withAnimation { mapCamera = .region(region) }
      }
      return
    }
    #endif
    if let region = MKCoordinateRegion.framing(pins) { withAnimation { mapCamera = .region(region) } }
  }

  private var isFoodSelected: Bool { kindFilter == .food }
  private var householdPlaces: [Place] {
    let householdID = household?.id
    return places.filter { $0.householdID == householdID }
  }
  private var selectedPlaceID: Place.ID? {
    if case let .dossier(id) = destination { id } else { nil }
  }
  private var openMapCardPlace: Place? {
    householdPlaces.first { $0.id == selectedPlaceID }
  }
  private var isMapItemDestination: Bool {
    if case .mapItem = destination { true }
    else if case .searchMapItem = destination { true }
    else { false }
  }

  private var chatBannerTitle: String {
    if chatInbox.entries.isEmpty { return "From Chat · Recent" }
    if chatInbox.entries.count == 1, case let .places(_, _, url) = chatInbox.entries[0],
      let progress = chatInbox.matching.progress[url] {
      return "From Chat · \(MatchingProgress.short(done: progress.done, total: progress.total, toCheck: progress.toCheck))"
    }
    if chatInbox.entries.count == 1, case let .refresh(contract, _, _) = chatInbox.entries[0] {
      return "From Chat · Refresh · \(contract.places.count) places"
    }
    return "From Chat · \(chatInbox.entries.count) \(chatInbox.entries.count == 1 ? "set" : "sets")"
  }

  var body: some View {
    #if DEBUG
      let _ = ResponsivenessWorkload.current.map { _ in Self._logChanges() }
    #endif
    let projection = self.projection
    let visibleMapPlaces = PlaceMapPins.visiblePlaces(
      filteredPlaces: projection.filteredPlaces, cardPlace: openMapCardPlace
    )
    VStack(spacing: 0) {
      if !isSearchingPlaces && (!chatInbox.entries.isEmpty || !chatInbox.recentRefreshes.isEmpty) {
        Button {
          if chatInbox.entries.count == 1 {
            switch chatInbox.entries[0] {
            case let .places(contract, _, url):
              chatInbox.matching.prioritize(url)
              selectedChatReview = ChatReviewRequest(places: contract, fileURL: url)
            case let .refresh(contract, _, url): selectedChatReview = ChatReviewRequest(refresh: contract, fileURL: url)
            case .unreadable: showingChatInbox = true
            }
          } else { showingChatInbox = true }
        } label: {
          Label(chatBannerTitle,
            systemImage: "bubble.left.and.text.bubble.right")
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(Color.accentColor.opacity(0.10))
        }
        .buttonStyle(.plain)
      }
      if !isSearchingPlaces { filterBar }
      PlaceMapSplitView(place: openMapCardPlace, onClose: { destination = nil }, list: {
        VStack(spacing: 0) {
          if horizontalSizeClass == .compact {
            if !isSearchingPlaces {
              Picker("Places view", selection: $compactPresentation) {
                ForEach(PlacePane.allCases) { pane in Text(pane.title).tag(pane) }
              }
              .pickerStyle(.segmented)
              .padding(.horizontal)
              .padding(.vertical, 8)
            }
            if compactPresentation == .list { placeList(projection: projection) }
            else { instrumentedMapPane(places: visibleMapPlaces) }
          } else { placeList(projection: projection) }
        }
      }, map: { instrumentedMapPane(places: visibleMapPlaces) }, onOpenList: { id in
        destination = nil
        router.openList(id)
      })

    }
    .modifier(PhonePlacesBar(isPhone: horizontalSizeClass == .compact, showsList: compactPresentation == .list,
      query: $placeSearch))
    .background {
      if !assignmentQueryLabelIDs.isEmpty {
        PlaceLabelAssignmentObserver(labelIDs: assignmentQueryLabelIDs) { assignments in
          activeLabelAssignments = assignments
        }
        .frame(width: 0, height: 0)
      }
    }
    .onChange(of: framingKey, initial: true) { _, _ in frameMap() }
    .onChange(of: households, initial: true) { _, _ in
      let states = withErrorReporting("Couldn't read household sharing.") {
        try database.read { db in try Household.sharingStates(in: db) }
      }
      if let states { sharingStates = states }
    }
    .onChange(of: apartmentRadius) { _, radius in
      if radius != nil, let apartment = household?.apartment,
        let region = MKCoordinateRegion.framing(projection.filteredPlaces, latitude: apartment.latitude,
          longitude: apartment.longitude) {
        withAnimation { mapCamera = .region(region) }
      } else if let region = MKCoordinateRegion.framing(projection.filteredPlaces) {
        withAnimation { mapCamera = .region(region) }
      }
    }
    .onChange(of: household) { old, new in
      if old?.id != new?.id { frameMap() }
      guard old?.apartment != new?.apartment else { return }
      guard let apartment = new?.apartment else { apartmentRadius = nil; return }
      if apartmentRadius != nil,
        let region = MKCoordinateRegion.framing(projection.filteredPlaces, latitude: apartment.latitude,
          longitude: apartment.longitude) {
        withAnimation { mapCamera = .region(region) }
      }
    }
    #if os(iOS)
    .task(id: location.isFollowing) {
      if location.isFollowing { await location.followCoordinate() }
    }
    .onChange(of: location.coordinate) { _, coordinate in
      guard let coordinate else { nearbyCoordinate = nil; return }
      if let old = nearbyCoordinate,
        !PlaceNearness.shouldRefresh(from: (old.latitude, old.longitude), to: (coordinate.latitude, coordinate.longitude)) {
        return
      }
      let firstFix = nearbyCoordinate == nil
      nearbyCoordinate = coordinate
      if firstFix, nearRadius != nil { frameNearby() }
    }
    .onChange(of: nearRadius) { _, radius in
      if radius != nil {
        frameNearby()
      } else {
        nearbyCoordinate = nil
        guard apartmentRadius == nil else { return }
        if let region = MKCoordinateRegion.framing(projection.filteredPlaces) {
          withAnimation { mapCamera = .region(region) }
        }
      }
    }
    #endif
    .onChange(of: selectedPlaceID) { _, _ in
      if let place = openMapCardPlace {
        PlaceMapFocus.pan(to: place, camera: $mapCamera, region: visibleMapRegion)
      }
    }
    .navigationTitle("Places")
    .sheet(isPresented: $showingChatInbox) {
      NavigationStack { ChatInboxListView(model: chatInbox) }
    }
    .sheet(item: $selectedChatReview) { request in
      NavigationStack {
        switch request.content {
        case let .places(contract): ListImportReviewView(chatContract: contract, fileURL: request.fileURL,
          matching: chatInbox.matching, onChatClaim: claimChatFile)
        case let .refresh(contract): RefreshReviewView(contract: contract, fileURL: request.fileURL,
          onClaim: claimChatFile, sourceText: request.sourceText, onAccepted: { await chatInbox.refreshRecent() })
        }
      }
    }
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button("Add place", systemImage: "plus") { mapsQuery = ""; destination = .search }
          .disabled(household == nil)
      }
      ToolbarItem {
        Menu {
          Button("From Chat", systemImage: "bubble.left.and.text.bubble.right") { showingChatInbox = true }
          Button("Paste from Chat", systemImage: "doc.on.clipboard") { pasteChat() }
        } label: { Image(systemName: "ellipsis") }
      }
    }
    .onChange(of: router.pendingPlaceID, initial: true) { _, id in
      if let id {
        router.pendingPlaceID = nil
        destination = .dossier(id)
      }
    }
    .sheet(item: searchDestination, onDismiss: { mapsQuery = "" }) { _ in
      NavigationStack { AddPlaceView(householdID: household?.id, initialQuery: mapsQuery) { place in destination = .detail(place) } }
    }
    .sheet(item: detailDestination, onDismiss: {
      if let id = pendingOpenListID { pendingOpenListID = nil; router.openList(id) }
    }) { place in
      NavigationStack { PlaceDetailView(place: place, onOpenList: { pendingOpenListID = $0 }) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("place-detail-sheet")
    }
    .confirmationDialog("Delete \(deletingPlace?.name ?? "place")?", isPresented: Binding(
      get: { deletingPlace != nil }, set: { if !$0 { deletingPlace = nil } }
    ), titleVisibility: .visible) {
      Button("Delete place and visits", role: .destructive) { deletePlace(deletingPlace) }
      Button("Cancel", role: .cancel) { deletingPlace = nil }
    }
    .sheet(item: labelFilterDestination) { _ in
      NavigationStack {
        // Neighborhood has its own chip, so the sheet neither lists it nor clears it.
        PlaceLabelFilterSheetContent(householdID: household?.id,
          facets: placeFacets.filter { $0.seedKey != .neighborhood },
          labels: placeLabels.filter { !neighborhoodLabelIDs.contains($0.id) },
          selectedIDs: Binding(
          get: { selectedLabelIDs.subtracting(neighborhoodLabelIDs) }, set: { value in
            let kept = value.subtracting(neighborhoodLabelIDs).union(selectedLabelIDs.intersection(neighborhoodLabelIDs))
            $labelFilterRaw.withLock { $0 = kept.sorted { $0.uuidString < $1.uuidString }.map(\.uuidString).joined(separator: ",") }
          }
        ))
      }
      #if os(iOS)
      .presentationDetents([.medium, .large])
      #endif
    }
    .alert("Places", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
    .onChange(of: isMapItemDestination) { oldValue, newValue in
      guard oldValue, !newValue, mapSelection?.feature != nil else { return }
      mapSelection = nil
    }
    .onChange(of: openMapCardPlace?.id) { _, openID in
      if let selectedID = mapSelection?.value, selectedID != openID { mapSelection = nil }
    }
    .onChange(of: mapSelection) { _, selection in
      guard let selection else { return }
      dismissSearchMapPlace()
      if let id = selection.value {
        destination = .dossier(id)
      } else if let feature = selection.feature, feature.kind == .pointOfInterest {
        if let place = PlaceMapAction.ownedPlace(at: feature.coordinate, savedPlaces: householdPlaces) {
          mapSelection = nil
          destination = .dossier(place.id)
        } else {
          Task { await handleMapFeature(feature) }
        }
      }
    }
    .task { await chatInbox.prepare() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        #if os(iOS)
        location.refresh()
        #endif
        Task { await chatInbox.prepare() }
      }
    }
    #if DEBUG
      .task(id: places.count) {
        guard ResponsivenessWorkload.current != nil, ResponsivenessWorkload.mapBehindDetail,
          !didOpenResponsivenessPlace,
          let place = places.first(where: { $0.id == UUID(uuidString: "00000000-0000-4000-8000-000000000200")! })
        else { return }
        didOpenResponsivenessPlace = true
        ResponsivenessWorkload.logger.info("Opening seeded detail for \(ResponsivenessWorkload.current?.rawValue ?? "unknown", privacy: .public)")
        destination = .detail(place)
      }
    #endif
  }

  private func pasteChat() {
#if os(iOS)
    let text = UIPasteboard.general.string
#else
    let text = NSPasteboard.general.string(forType: .string)
#endif
    guard let text else { errorMessage = "The clipboard has no text."; return }
    do { selectedChatReview = try ChatReviewRequest.decodePaste(text) }
    catch { errorMessage = error.localizedDescription }
  }

  private func claimChatFile(_ url: URL) {
    Task {
      do { try await chatInbox.claim(url) }
      catch { errorMessage = error.localizedDescription }
    }
  }

  private func placeList(projection: PlaceCheckSheet) -> some View {
    List {
      if household == nil {
        ContentUnavailableView("Places unavailable", systemImage: "mappin.and.ellipse")
      } else {
        if projection.missingMealsCount > 0 {
          Section {
            HStack(alignment: .firstTextBaseline) {
              Text("\(projection.missingMealsCount) food places have no meals set")
                .font(.subheadline).foregroundStyle(.secondary)
              Spacer(minLength: 8)
              Button("Fill them in") {
                if let place = projection.placesMissingMeals.first { destination = .detail(place) }
              }
              .font(.subheadline.weight(.semibold))
            }
          }
        }
        if showsLocationLoading && !isSearchingPlaces {
          ProgressView("Finding where you are…")
        } else if isSearchingPlaces && projection.groups.isEmpty {
          ContentUnavailableView {
            Label("No saved place matches “\(placeSearch.trimmingCharacters(in: .whitespacesAndNewlines))”", systemImage: "magnifyingglass")
          } actions: {
            Button("Search Apple Maps") { mapsQuery = placeSearch; destination = .search }
          }
        } else if projection.groups.isEmpty, let radius = activeNearRadius {
          ContentUnavailableView {
            Label("Nothing within \(radius.title).", systemImage: "location")
          } actions: {
            if radius != .mile { widenNearRadius() }
          }
        } else if projection.groups.isEmpty {
          ContentUnavailableView {
            Label("No places", systemImage: "mappin.and.ellipse")
          } description: {
            Text("Try another filter or add a place from Apple Maps.")
          } actions: {
            Button("Add place", systemImage: "plus") { destination = .search }
              .buttonStyle(.borderedProminent)
          }
        } else {
          let covers = placeImageCovers
          ForEach(projection.groups) { group in
            Section(group.title) {
              ForEach(group.rows) { row in
                Button {
                  destination = .dossier(row.place.id)
                } label: {
                  PlaceCheckSheetRowView(row: row, cover: covers[row.place.id])
                    .padding(.vertical, 3)
                    .background(selectedPlaceID == row.place.id ? Color.accentColor.opacity(0.08) : .clear)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .id(row.place.id)
                .contextMenu {
                  if row.place.canTryForTable {
                    Toggle("Try for a table", isOn: Binding(get: { row.place.triesForTableSince != nil },
                      set: { setTrying($0, for: row.place) }))
                  }
                }
                .swipeActions(edge: .trailing) {
                  Button("Not for us", systemImage: "xmark.circle") { markNotForUs(row.place) }
                    .tint(.orange)
                  Button("Delete", systemImage: "trash") { deletingPlace = row.place }.tint(.red)
                }
                .listRowBackground(selectedPlaceID == row.place.id ? Color.accentColor.opacity(0.08) : nil)
              }
            }
          }
        }
      }
    }
    .modifier(PlacesListStyleModifier())
  }

  private func markerTint(for place: Place) -> Color {
    let base = place.standing == .notForUs ? Color.gray : Color.accentColor
    switch PlaceSeason.resolve(place.when, today: dateNow) {
    case .outOfSeason, .ended: return base.opacity(0.5)
    default: return base
    }
  }

  private var activeNearRadius: NearRadius? {
    #if os(iOS)
    apartmentRadius ?? nearRadius
    #else
    apartmentRadius
    #endif
  }

  private var showsLocationLoading: Bool {
    #if os(iOS)
    nearRadius != nil && nearbyCoordinate == nil
    #else
    false
    #endif
  }

  private func widenNearRadius() -> some View {
    Button("Within 1 mi") {
      if apartmentRadius != nil {
        apartmentRadius = .mile
      } else {
        #if os(iOS)
        location.setNearRadius(.mile)
        #endif
      }
    }
  }

  private var apartmentChip: some View {
    Menu {
      Button("Off") { apartmentRadius = nil }
      ForEach(NearRadius.allCases, id: \.self) { radius in
        Button {
          apartmentRadius = radius
          #if os(iOS)
          location.setNearRadius(nil)
          #endif
        } label: {
          if apartmentRadius == radius { Label("Within \(radius.title)", systemImage: "checkmark") }
          else { Text("Within \(radius.title)") }
        }
      }
    } label: {
      PlaceFilterMenuLabel(title: "Near the apartment", selected: apartmentRadius != nil, symbol: "house")
    }.accessibilityIdentifier("places-near-apartment")
  }

  #if os(iOS)
  private var nearMeChip: some View {
    Group {
      switch location.state {
      case .offered, .asking:
        PlaceFilterChip(title: "Near me", symbol: "location", isSelected: false) {
          Task {
            await location.nearMeTapped()
            if location.nearRadius != nil { apartmentRadius = nil }
          }
        }
        .disabled(location.state == .asking)
      case .tracking:
        Menu {
          Button { location.setNearRadius(nil) } label: {
            if nearRadius == nil { Label("Off", systemImage: "checkmark") } else { Text("Off") }
          }
          ForEach(NearRadius.allCases, id: \.self) { radius in
            Button { apartmentRadius = nil; location.setNearRadius(radius) } label: {
              if nearRadius == radius { Label("Within \(radius.title)", systemImage: "checkmark") }
              else { Text("Within \(radius.title)") }
            }
          }
        } label: {
          PlaceFilterMenuLabel(title: nearRadius.map { "Within \($0.title)" } ?? "Near me",
            selected: nearRadius != nil, symbol: "location")
        }
      case .withheld:
        EmptyView()
      }
    }
  }

  private func frameNearby() {
    guard let coordinate = nearbyCoordinate, nearRadius != nil else { return }
    let pins = projection.filteredPlaces
    let region = MKCoordinateRegion.framing(pins, including: coordinate)
    if let region { withAnimation { mapCamera = .region(region) } }
  }
  #endif

  private func setListFilter(_ choice: PlaceFilter.ListChoice) {
    $listFilterRaw.withLock { $0 = choice.storedValue }
  }

  private var filterBar: some View {
    VStack(alignment: .leading, spacing: 10) {
      ScrollView(.horizontal) {
        HStack(spacing: 8) {
          ForEach(PlaceFilter.Kind.allCases, id: \.self) { filter in
            PlaceFilterChip(title: filter.title, symbol: filter.placeKind?.symbol, isSelected: kindFilter == filter) {
              kindFilter = filter
            }
            .accessibilityIdentifier("place-filter-kind-\(filter.rawValue)")
            .accessibilityValue(kindFilter == filter ? "Selected" : "Not selected")
          }
        }
        .padding(.horizontal)
      }
      .scrollIndicators(.hidden)
      ScrollView(.horizontal) {
        HStack(spacing: 8) {
          #if os(iOS)
          nearMeChip
          #endif
          if household?.apartment != nil { apartmentChip }
          Picker("Standing", selection: Binding(get: { standingFilter }, set: { standingFilter = $0 })) {
            ForEach(PlaceFilter.Standing.allCases, id: \.self) { filter in Text(filter.title).tag(filter) }
          }
          .pickerStyle(.segmented)
          .fixedSize()
          .accessibilityIdentifier("place-standing-filter")
          if isFoodSelected {
            Menu {
              ForEach(PlaceFilter.MealChoice.allCases, id: \.self) { filter in
                Button { mealFilter = filter } label: {
                  if mealFilter == filter { Label(filter.title, systemImage: "checkmark") } else { Text(filter.title) }
                }
                .accessibilityIdentifier("place-filter-meal-choice-\(filter.rawValue)")
              }
            } label: {
              PlaceFilterMenuLabel(title: PlaceFilter.ChipTitle.meal(mealFilter), selected: mealFilter != .any)
            }
            .accessibilityIdentifier("place-filter-meal-menu")
          }
          Menu {
            Button { openDay = nil } label: { if openDay == nil { Label("Any", systemImage: "checkmark") } else { Text("Any") } }
            Button { openDay = .today } label: { if openDay == .today { Label("Today", systemImage: "checkmark") } else { Text("Today") } }
            Divider()
            ForEach(PlaceFilter.OpenDay.weekdays, id: \.storedValue) { day in
              Button { openDay = day } label: { if openDay == day { Label(day.title, systemImage: "checkmark") } else { Text(day.title) } }
            }
          } label: {
            PlaceFilterMenuLabel(title: PlaceFilter.ChipTitle.open(openDay), selected: openDay != nil)
          }
          .accessibilityIdentifier("place-filter-open-menu")
          Menu {
            Button { setListFilter(.anyPlace) } label: {
              if listChoice == .anyPlace { Label("Any place", systemImage: "checkmark") } else { Text("Any place") }
            }
            Button { setListFilter(.onAnyList) } label: {
              if listChoice == .onAnyList { Label("On any list", systemImage: "checkmark") } else { Text("On any list") }
            }
            if !placeLists.isEmpty { Divider() }
            ForEach(uniquePlaceLists.sorted { NameOrder.areInIncreasingOrder(PlaceListShortName.value(for: $0),
              PlaceListShortName.value(for: $1)) }) { list in
              Button { setListFilter(.list(list.id)) } label: {
                let title = PlaceListShortName.value(for: list)
                if case let .list(id) = listChoice, id == list.id { Label(title, systemImage: "checkmark") } else { Text(title) }
              }
            }
          } label: {
            PlaceFilterMenuLabel(title: PlaceFilter.ChipTitle.list(listChoice, lists: uniquePlaceLists), selected: listChoice != .anyPlace)
          }
          .accessibilityIdentifier("place-filter-list-menu")
          if !neighborhoodLabels.isEmpty {
            Menu {
              Button { selectNeighborhood(nil) } label: {
                if chosenNeighborhoodLabels.isEmpty { Label("Any", systemImage: "checkmark") } else { Text("Any") }
              }
              Divider()
              ForEach(neighborhoodOrder.likely) { label in neighborhoodChoice(label) }
              if !neighborhoodOrder.more.isEmpty {
                Menu("More") {
                  ForEach(neighborhoodOrder.more) { label in neighborhoodChoice(label) }
                }
              }
            } label: {
              PlaceFilterMenuLabel(title: NeighborhoodFilter.selectedName(chosenNeighborhoodLabels) ?? "Neighborhood",
                selected: !chosenNeighborhoodLabels.isEmpty, symbol: "mappin.and.ellipse")
            }
            .accessibilityIdentifier("place-filter-neighborhood-menu")
          }
          let nonNeighborhoodIDs = selectedLabelIDs.subtracting(neighborhoodLabelIDs)
          PlaceFilterChip(title: PlaceFilter.ChipTitle.labels(count: nonNeighborhoodIDs.count), symbol: "tag",
            isSelected: !nonNeighborhoodIDs.isEmpty) { destination = .labelFilter }
            .accessibilityIdentifier("place-filter-labels")
          Menu {
            Toggle("Not for us", isOn: Binding(get: { includesNotForUs }, set: { newValue in $includesNotForUs.withLock { $0 = newValue } }))
              .accessibilityIdentifier("place-filter-not-for-us")
            Toggle("Trying for a table", isOn: Binding(get: { onlyTryingForTable }, set: { value in $onlyTryingForTable.withLock { $0 = value } }))
              .accessibilityIdentifier("place-filter-trying-for-table")
            Toggle("Hide out of season", isOn: Binding(get: { hidesOutOfSeason }, set: { newValue in $hidesOutOfSeason.withLock { $0 = newValue } }))
              .accessibilityIdentifier("place-filter-hide-out-of-season")
          } label: {
            PlaceFilterMenuLabel(title: PlaceFilter.ChipTitle.filters(includesNotForUs: includesNotForUs,
              hidesOutOfSeason: hidesOutOfSeason, onlyTryingForTable: onlyTryingForTable), selected: includesNotForUs || hidesOutOfSeason || onlyTryingForTable,
              symbol: "line.3.horizontal.decrease")
          }
          .accessibilityIdentifier("place-filter-toggles-menu")
          if hasNarrowingFilters {
            PlaceFilterChip(title: "Clear", symbol: "xmark", isSelected: false, outlined: true, action: clearNarrowingFilters)
              .accessibilityIdentifier("place-filter-clear")
          }
        }
      }
      .scrollIndicators(.hidden)
      .padding(.horizontal, horizontalSizeClass == .regular ? 16 : 12)
    }
    .padding(.vertical, 10)
    .background(.bar)
    .overlay(alignment: .bottom) { Divider() }
  }

  @ViewBuilder private func neighborhoodChoice(_ label: PlaceLabel) -> some View {
    Button { selectNeighborhood(label.id) } label: {
      if chosenNeighborhoodLabels.contains(where: { $0.id == label.id }) {
        Label(label.name, systemImage: "checkmark")
      } else { Text(label.name) }
    }
  }

  private func selectNeighborhood(_ labelID: UUID?) {
    let selected = NeighborhoodFilter.selecting(labelID, neighborhoodIDs: neighborhoodLabelIDs, from: selectedLabelIDs)
    $labelFilterRaw.withLock { $0 = selected.sorted { $0.uuidString < $1.uuidString }.map(\.uuidString).joined(separator: ",") }
  }

  private var hasNarrowingFilters: Bool {
    mealFilter != .any || openDay != nil || listChoice != .anyPlace || !selectedLabelIDs.isEmpty
      || includesNotForUs || hidesOutOfSeason || onlyTryingForTable || activeNearRadius != nil
  }

  private func clearNarrowingFilters() {
    apartmentRadius = nil
    #if os(iOS)
    location.setNearRadius(nil)
    #endif
    mealFilter = .any
    openDay = nil
    setListFilter(.anyPlace)
    $labelFilterRaw.withLock { $0 = "" }
    $includesNotForUs.withLock { $0 = false }
    $hidesOutOfSeason.withLock { $0 = false }
    $onlyTryingForTable.withLock { $0 = false }
  }

  private func mapPane(places: [Place]) -> some View {
    VStack(spacing: 0) {
      if let candidate = pendingMapPlace {
        let action = PlaceMapAction.resolve(candidate: candidate, savedPlaces: householdPlaces)
        HStack {
          Spacer()
          Button(action.title, systemImage: action.systemImage) {
            switch action {
            case let .open(existing):
              Task { await openPlaceFromMapPresentation(existing) }
            case .add:
              Task { await addPendingMapPlace(candidate) }
            }
          }
          .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.bar)
      }
      MapReader { proxy in
        Map(position: $mapCamera, selection: $mapSelection) {
          #if os(iOS)
          if location.state == .tracking { UserAnnotation() }
          #endif
          if let apartment = household?.apartment {
            Annotation("The apartment", coordinate: CLLocationCoordinate2D(latitude: apartment.latitude,
              longitude: apartment.longitude), anchor: .bottom) {
              Image(systemName: "house.fill").padding(7).background(.regularMaterial, in: Circle())
            }.annotationTitles(.hidden)
          }
          ForEach(places.filter { $0.id != selectedPlaceID } + places.filter { $0.id == selectedPlaceID }) { place in
            let coordinate = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
            if selectedPlaceID == place.id {
              Annotation(place.name, coordinate: coordinate, anchor: .bottom) {
                Button {
                  destination = .dossier(place.id)
                } label: {
                  selectedPin(place).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("places-map-selected-pin-\(place.id.uuidString)")
              }
              .annotationTitles(.hidden)
              .tint(markerTint(for: place))
            } else {
              Group {
                Marker(place.name, systemImage: place.kind.symbol, coordinate: coordinate)
              }
              .tint(markerTint(for: place))
              .tag(MapSelection(place.id))
            }
          }
          if let candidate = pendingMapPlace {
            let action = PlaceMapAction.resolve(candidate: candidate, savedPlaces: householdPlaces)
            Annotation("", coordinate: CLLocationCoordinate2D(latitude: candidate.latitude, longitude: candidate.longitude), anchor: .top) {
              Button {
                switch action {
                case let .open(existing): Task { await openPlaceFromMapPresentation(existing) }
                case .add: Task { await addPendingMapPlace(candidate) }
                }
              } label: { Label(action.title, systemImage: action.systemImage).font(.caption.weight(.semibold)) }
                .buttonStyle(.borderedProminent)
            }
            .annotationTitles(.hidden)
          }
        }
        #if os(iOS)
        .mapControls {
          if location.state == .tracking { MapUserLocationButton() }
        }
        .overlay(alignment: .topTrailing) {
          if location.state == .offered || location.state == .asking {
            Button {
              Task { await location.locationButtonTapped() }
            } label: {
              Image(systemName: "location")
                .padding(10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
            .disabled(location.state == .asking)
            .accessibilityLabel("Show my location")
            .padding(.trailing, 10)
          }
        }
        #endif
        .modifier(MapPOIDetailModifier())
        .onMapCameraChange(frequency: .onEnd) { context in
          visibleMapRegion = context.region
          mapSearch.visibleRegionChanged(MapPlaceViewport(region: context.region))
          if mapCamera.positionedByUser { dismissSearchMapPlace() }
        }
        .coordinateSpace(name: "places-map")
        .simultaneousGesture(
          DragGesture(minimumDistance: 0, coordinateSpace: .named("places-map"))
            .onChanged { value in
              if mapPressStartedAt == nil {
                mapPressStartedAt = .now
                mapPressStartLocation = value.startLocation
              }
            }
            .onEnded { value in
              defer {
                mapPressStartedAt = nil
                mapPressStartLocation = nil
              }
              guard let startedAt = mapPressStartedAt,
                    let start = mapPressStartLocation,
                    Date.now.timeIntervalSince(startedAt) >= 0.8,
                    hypot(value.location.x - start.x, value.location.y - start.y) <= 12,
                    let coordinate = proxy.convert(value.location, from: .named("places-map"))
              else { return }
              Task { await addDroppedPin(at: coordinate) }
            }
        )
        .overlay(alignment: .bottomLeading) {
          Text("Tap a Maps place to explore · press and hold to drop a pin")
            .font(.caption).foregroundStyle(.primary)
            .padding(8).background(.regularMaterial, in: Capsule()).padding(10)
            .allowsHitTesting(false)
        }
        // Outside the drop-pin press, so holding on the field or a result never drops a pin.
        .safeAreaInset(edge: .top, spacing: 0) {
          MapPlaceSearchOverlay(
            search: mapSearch, places: householdPlaces, householdID: household?.id,
            onSelect: selectMapSearchResult, onClear: dismissSearchMapPlace
          )
        }
      }
    }
    .overlay {
      if places.isEmpty && household != nil {
        ContentUnavailableView("No places on the map", systemImage: "map",
          description: Text("Adjust the filters or tap an Apple Maps place to add one."))
          .allowsHitTesting(false)
      }
    }
  }

  private func instrumentedMapPane(places: [Place]) -> some View {
    #if DEBUG
      ResponsiveMapPaneBody(enabled: ResponsivenessWorkload.current != nil) { mapPane(places: places) }
    #else
      mapPane(places: places)
    #endif
  }

  private var pendingMapPlace: MapPlace? {
    switch destination {
    case let .mapItem(item): MapPlaceResolver.place(for: item)
    case let .searchMapItem(place): place
    default: nil
    }
  }

  @MainActor
  private func selectMapSearchResult(_ selection: PlaceMapSearchSelection) {
    switch selection {
    case let .card(id):
      guard let place = householdPlaces.first(where: { $0.id == id }) else { return }
      mapSelection = nil
      mapCamera = .region(PlaceMapSearchCamera.region(
        around: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude), current: visibleMapRegion
      ))
      destination = .dossier(place.id)
    case let .mapItem(place):
      mapSelection = nil
      mapCamera = .region(PlaceMapSearchCamera.region(
        around: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude), current: visibleMapRegion
      ))
      destination = .searchMapItem(place)
    }
  }

  @MainActor
  private func dismissSearchMapPlace() {
    if case .searchMapItem = destination { destination = nil }
  }

  @MainActor
  private func handleMapFeature(_ feature: MapFeature) async {
    if let item = await MapPlaceResolver.mapItem(for: feature) { destination = .mapItem(item) }
    mapSelection = nil
  }

  /// Dismisses Apple's callout and the pill before adding, so the detail that `add` opens
  /// isn't swallowed by the dismissal (Device-pass fixes, #89).
  @MainActor
  private func addPendingMapPlace(_ captured: MapPlace) async {
    destination = nil
    mapSelection = nil
    await Task.yield()
    await add(captured)
  }

  @MainActor
  private func openPlaceFromMapPresentation(_ place: Place) async {
    destination = nil
    mapSelection = nil
    await Task.yield()
    destination = .dossier(place.id)
  }

  @MainActor
  private func addDroppedPin(at coordinate: CLLocationCoordinate2D) async {
    let captured = MapPlace(
      id: uuid(), name: "Dropped pin", latitude: coordinate.latitude, longitude: coordinate.longitude
    )
    await add(captured)
  }

  @MainActor
  private func add(_ captured: MapPlace) async {
    guard let householdID = household?.id else { return }
    do {
      let now = dateNow
      let place = try await database.write { db in
        try PlaceOperations.add(
          captured, kind: PlaceKind(pointOfInterestCategory: captured.pointOfInterestCategory),
          householdID: householdID, now: now, id: captured.id, in: db
        )
      }
      destination = .dossier(place.id)
      if place.id == captured.id { findPictureForNewPlace(place) }
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  private func setTrying(_ value: Bool, for place: Place) {
    let now = dateNow
    Task {
      do { try await database.write { db in try TableOperations.setTrying(value, placeID: place.id, now: now, in: db) } }
      catch { errorMessage = error.localizedDescription }
    }
  }

  private func markNotForUs(_ place: Place) {
    let authorID = UUID(uuidString: currentPersonIDString)
    let now = dateNow
    Task {
      do {
        try await database.write { db in
          try PlaceOperations.setStanding(.notForUs, authorID: authorID, now: now, for: place.id, in: db)
        }
      } catch { errorMessage = error.localizedDescription }
    }
  }

  private func deletePlace(_ place: Place?) {
    guard let place else { return }
    deletingPlace = nil
    Task {
      do { try await database.write { db in try PlaceOperations.deletePlace(place.id, in: db) } }
      catch { errorMessage = error.localizedDescription }
    }
  }

  private var detailDestination: Binding<Place?> {
    Binding(get: { if case let .detail(place) = destination { place } else { nil } },
      set: { value in
        if let value {
          destination = .detail(value)
        } else if case .detail = destination {
          destination = nil
        }
      })
  }

  private var searchDestination: Binding<PlaceDestination?> {
    Binding(get: { if case .search = destination { destination } else { nil } },
      set: { if $0 == nil, case .search = destination { destination = nil } })
  }

  private var labelFilterDestination: Binding<PlaceDestination?> {
    Binding(get: { if case .labelFilter = destination { destination } else { nil } },
      set: { if $0 == nil, case .labelFilter = destination { destination = nil } })
  }

  private func selectedPin(_ place: Place) -> some View {
    VStack(spacing: -5) {
      Image(systemName: place.kind.symbol).font(.system(size: 21, weight: .semibold))
        .foregroundStyle(.white).frame(width: 48, height: 48)
        .background(Color.accentColor, in: Circle())
        .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
      Image(systemName: "triangle.fill").font(.system(size: 10)).rotationEffect(.degrees(180))
        .foregroundStyle(Color.accentColor)
    }
    .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
  }

  private func findPictureForNewPlace(_ place: Place) {
    findWebsitePictures(for: place, database: database, now: dateNow, uuid: uuid)
  }
}

/// Looks for pictures on a newly added place's website, and saves them if the place has none yet.
@MainActor
func findWebsitePictures(for place: Place, database: any DatabaseWriter, now: Date, uuid idGenerator: UUIDGenerator) {
  guard place.websiteURL != nil else { return }
  let finder = PlacePictureFinder()
  let makeID: @Sendable () -> UUID = { idGenerator() }
  Task {
    guard let results = try? await finder.find(websiteURL: place.websiteURL, limit: PlaceImageOperations.limit),
      !results.isEmpty else { return }
    let images = results.map { PlaceImageOperations.FoundImage(image: $0.image, sourceURL: $0.imageURL) }
    _ = try? await database.write { db in
      try PlaceImageOperations.addFoundIfNone(images, to: place.id, source: .website,
        now: now, makeID: makeID, in: db)
    }
  }
}

private struct MapPOIDetailModifier: ViewModifier {
  func body(content: Content) -> some View {
    #if os(iOS)
      content
        .mapFeatureSelectionDisabled { $0.kind != .pointOfInterest }
        .mapFeatureSelectionAccessory(.callout)
    #else
      content
    #endif
  }
}

private enum PlaceMapSearchCamera {
  static func region(around coordinate: CLLocationCoordinate2D, current: MKCoordinateRegion?) -> MKCoordinateRegion {
    let span: MKCoordinateSpan
    if let current, current.span.latitudeDelta <= 0.025, current.span.longitudeDelta <= 0.025 {
      span = current.span
    } else {
      span = MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
    }
    return MKCoordinateRegion(center: coordinate, span: span)
  }
}

private struct PlacesListStyleModifier: ViewModifier {
  func body(content: Content) -> some View {
    #if os(iOS)
      content.listStyle(.insetGrouped)
    #else
      content.listStyle(.automatic)
    #endif
  }
}

private enum PlacePane: String, CaseIterable, Identifiable {
  case list
  case map
  var id: Self { self }
  var title: String { rawValue.capitalized }
}

/// On iPhone the title is inline, and the list has a search box above it. The map has its own.
private struct PhonePlacesBar: ViewModifier {
  let isPhone: Bool
  let showsList: Bool
  @Binding var query: String

  func body(content: Content) -> some View {
    #if os(iOS)
    searchable(content).navigationBarTitleDisplayMode(isPhone ? .inline : .automatic)
    #else
    content
    #endif
  }

  #if os(iOS)
  @ViewBuilder
  private func searchable(_ content: Content) -> some View {
    if isPhone && showsList {
      content.searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a place")
    } else { content }
  }
  #endif
}

private enum PlaceDestination: Identifiable {
  case search
  case labelFilter
  case mapItem(MKMapItem)
  case searchMapItem(MapPlace)
  case dossier(Place.ID)
  case detail(Place)

  var id: String {
    switch self {
    case .search: return "search"
    case .labelFilter: return "label-filter"
    case let .mapItem(item): return "map-item-\(ObjectIdentifier(item).hashValue)"
    case let .searchMapItem(place): return "search-map-item-\(place.id)"
    case let .dossier(placeID): return "dossier-\(placeID)"
    case let .detail(place): return "detail-\(place.id)"
    }
  }
}

private struct PlaceFilterChip: View {
  let title: String
  var symbol: String? = nil
  let isSelected: Bool
  var outlined = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        if let symbol { Image(systemName: symbol) }
        Text(title)
      }
      .font(.subheadline.weight(isSelected ? .semibold : .regular))
      .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
      .padding(.horizontal, 11).padding(.vertical, 7)
      .background(isSelected ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.08), in: Capsule())
      .overlay { if outlined { Capsule().strokeBorder(Color.red.opacity(0.5), lineWidth: 1) } }
    }
    .buttonStyle(.plain)
    .accessibilityValue(isSelected ? "Selected" : "Not selected")
  }
}

private struct PlaceFilterMenuLabel: View {
  let title: String
  let selected: Bool
  var symbol: String? = nil

  var body: some View {
    HStack(spacing: 6) {
      if let symbol { Image(systemName: symbol) }
      Text(title)
      Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
    }
    .font(.subheadline.weight(selected ? .semibold : .regular))
    .foregroundStyle(selected ? Color.accentColor : Color.primary)
    .padding(.horizontal, 11).padding(.vertical, 7)
    .background(selected ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.08), in: Capsule())
  }
}

private struct PlaceCheckSheetRowView: View {
  let row: PlaceCheckSheet.Row
  let cover: PlaceImageCover?
  private var detailParts: [String] {
    var parts: [String] = []
    let meals = Meal.allCases.filter(row.place.meals.values.contains).map(\.title).joined(separator: ", ")
    if let distance = row.distanceMeters { parts.append(PlaceDistance.text(distance)) }
    if !meals.isEmpty { parts.append(meals) }
    if case .tried = row.place.standing, let date = row.lastVisit {
      parts.append("Last visit \(date.formatted(Date.FormatStyle(timeZone: Calendar.newYork.timeZone).month(.abbreviated).day()))")
    }
    if let season = PlaceCardWords.season(row.season, today: row.today) { parts.append(season) }
    if let facts = PlaceFactsSummary.make(row.place.facts) { parts.append(facts) }
    if row.place.facts.businessStatus == .closed {
      parts.append("Closed for good")
    } else if row.hasUnknownHours {
      parts.append("Hours unknown")
    } else if let hours = PlaceFactsSummary.hoursLine(row.place.facts, hours: row.place.hours, today: row.today) {
      parts.append(hours)
    }
    return parts
  }
  var body: some View {
    HStack(spacing: 12) {
      PlaceImageThumbnail(cover: cover, size: 44, symbol: row.place.kind.symbol)
      VStack(alignment: .leading, spacing: 3) {
        Text(row.place.name).font(.headline)
        if !row.listBadges.isEmpty { Text(row.listBadges.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
        if !detailParts.isEmpty { Text(detailParts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
      }
      Spacer()
      Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
    }.contentShape(.rect)
  }
}

struct AddPlaceView: View {
  @Environment(\.dismiss) private var dismiss
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.uuid) private var uuid
  @Dependency(\.date.now) private var dateNow
  let householdID: UUID?
  var initialQuery = ""
  var onAdd: (Place) -> Void = { _ in }
  @State private var errorMessage: String?

  var body: some View {
    MapPlacePicker(initialQuery: initialQuery, title: "Add place", onSelect: select)
    .alert("Couldn't add place", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
  }

  @MainActor
  private func select(_ captured: MapPlace) {
    guard let householdID else { return }
    Task {
      do {
        let now = dateNow
        let newID = uuid()
        let kind = PlaceKind(pointOfInterestCategory: captured.pointOfInterestCategory)
        let place = try await database.write { db in
          try PlaceOperations.add(captured, kind: kind, householdID: householdID, now: now, id: newID, in: db)
        }
        dismiss()
        if place.id == newID { findWebsitePictures(for: place, database: database, now: now, uuid: uuid) }
        onAdd(place)
      } catch { errorMessage = error.localizedDescription }
    }
  }
}

private struct PlaceDetailLabels {
  let vocabulary: PlaceVocabulary
  let assignedIDs: Set<UUID>
  let labeledFacets: [PlaceVocabulary.Facet]
  let looseLabels: [PlaceVocabulary.Label]

  init(place: Place, facets: [PlaceFacet], labels: [PlaceLabel], assignments: [PlaceLabelAssignment]) {
    let vocabulary = PlaceVocabulary.make(
      householdID: place.householdID, facets: facets, labels: labels, assignments: assignments
    )
    let assignedIDs = Set(assignments.filter { $0.placeID == place.id }
      .compactMap { vocabulary.survivorIDs[$0.labelID] })
    self.vocabulary = vocabulary
    self.assignedIDs = assignedIDs
    self.labeledFacets = vocabulary.facets.filter { facet in
      facet.labels.contains(where: { assignedIDs.contains($0.id) })
    }
    self.looseLabels = vocabulary.looseLabels.filter { assignedIDs.contains($0.id) }
  }
}

struct PlaceDetailView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @Environment(AppRouter.self) private var router
  @Environment(PlaceLabelSuggestionsModel.self) private var labelSuggestionsModel
  @FetchOne var livePlace: Place?
  @FetchAll private var households: [Household]
  @FetchAll(PlaceVisit.none) private var allVisits: [PlaceVisit]
  @FetchAll(PlaceList.none) private var allLists: [PlaceList]
  @FetchAll(PlaceListEntry.none) private var allListEntries: [PlaceListEntry]
  @FetchAll(PlaceFacet.none) private var allFacets: [PlaceFacet]
  @FetchAll(PlaceLabel.none) private var allLabels: [PlaceLabel]
  @FetchAll(PlaceLabelAssignment.none) private var allLabelAssignments: [PlaceLabelAssignment]
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.continuousClock) private var clock
  @Dependency(\.date.now) private var dateNow
  @Dependency(\.uuid) private var uuid
  @Shared(.currentPersonID) private var currentPersonIDString
  @State private var name: String
  @State private var kind: PlaceKind
  @State private var meals: Set<Meal>
  @State private var address: String
  @State private var websiteURL: String
  @State private var note: String
  @State private var detailNote: String
  @State private var lastSubmittedDetailNote: String
  @FocusState private var noteFocused: Bool
  @State private var whenKind: PlaceWhenKind
  @State private var fromMonthDay: MonthDay
  @State private var toMonthDay: MonthDay
  @State private var onceStart: Date
  @State private var onceEnd: Date
  @State private var factsModel = PlaceFactsModel()
  @State private var showingVisit = false
  @State private var showingBookingEditor = false
  @State private var showingLabelPicker = false
  @State private var labelPickerScope: UUID?
  @State private var showingAddToStay = false
  @State private var showingDelete = false
  @State private var showingMerge = false
  @State private var addingList: PlaceList?
  @State private var editingListEntry: PlaceListEntry?
  @State private var confirmingHoursReset = false
  @State private var errorMessage: String?
  @State private var isEditing = false
  @State private var editSnapshot: Place?
  #if DEBUG
  @State private var didStartResponsivenessWorkload = false
  #endif

  enum Chrome {
    case navigationBar
    case panel(onClose: () -> Void)
  }
  let place: Place
  var onOpenList: ((UUID) -> Void)? = nil
  var chrome: Chrome = .navigationBar
  var listContext: UUID? = nil
  private var visits: [PlaceVisit] { allVisits.sorted { $0.day > $1.day } }
  private var memberships: [PlaceListMembership] {
    PlaceListMembershipProjection.make(lists: allLists, entries: allListEntries)[place.id, default: []]
  }
  private var mapsURL: URL? {
    var components = URLComponents(string: "https://maps.apple.com/")
    components?.queryItems = [
      URLQueryItem(name: "q", value: place.name),
      URLQueryItem(name: "ll", value: "\(place.latitude),\(place.longitude)")
    ]
    return components?.url
  }

  private var currentPlace: Place { livePlace ?? place }
  private var currentWhen: PlaceWhen { currentPlace.when }
  private var placeTravelRequest: TravelRequest? {
    guard let apartment = households.first(where: { $0.id == currentPlace.householdID })?.apartment else { return nil }
    return TravelRequest(from: Coordinate(latitude: apartment.latitude, longitude: apartment.longitude),
      to: Coordinate(latitude: currentPlace.latitude, longitude: currentPlace.longitude), departure: nil)
  }

  private func placeForm(labels: PlaceDetailLabels) -> some View {
    Form {
      PlacePicturesHeader(place: currentPlace)
      Section {
        if case .navigationBar = chrome { Text(currentPlace.name).font(.title2.weight(.semibold)) }
        if let address = currentPlace.address, !address.isEmpty {
          Text(placeMetadata(labels: labels)).font(.subheadline).foregroundStyle(.secondary)
            .accessibilityIdentifier("place-detail-metadata")
          Text(address).font(.subheadline).foregroundStyle(.secondary)
            .modifier(GettingHomeEstimate(request: placeTravelRequest, style: .placeDetail))
        } else {
          Text(placeMetadata(labels: labels)).font(.subheadline).foregroundStyle(.secondary)
            .accessibilityIdentifier("place-detail-metadata")
            .modifier(GettingHomeEstimate(request: placeTravelRequest, style: .placeDetail))
        }
        let otherLabels = labels.labeledFacets.filter { $0.seedKey != .neighborhood }
          .flatMap(\.labels).filter { labels.assignedIDs.contains($0.id) }.map(\.name)
          + labels.looseLabels.map(\.name)
        if !otherLabels.isEmpty {
          Text(otherLabels.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
            .accessibilityIdentifier("place-detail-labels")
        }
        if let knownFor = currentPlace.facts.dossier.knownFor {
          PlaceFactRow(value: "Known for: \(knownFor.value)", source: knownFor.source,
            websiteURL: currentPlace.websiteURL) { removeFact(.knownFor) }
        }
        PlaceActionRow(place: currentPlace, onSetStanding: applyStanding, onLogVisit: { showingVisit = true },
          onAddToStay: { showingAddToStay = true }, onMaps: { if let mapsURL { openURL(mapsURL) } },
          onWebsite: currentPlace.websiteURL.flatMap(URL.init(string:)).map { url in { openURL(url) } })
      }
      if !memberships.isEmpty { listsSection }
      Section("Note") {
        TextField("Add a note", text: $detailNote, axis: .vertical)
          .lineLimit(2...6)
          .focused($noteFocused)
          .submitLabel(.done)
          .onSubmit(saveDetailNote)
          .accessibilityIdentifier("place-note-field")
      }
      PlaceBusinessStatusBanner(place: currentPlace, removeFact: removeFact)
      PlaceHoursDetailSection(place: currentPlace) { confirmingHoursReset = true }
      PlaceFactsDetailSections(place: currentPlace, removeFact: removeFact, editBooking: { showingBookingEditor = true },
        setTrying: setTrying)
      labelsSection(labels: labels)
      if !visits.isEmpty {
        Section("Visits") {
          ForEach(visits) { visit in visitRow(visit) }
        }
      }
      if memberships.isEmpty { listsSection }
      PlacePicturesSection(place: currentPlace)
    }
  }

  @ViewBuilder private var listsSection: some View {
    if !memberships.isEmpty || allLists.contains(where: { $0.householdID == place.householdID && $0.coverage == nil }) {
        let ordered = memberships.filter { $0.list.id == listContext } + memberships.filter { $0.list.id != listContext }
        let addable = allLists.filter { list in
          list.householdID == place.householdID && list.coverage == nil &&
            !allListEntries.contains { $0.listID == list.id && $0.placeID == place.id && $0.leftOn == nil }
        }.sorted(by: PlaceList.order)
        Section("Lists") {
          ForEach(ordered) { membership in
            if let entry = PlaceListSurvivors.entriesBySurvivor(lists: allLists, entries: allListEntries)[membership.list.id]?
              .first(where: { $0.placeID == place.id && $0.leftOn == nil }) {
              membershipEntry(entry, listID: membership.list.id, title: membership.badgeText)
            }
          }
          if !addable.isEmpty {
            Menu {
              ForEach(addable) { list in
                Button(PlaceListShortName.value(for: list)) { addingList = list }
                  .accessibilityIdentifier("add-to-list-\(list.id.uuidString)")
              }
            } label: {
              Text("Add to list…").frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
          }
        }
    }
  }

  private func membershipEntry(_ entry: PlaceListEntry, listID: UUID, title: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Button {
        if let onOpenList { onOpenList(listID) }
        else { dismiss(); Task { await Task.yield(); router.openList(listID) } }
      } label: {
        Label(title, systemImage: "list.bullet").font(.headline)
      }
      .accessibilityIdentifier("place-list-badge-\(listID.uuidString)")
      if PlaceListNames.differ(place: currentPlace.name, listed: entry.nameAsListed) {
        Text("Listed as \(entry.nameAsListed)").font(.caption).foregroundStyle(.secondary)
      }
      if let details = entry.detailsAsListed { Text(details).font(.subheadline).foregroundStyle(.secondary) }
      if let blurb = entry.blurb, !blurb.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        Text(blurb).font(.body)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .contextMenu { Button("Edit Entry…") { editingListEntry = entry } }
  }

  private var editForm: some View {
    Form {
      Section("Place") {
        TextField("Name", text: $name)
        PlaceKindPicker(selection: $kind)
        TextField("Address", text: $address)
        if let mapsURL { Link("Open in Apple Maps", destination: mapsURL) }
        TextField("Website URL", text: $websiteURL)
        if kind == .food {
          ForEach(Meal.allCases, id: \.self) { meal in
            Toggle(meal.title, isOn: Binding(
              get: { meals.contains(meal) }, set: { if $0 { meals.insert(meal) } else { meals.remove(meal) } }
            ))
          }
        }
      }
      Section("When") {
        Text(whenStatus).font(.caption).foregroundStyle(.secondary)
        Picker("Season", selection: $whenKind) {
          Text("Always").tag(PlaceWhenKind.always)
          Text("Every year").tag(PlaceWhenKind.yearly)
          Text("Once").tag(PlaceWhenKind.once)
        }
        if whenKind == .yearly {
          MonthDayPicker(title: "From", selection: $fromMonthDay)
          MonthDayPicker(title: "To", selection: $toMonthDay)
        } else if whenKind == .once {
          DatePicker("Starts", selection: $onceStart, displayedComponents: .date)
          DatePicker("Ends", selection: $onceEnd, in: onceStart..., displayedComponents: .date)
        }
      }
      Section {
        Button("Same place as…", systemImage: "arrow.triangle.merge") { showingMerge = true }
        Button("Delete place", role: .destructive) { showingDelete = true }
      }
    }
  }

  private func labelsSection(labels: PlaceDetailLabels) -> some View {
    #if DEBUG
      ResponsiveLabelsSectionBody(enabled: ResponsivenessWorkload.current != nil) { labelsSectionContent(labels: labels) }
    #else
      labelsSectionContent(labels: labels)
    #endif
  }

  private func labelsSectionContent(labels: PlaceDetailLabels) -> some View {
    Section("Labels") {
      if labelSuggestionsModel.isSuggesting(placeID: place.id) {
        Text("Suggesting labels…").font(.caption).foregroundStyle(.secondary)
      }
      if !labelSuggestionsModel.suggestions(for: place.id).isEmpty {
        ScrollView(.horizontal) {
          HStack {
            ForEach(labelSuggestionsModel.suggestions(for: place.id)) { suggestion in
              suggestionButtons(suggestion, labels: labels)
            }
          }
        }
        if labelSuggestionsModel.suggestions(for: place.id).contains(where: { if case .existing = $0.value { true } else { false } }) {
          Button("Accept all") { Task { await labelSuggestionsModel.acceptExisting(placeID: place.id, authorID: UUID(uuidString: currentPersonIDString)) } }
        }
      }
      ForEach(labels.labeledFacets) { facet in
        Button { labelPickerScope = facet.id; showingLabelPicker = true } label: {
          LabeledContent(facet.name, value: facet.labels.filter { labels.assignedIDs.contains($0.id) }.map(\.name).formatted())
        }.buttonStyle(.plain)
      }
      if !labels.looseLabels.isEmpty {
        Button { labelPickerScope = nil; showingLabelPicker = true } label: {
          LabeledContent("Labels", value: labels.looseLabels.map(\.name).formatted())
        }.buttonStyle(.plain)
      }
      Button("Add label", systemImage: "plus") { labelPickerScope = nil; showingLabelPicker = true }
    }
  }

  private func placeMetadata(labels: PlaceDetailLabels) -> String {
    var parts = [currentPlace.kind.rawValue.capitalized]
    if currentPlace.kind == .food { parts += Meal.allCases.filter(currentPlace.meals.values.contains).map(\.title) }
    if let neighborhood = labels.labeledFacets.first(where: { $0.seedKey == .neighborhood })?
      .labels.first(where: { labels.assignedIDs.contains($0.id) })?.name { parts.append(neighborhood) }
    if let season = PlaceCardWords.season(PlaceSeason.resolve(currentWhen, today: dateNow, calendar: .newYork), today: dateNow) {
      parts.append(season)
    }
    return parts.joined(separator: " · ")
  }

  private var whenStatus: String { placeMetadataSeasonStatus }
  private var placeMetadataSeasonStatus: String {
    switch PlaceSeason.resolve(currentWhen, today: dateNow, calendar: .newYork) {
    case .always: "Always"
    case let .inSeason(endsOn?): "In season · ends \(PlaceCardWords.date(endsOn))"
    case .inSeason(nil): "In season"
    case let .outOfSeason(nextOn): "Out of season · next on \(PlaceCardWords.date(nextOn))"
    case let .ended(on): "Ended \(PlaceCardWords.date(on))"
    }
  }

  @ViewBuilder
  private func visitRow(_ visit: PlaceVisit) -> some View {
    VStack(alignment: .leading) {
      Text(visit.day.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: Calendar.newYork.timeZone)))
      if let meal = visit.meal { Text(meal.title).font(.caption).foregroundStyle(.secondary) }
      if let visitNote = visit.note { Text(visitNote) }
    }.swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { deleteVisit(visit) } }
  }

  init(place: Place, onOpenList: ((UUID) -> Void)? = nil, chrome: Chrome = .navigationBar, listContext: UUID? = nil) {
    self.chrome = chrome
    self.listContext = listContext
    self.place = place
    self.onOpenList = onOpenList
    _livePlace = FetchOne(wrappedValue: nil, Place.find(place.id))
    _allVisits = FetchAll(PlaceVisit.where { $0.placeID.eq(place.id) }.order(by: \.day))
    _allLists = FetchAll(PlaceList.where { $0.householdID.eq(place.householdID) })
    _allListEntries = FetchAll(PlaceListEntry.where { $0.placeID.eq(place.id) })
    _allFacets = FetchAll(PlaceFacet.where { $0.householdID.eq(place.householdID) })
    _allLabels = FetchAll(PlaceLabel.where { $0.householdID.eq(place.householdID) })
    _allLabelAssignments = FetchAll(PlaceLabelAssignment.where { $0.placeID.eq(place.id) })
    _name = State(initialValue: place.name)
    _kind = State(initialValue: place.kind)
    _meals = State(initialValue: place.meals.values)
    _address = State(initialValue: place.address ?? "")
    _websiteURL = State(initialValue: place.websiteURL ?? "")
    _note = State(initialValue: place.note ?? "")
    _detailNote = State(initialValue: place.note ?? "")
    _lastSubmittedDetailNote = State(initialValue: place.note ?? "")
    switch place.when {
    case .always:
      _whenKind = State(initialValue: .always)
      _fromMonthDay = State(initialValue: MonthDay(month: 1, day: 1))
      _toMonthDay = State(initialValue: MonthDay(month: 1, day: 1))
      _onceStart = State(initialValue: .now)
      _onceEnd = State(initialValue: .now)
    case let .yearly(from, to):
      _whenKind = State(initialValue: .yearly)
      _fromMonthDay = State(initialValue: from)
      _toMonthDay = State(initialValue: to)
      _onceStart = State(initialValue: .now)
      _onceEnd = State(initialValue: .now)
    case let .once(from, to):
      _whenKind = State(initialValue: .once)
      _fromMonthDay = State(initialValue: MonthDay(month: 1, day: 1))
      _toMonthDay = State(initialValue: MonthDay(month: 1, day: 1))
      _onceStart = State(initialValue: from)
      _onceEnd = State(initialValue: to)
    }
  }

  var body: some View {
    #if DEBUG
      let _ = ResponsivenessWorkload.current.map { _ in Self._logChanges() }
    #endif
    let labels = PlaceDetailLabels(
      place: place, facets: allFacets, labels: allLabels, assignments: allLabelAssignments
    )
    VStack(spacing: 0) {
      if case let .panel(onClose) = chrome {
        HStack {
          Text(currentPlace.name).font(.headline).lineLimit(1)
          Spacer()
          if isEditing {
            Button("Cancel", action: cancelEditing)
            Button("Save", action: save)
          } else {
            Button("Edit", action: beginEditing).accessibilityIdentifier("place-detail-edit")
            Button("Close", systemImage: "xmark", action: onClose).labelStyle(.iconOnly)
          }
        }
        .padding()
        Divider()
      }
      if isEditing { editForm }
      else { placeForm(labels: labels) }
    }
      .task { await labelSuggestionsModel.load(placeID: place.id) }
      #if DEBUG
        .task { await runResponsivenessWorkloadIfRequested() }
      #endif
      .environment(\.calendar, .newYork)
      .environment(\.timeZone, Calendar.newYork.timeZone)
      .toolbar {
        if case .panel = chrome { } else if isEditing {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancelEditing) }
          ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
        } else {
          ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
          ToolbarItem(placement: .primaryAction) { Button("Edit", action: beginEditing).accessibilityIdentifier("place-detail-edit") }
        }
      }
      .onChange(of: noteFocused) { _, focused in if !focused { saveDetailNote() } }
      .onChange(of: currentPlace.note) { _, saved in
        guard !noteFocused, detailNote == lastSubmittedDetailNote else { return }
        detailNote = saved ?? ""
        lastSubmittedDetailNote = saved ?? ""
      }
    .sheet(isPresented: $showingMerge) {
      NavigationStack {
        PlaceMergePicker(place: currentPlace) { kept in
          showingMerge = false
          close()
          router.openPlace(kept.id)
        }
      }
    }
    .sheet(item: $editingListEntry) { entry in
      if let list = allLists.first(where: { $0.id == entry.listID }) {
        NavigationStack { EditListEntryEditor(list: list, entry: entry) }
      }
    }
    .sheet(item: $addingList) { list in
      NavigationStack { AddToListEditor(list: list, place: currentPlace) }
    }
    .sheet(isPresented: $showingVisit) {
      NavigationStack {
        if let livePlace {
          LogPlaceVisitView(place: livePlace, onSave: logVisit)
        } else {
          ProgressView("Loading place…")
        }
      }
    }
    .sheet(isPresented: $showingLabelPicker) {
      NavigationStack { LabelPickerView(placeID: place.id, householdID: place.householdID, scopeFacetID: labelPickerScope) }
    }
    .sheet(isPresented: $showingBookingEditor) {
      NavigationStack { BookingRuleEditor(place: currentPlace) }
    }
    .sheet(isPresented: $showingAddToStay) {
      NavigationStack { AddPlaceToStayView(place: livePlace ?? place) }
    }
    .confirmationDialog("Delete \(place.name)?", isPresented: $showingDelete, titleVisibility: .visible) {
      Button("Mark Not for us", role: .destructive) { setStanding(.notForUs) }
      Button("Delete place and visits", role: .destructive) { deletePlace() }
      Button("Cancel", role: .cancel) {}
    }
    .confirmationDialog("Read hours from their website?", isPresented: $confirmingHoursReset,
      titleVisibility: .visible) {
      Button("Clear hours", role: .destructive, action: readHoursFromWebsiteAgain)
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Your edited hours are cleared now. The Mac reads the website on its next check.")
    }
    .alert("Couldn't save place", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
      Button("OK", role: .cancel) { errorMessage = nil }
    } message: { Text(errorMessage ?? "") }
    .alert("Couldn't save label", isPresented: Binding(
      get: { labelSuggestionsModel.errorMessage != nil }, set: { if !$0 { labelSuggestionsModel.clearError() } }
    )) {
      Button("OK", role: .cancel) { labelSuggestionsModel.clearError() }
    } message: { Text(labelSuggestionsModel.errorMessage ?? "") }
  }

  #if DEBUG
  private func runResponsivenessWorkloadIfRequested() async {
    guard let workload = ResponsivenessWorkload.current, !didStartResponsivenessWorkload else { return }
    didStartResponsivenessWorkload = true
    guard ResponsivenessWorkload.mapBehindDetail else { return }
    let measurementClock = ContinuousClock()
    ResponsivenessWorkload.logger.info("Starting \(workload.rawValue, privacy: .public) workload")
    try? await clock.sleep(for: ResponsivenessWorkload.settleInterval)
    guard !Task.isCancelled else { return }
    if ResponsivenessWorkload.waitsForProfiler {
      try? await clock.sleep(for: ResponsivenessWorkload.profilerAttachInterval)
      guard !Task.isCancelled else { return }
    }

    switch workload {
    case .labels:
      let labelIDs = (701...705).map { value in
        UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", value))!
      }
      let vocabulary = PlaceVocabulary.make(
        householdID: place.householdID, facets: allFacets, labels: allLabels, assignments: allLabelAssignments
      )
      let model = LabelPickerModel(placeID: place.id, householdID: place.householdID)
      let facetID = labelIDs.first.flatMap { id in allLabels.first(where: { $0.id == id })?.facetID }
      for labelID in labelIDs {
        let startedAt = measurementClock.now
        let interval = ResponsivenessWorkload.beginInterval("label-assignment")
        await model.toggle(labelID, facetID: facetID, vocabulary: vocabulary,
          authorID: UUID(uuidString: currentPersonIDString), isAssigned: false)
        ResponsivenessWorkload.endInterval("label-assignment", interval)
        let duration = ResponsivenessWorkload.elapsedMilliseconds(from: startedAt, to: measurementClock.now)
        ResponsivenessWorkload.logger.info(
          "Completed label assignment \(labelID.uuidString, privacy: .public) in \(duration, privacy: .public) ms"
        )
        try? await clock.sleep(for: ResponsivenessWorkload.settleInterval)
        guard !Task.isCancelled else { return }
      }
    case .pictures:
      let imageIDs = (2000...2002).map { value in
        UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", value))!
      }
      let coverStartedAt = measurementClock.now
      let coverInterval = ResponsivenessWorkload.beginInterval("picture-make-cover")
      let madeCover = PlacePictureControlOperations.makeCover(imageIDs[1], using: database)
      ResponsivenessWorkload.endInterval("picture-make-cover", coverInterval)
      let coverDuration = ResponsivenessWorkload.elapsedMilliseconds(from: coverStartedAt, to: measurementClock.now)
      ResponsivenessWorkload.logger.info(
        "Completed picture cover update: \(madeCover, privacy: .public) in \(coverDuration, privacy: .public) ms"
      )
      try? await clock.sleep(for: ResponsivenessWorkload.settleInterval)
      guard !Task.isCancelled else { return }

      let moveStartedAt = measurementClock.now
      let moveInterval = ResponsivenessWorkload.beginInterval("picture-move")
      let movedPicture = PlacePictureControlOperations.move(
        placeID: place.id, from: IndexSet(integer: 2), to: 1, using: database
      )
      ResponsivenessWorkload.endInterval("picture-move", moveInterval)
      let moveDuration = ResponsivenessWorkload.elapsedMilliseconds(from: moveStartedAt, to: measurementClock.now)
      ResponsivenessWorkload.logger.info(
        "Completed picture move: \(movedPicture, privacy: .public) in \(moveDuration, privacy: .public) ms"
      )
      try? await clock.sleep(for: ResponsivenessWorkload.settleInterval)
      guard !Task.isCancelled else { return }

      let removeStartedAt = measurementClock.now
      let removeInterval = ResponsivenessWorkload.beginInterval("picture-remove")
      let removedPicture = PlacePictureControlOperations.remove(imageIDs[0], using: database)
      ResponsivenessWorkload.endInterval("picture-remove", removeInterval)
      let removeDuration = ResponsivenessWorkload.elapsedMilliseconds(from: removeStartedAt, to: measurementClock.now)
      ResponsivenessWorkload.logger.info(
        "Completed picture removal: \(removedPicture, privacy: .public) in \(removeDuration, privacy: .public) ms"
      )
    }
  }
  #endif

  private func suggestionTitle(_ suggestion: LabelSuggestion, labels: PlaceDetailLabels) -> String {
    switch suggestion.value {
    case let .existing(id):
      return labels.vocabulary.facets.flatMap(\.labels).first(where: { $0.id == id })?.name
        ?? labels.vocabulary.looseLabels.first(where: { $0.id == id })?.name ?? "Label"
    case let .new(name, _): return "New: \(name)"
    }
  }

  @ViewBuilder
  private func suggestionButtons(_ suggestion: LabelSuggestion, labels: PlaceDetailLabels) -> some View {
    Button(suggestionTitle(suggestion, labels: labels)) {
      Task { await labelSuggestionsModel.accept(suggestion, placeID: place.id, authorID: UUID(uuidString: currentPersonIDString)) }
    }
    .buttonStyle(.bordered)
    if case let .new(_, closest?) = suggestion.value, let name = labelName(closest, labels: labels) {
      Button("\(name)?") {
        let accepted = LabelSuggestion(facetID: suggestion.facetID, value: .existing(closest), source: suggestion.source)
        Task { await labelSuggestionsModel.accept(accepted, placeID: place.id, authorID: UUID(uuidString: currentPersonIDString)) }
      }
      .buttonStyle(.bordered)
    }
  }

  private func labelName(_ id: UUID, labels: PlaceDetailLabels) -> String? {
    labels.vocabulary.facets.flatMap(\.labels).first(where: { $0.id == id })?.name
      ?? labels.vocabulary.looseLabels.first(where: { $0.id == id })?.name
  }

  private func save() {
    let now = dateNow
    let placeID = place.id
    let basedOn = editSnapshot ?? currentPlace
    let updatedName = name
    let updatedKind = kind
    let updatedMeals = Meals(kind == .food ? meals : [])
    let updatedAddress = address.isEmpty ? nil : address
    let updatedWebsiteURL = websiteURL.isEmpty ? nil : websiteURL
    let updatedNote = note.isEmpty ? nil : note
    let updatedWhen: PlaceWhen
    switch whenKind {
    case .always: updatedWhen = .always
    case .yearly: updatedWhen = .yearly(from: fromMonthDay, to: toMonthDay)
    case .once:
      updatedWhen = .once(
        from: StayRules.normalized(onceStart, calendar: .newYork),
        to: StayRules.normalized(max(onceStart, onceEnd), calendar: .newYork)
      )
    }
    let authorID = UUID(uuidString: currentPersonIDString)
    Task { do {
      try await database.write { db in
        try PlaceOperations.updateDetails(
          name: updatedName, kind: updatedKind, meals: updatedMeals, address: updatedAddress,
          websiteURL: updatedWebsiteURL, note: updatedNote, when: updatedWhen, basedOn: basedOn,
          authorID: authorID, updatedAt: now,
          for: placeID, in: db
        )
      }
      editSnapshot = nil
      isEditing = false
    }
      catch { errorMessage = error.localizedDescription } }
  }
  /// A panel isn't a presentation: `dismiss()` there would pop the list or lens screen behind it.
  private func close() {
    if case let .panel(onClose) = chrome { onClose() } else { dismiss() }
  }

  private func setTrying(_ value: Bool) {
    let now = dateNow, placeID = place.id
    Task {
      do { try await database.write { db in try TableOperations.setTrying(value, placeID: placeID, now: now, in: db) } }
      catch { errorMessage = error.localizedDescription }
    }
  }

  private func setStanding(_ value: PlaceStanding) {
    applyStanding(value)
    if case .navigationBar = chrome { dismiss() }
  }

  private func applyStanding(_ value: PlaceStanding) {
    let authorID = UUID(uuidString: currentPersonIDString)
    let now = dateNow
    let placeID = place.id
    Task { do { try await database.write { db in try PlaceOperations.setStanding(value, authorID: authorID, now: now, for: placeID, in: db) } }
      catch { errorMessage = error.localizedDescription } }
  }

  private func saveDetailNote() {
    // Only the user's own edit writes: a note that changed elsewhere since the field loaded is never overwritten
    // by an untouched field losing focus.
    guard detailNote != lastSubmittedDetailNote else { return }
    let updatedNote = detailNote.isEmpty ? nil : detailNote
    guard updatedNote != currentPlace.note else { lastSubmittedDetailNote = detailNote; return }
    lastSubmittedDetailNote = updatedNote ?? ""
    let original = currentPlace
    let updatedAt = dateNow
    let authorID = UUID(uuidString: currentPersonIDString)
    Task {
      do {
        try await database.write { db in
          try PlaceOperations.updateDetails(name: original.name, kind: original.kind, meals: original.meals,
            address: original.address, websiteURL: original.websiteURL, note: updatedNote, when: original.when,
            basedOn: original, authorID: authorID, updatedAt: updatedAt, for: original.id, in: db)
        }
      } catch {
        lastSubmittedDetailNote = currentPlace.note ?? ""
        errorMessage = error.localizedDescription
      }
    }
  }

  private func cancelEditing() {
    loadEditFields(from: currentPlace)
    editSnapshot = nil
    isEditing = false
  }

  private func beginEditing() {
    let snapshot = currentPlace
    loadEditFields(from: snapshot)
    editSnapshot = snapshot
    isEditing = true
  }

  private func loadEditFields(from saved: Place) {
    name = saved.name
    kind = saved.kind
    meals = saved.meals.values
    address = saved.address ?? ""
    websiteURL = saved.websiteURL ?? ""
    note = saved.note ?? ""
    switch saved.when {
    case .always:
      whenKind = .always
      fromMonthDay = MonthDay(month: 1, day: 1)
      toMonthDay = MonthDay(month: 1, day: 1)
      onceStart = dateNow
      onceEnd = dateNow
    case let .yearly(from, to):
      whenKind = .yearly
      fromMonthDay = from
      toMonthDay = to
    case let .once(from, to):
      whenKind = .once
      fromMonthDay = MonthDay(month: 1, day: 1)
      toMonthDay = MonthDay(month: 1, day: 1)
      onceStart = from
      onceEnd = to
    }
  }
  private func logVisit(_ day: Date, _ meal: Meal?, _ visitNote: String, _ verdict: Verdict?) {
    let visit = PlaceVisit(
      id: uuid(), placeID: place.id, day: day, meal: meal, note: visitNote.isEmpty ? nil : visitNote,
      authorID: UUID(uuidString: currentPersonIDString), createdAt: dateNow
    )
    Task { do {
      try await database.write { db in try PlaceOperations.logVisit(visit, verdict: verdict, in: db) }
    }
      catch { errorMessage = error.localizedDescription } }
  }
  private func deleteVisit(_ visit: PlaceVisit) {
    do { try database.write { db in try PlaceOperations.deleteVisit(visit.id, in: db) } }
    catch { errorMessage = error.localizedDescription }
  }
  private func readHoursFromWebsiteAgain() {
    let now = dateNow
    Task {
      do {
        try await database.write { db in try PlaceOperations.clearHandHours(for: place.id, now: now, in: db) }
      } catch { errorMessage = error.localizedDescription }
    }
  }

  private func removeFact(_ fact: PlaceFact) {
    Task {
      do { try await factsModel.remove(fact, from: currentPlace.id) }
      catch { errorMessage = error.localizedDescription }
    }
  }
  private func deletePlace() {
    Task { do { try await database.write { db in try PlaceOperations.deletePlace(place.id, in: db) }; close() }
      catch { errorMessage = error.localizedDescription } }
  }
}

#if DEBUG
private struct ResponsiveMapPaneBody<Content: View>: View {
  let enabled: Bool
  @ViewBuilder var content: () -> Content

  var body: some View {
    let _ = enabled ? Self._logChanges() : ()
    content()
  }
}

private struct ResponsiveLabelsSectionBody<Content: View>: View {
  let enabled: Bool
  @ViewBuilder var content: () -> Content

  var body: some View {
    let _ = enabled ? Self._logChanges() : ()
    content()
  }
}
#endif

private struct PlaceKindPicker: View {
  @Binding var selection: PlaceKind
  var body: some View {
    Picker("Kind", selection: $selection) {
      ForEach(PlaceKind.allCases, id: \.self) { kind in
        Text(kind.rawValue.capitalized).tag(kind)
      }
    }
  }
}

private struct MonthDayPicker: View {
  let title: String
  @Binding var selection: MonthDay
  private var months: [String] { PlaceMonthName.symbols(locale: .autoupdatingCurrent) }

  var body: some View {
    HStack {
      Picker("\(title) month", selection: Binding(
        get: { selection.month },
        set: { month in selection = MonthDay(month: month, day: min(selection.day, daysIn(month))) }
      )) {
        ForEach(1...12, id: \.self) { month in Text(months[month - 1]).tag(month) }
      }
      Picker("\(title) day", selection: Binding(
        get: { selection.day }, set: { selection = MonthDay(month: selection.month, day: $0) }
      )) {
        ForEach(1...daysIn(selection.month), id: \.self) { day in Text("\(day)").tag(day) }
      }
    }
    .accessibilityElement(children: .contain)
  }

  // A leap year, so February offers the 29th.
  private func daysIn(_ month: Int) -> Int {
    var components = DateComponents()
    components.year = 2024
    components.month = month
    return Calendar.newYork.range(of: .day, in: .month, for: Calendar.newYork.date(from: components)!)!.count
  }
}

enum PlaceMonthName {
  static func symbols(locale: Locale) -> [String] {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = locale
    return calendar.monthSymbols
  }
}

struct LogPlaceVisitView: View {
  @Environment(\.dismiss) private var dismiss
  let place: Place
  let onSave: (Date, Meal?, String, Verdict?) -> Void
  @State private var day: Date
  @State private var meal: Meal?
  @State private var note = ""
  @State private var verdict: Verdict?

  init(
    place: Place, initialDay: Date? = nil, initialMeal: Meal? = nil,
    onSave: @escaping (Date, Meal?, String, Verdict?) -> Void
  ) {
    @Dependency(\.date.now) var dateNow
    self.place = place
    self.onSave = onSave
    _day = State(initialValue: initialDay ?? dateNow)
    _meal = State(initialValue: initialMeal)
  }

  var body: some View {
    Form {
      DatePicker("Day", selection: $day, displayedComponents: .date)
      if place.kind == .food { Picker("Meal", selection: $meal) {
        Text("Not set").tag(Meal?.none)
        ForEach(Meal.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
      } }
      if case .toTry = place.standing {
        Picker("Verdict", selection: $verdict) {
          Text("Decide later").tag(Verdict?.none)
          Text("Our place").tag(Optional(Verdict.ourPlace))
          Text("Would return").tag(Optional(Verdict.wouldReturn))
          Text("Once was enough").tag(Optional(Verdict.onceWasEnough))
        }
      }
      TextField("Note", text: $note, axis: .vertical)
    }
    .environment(\.calendar, Calendar.newYork)
    .environment(\.timeZone, Calendar.newYork.timeZone)
    .navigationTitle("Log visit")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(day, meal, note, verdict); dismiss() } }
    }
  }
}

private extension Calendar {
  static var newYork: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
  }
}

private func shortNYDate(_ date: Date) -> String {
  date.formatted(Date.FormatStyle(timeZone: Calendar.newYork.timeZone).month(.abbreviated).day())
}

private enum PlaceMapLayout {
  static let listMinimum: CGFloat = 320
  static let mapMinimum: CGFloat = 200
  static let dossierWidth: CGFloat = 410
  static let dossierInset: CGFloat = 12
  static let dividerWidth: CGFloat = 1
  static let minimumWidth = listMinimum + mapMinimum + dossierWidth + 2 * dossierInset + dividerWidth
}

struct PlaceMapSplitView<ListContent: View, MapContent: View>: View {
  @Environment(\.horizontalSizeClass) private var sizeClass
  @State private var dossierDetent: PresentationDetent = .large
  @State private var availableWidth: CGFloat?
  let place: Place?
  let onClose: () -> Void
  @ViewBuilder var list: () -> ListContent
  @ViewBuilder var map: () -> MapContent
  var onOpenList: ((UUID) -> Void)? = nil
  var listContext: UUID? = nil

  private var presented: Binding<Bool> {
    Binding(get: { place != nil }, set: { if !$0 { onClose() } })
  }

  var body: some View {
    Group {
      if sizeClass == .compact {
        VStack(spacing: 0) { list() }
          .sheet(isPresented: presented) {
            if let place {
              dossier(place).id(place.id)
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            }
          }
      } else {
        let fitsDossier = availableWidth.map { $0 >= PlaceMapLayout.minimumWidth }
        HStack(spacing: 0) {
          ScrollViewReader { proxy in
            list()
              .onChange(of: place?.id) { _, id in
                if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
              }
          }
          .frame(minWidth: PlaceMapLayout.listMinimum, idealWidth: 390, maxWidth: 480)
          Divider()
          map()
            .safeAreaPadding(.trailing, place == nil || fitsDossier != true ? 0 : PlaceMapLayout.dossierWidth + PlaceMapLayout.dossierInset)
            .overlay(alignment: .trailing) {
              if let place, fitsDossier == true {
                dossier(place)
                  .id(place.id)
                  .frame(width: PlaceMapLayout.dossierWidth)
                  .background(.background, in: RoundedRectangle(cornerRadius: 16))
                  .clipShape(RoundedRectangle(cornerRadius: 16))
                  .shadow(color: .black.opacity(0.22), radius: 12, y: 4)
                  .padding(PlaceMapLayout.dossierInset)
                  .transition(.move(edge: .trailing).combined(with: .opacity))
              }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
        .sheet(isPresented: Binding(
          get: { place != nil && fitsDossier == false },
          set: { if !$0 { onClose() } }
        )) {
          if let place {
            dossier(place).id(place.id)
              .presentationDetents([.medium, .large], selection: $dossierDetent)
              .presentationBackgroundInteraction(.enabled(upThrough: .medium))
          }
        }
      }
    }
    .animation(.easeInOut(duration: 0.25), value: place != nil)
  }

  private func dossier(_ place: Place) -> some View {
    PlaceDetailView(place: place, onOpenList: onOpenList, chrome: .panel(onClose: onClose), listContext: listContext)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("place-detail-sheet")
  }
}

extension MKCoordinateRegion {
  static func framing(_ places: [Place], latitude: Double, longitude: Double) -> MKCoordinateRegion? {
    guard let region = PlaceMapFraming.region(latitudes: places.map(\.latitude) + [latitude],
      longitudes: places.map(\.longitude) + [longitude]) else { return nil }
    return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: region.latitude, longitude: region.longitude),
      span: MKCoordinateSpan(latitudeDelta: region.latitudeDelta, longitudeDelta: region.longitudeDelta))
  }
  #if os(iOS)
  static func framing(_ places: [Place], including coordinate: DeviceCoordinate) -> MKCoordinateRegion? {
    guard let region = PlaceMapFraming.region(latitudes: places.map(\.latitude) + [coordinate.latitude],
      longitudes: places.map(\.longitude) + [coordinate.longitude]) else { return nil }
    return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: region.latitude, longitude: region.longitude),
      span: MKCoordinateSpan(latitudeDelta: region.latitudeDelta, longitudeDelta: region.longitudeDelta))
  }
  #endif

  static func framing(_ places: [Place]) -> MKCoordinateRegion? {
    guard let region = PlaceMapFraming.region(latitudes: places.map(\.latitude), longitudes: places.map(\.longitude))
    else { return nil }
    return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: region.latitude, longitude: region.longitude),
      span: MKCoordinateSpan(latitudeDelta: region.latitudeDelta, longitudeDelta: region.longitudeDelta))
  }
}

enum PlaceMapFocus {
  static func pan(to place: Place, camera: Binding<MapCameraPosition>, region: MKCoordinateRegion?) {
    guard let region else { return }
    let coordinate = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
    if abs(coordinate.latitude - region.center.latitude) > region.span.latitudeDelta / 2 ||
      abs(coordinate.longitude - region.center.longitude) > region.span.longitudeDelta / 2 {
      withAnimation {
        camera.wrappedValue = .region(MKCoordinateRegion(center: coordinate, span: region.span))
      }
    }
  }
}

struct PlaceMapFilterKey: Equatable {
  var kind: String
  var meal: String
  var standing: String
  var open: String
  var list: String
  var labels: String
  var includesNotForUs: Bool
  var hidesOutOfSeason: Bool
  var onlyTryingForTable: Bool = false
}

/// Add to list… from a place: the page choices come from every entry on the list, not only this place's.
/// Reads the whole list for its ratings and pages: the dossier's own entries are only this place's.
private struct EditListEntryEditor: View {
  let list: PlaceList
  let entry: PlaceListEntry
  @FetchAll(PlaceListEntry.none) private var entries: [PlaceListEntry]
  @State private var model = ListsModel()

  init(list: PlaceList, entry: PlaceListEntry) {
    self.list = list
    self.entry = entry
    let listID = list.id
    _entries = FetchAll(PlaceListEntry.where { $0.listID.eq(listID) })
  }

  var body: some View {
    ListEntryEditor(fields: .init(entry), pages: PlaceListPages.pages(of: list, entries: entries),
      ratings: entries.filter { $0.leftOn == nil }.compactMap(\.ratingAsListed)) { fields in
      try await model.editEntry(entryID: entry.id, fields: fields)
    }
  }
}

private struct AddToListEditor: View {
  let list: PlaceList
  let place: Place
  @FetchAll(PlaceListEntry.none) private var entries: [PlaceListEntry]
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.date.now) private var dateNow

  init(list: PlaceList, place: Place) {
    self.list = list
    self.place = place
    let listID = list.id
    _entries = FetchAll(PlaceListEntry.where { $0.listID.eq(listID) })
  }

  var body: some View {
    ListEntryEditor(fields: .init(nameAsListed: place.name), pages: PlaceListPages.pages(of: list, entries: entries), ratings: entries.filter { $0.leftOn == nil }.compactMap(\.ratingAsListed)) { fields in
      let date = dateNow, placeID = place.id, listID = list.id
      try await database.write { db in
        try PlaceListOperations.addEntry(fields, placeID: placeID, listID: listID, now: date, in: db)
      }
    }
  }
}
