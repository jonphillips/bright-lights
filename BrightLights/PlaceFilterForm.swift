import BrightLightsPlaces
import BrightLightsSchema
import Sharing
import SwiftUI

/// The Places Filter form: everything the chips above the list don't carry. It reads and writes the same
/// device-local settings the list does, so the list behind it follows each change.
struct PlaceFilterForm: View {
  let householdID: UUID?
  let hasApartment: Bool
  @Binding var apartmentRadius: NearRadius?
  #if os(iOS)
  let location: DeviceLocationModel
  #endif
  let lists: [PlaceList]
  let facets: [PlaceFacet]
  let labels: [PlaceLabel]
  let neighborhoodLabelIDs: Set<UUID>
  let neighborhoodLabels: [PlaceLabel]
  let canClear: Bool
  let onClear: () -> Void
  @Environment(\.dismiss) private var dismiss
  @Shared(.appStorage("brightLightsPlaceKindFilter")) private var kindFilterRaw = PlaceFilter.Kind.all.rawValue
  @Shared(.appStorage("brightLightsPlaceMealFilter")) private var mealFilterRaw = PlaceFilter.MealChoice.any.rawValue
  @Shared(.appStorage("brightLightsPlaceOpenFilter")) private var openFilterRaw = ""
  @Shared(.appStorage("brightLightsShowNotForUsPlaces")) private var includesNotForUs = false
  @Shared(.appStorage("brightLightsHideOutOfSeason")) private var hidesOutOfSeason = false
  @Shared(.appStorage("brightLightsOnlyTryingForTable")) private var onlyTryingForTable = false
  @Shared(.appStorage("brightLightsPlaceListFilter")) private var listFilterRaw = PlaceFilter.ListChoice.anyPlace.storedValue
  @Shared(.appStorage("brightLightsPlaceLabelFilter")) private var labelFilterRaw = ""

  /// The popover on the iPad needs room for every row; the iPhone's sheet takes its detent's height.
  private var popoverSize: CGSize? {
    #if os(iOS)
    UIDevice.current.userInterfaceIdiom == .phone ? nil : CGSize(width: 360, height: 640)
    #else
    CGSize(width: 360, height: 640)
    #endif
  }

  private var selectedLabelIDs: Set<UUID> {
    Set(labelFilterRaw.split(separator: ",").compactMap { UUID(uuidString: String($0)) })
  }
  private var chosenNeighborhoods: [PlaceLabel] {
    neighborhoodLabels.filter { selectedLabelIDs.contains($0.id) }
  }
  private var listChoice: PlaceFilter.ListChoice { PlaceFilter.ListChoice(storedValue: listFilterRaw, lists: lists) }
  private var isFood: Bool { PlaceFilter.Kind(rawValue: kindFilterRaw) == .food }

  var body: some View {
    NavigationStack {
      Form {
        nearSection
        Section {
          openPicker
          if isFood { mealPicker }
          listPicker
          if !neighborhoodLabels.isEmpty { neighborhoodMenu }
          labelsLink
        }
        Section {
          Toggle("Not for us", isOn: toggle($includesNotForUs, includesNotForUs))
            .accessibilityIdentifier("place-filter-not-for-us")
          Toggle("Trying for a table", isOn: toggle($onlyTryingForTable, onlyTryingForTable))
            .accessibilityIdentifier("place-filter-trying-for-table")
          Toggle("Hide out of season", isOn: toggle($hidesOutOfSeason, hidesOutOfSeason))
            .accessibilityIdentifier("place-filter-hide-out-of-season")
        }
      }
      .navigationTitle("Filter")
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Clear", action: onClear).disabled(!canClear).accessibilityIdentifier("place-filter-clear")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }.accessibilityIdentifier("place-filter-done")
        }
      }
    }
    #if os(iOS)
    .presentationDetents([.medium, .large])
    .presentationCompactAdaptation(.sheet)
    #endif
    .frame(minWidth: popoverSize?.width, minHeight: popoverSize?.height)
  }

  private func toggle(_ shared: Shared<Bool>, _ value: Bool) -> Binding<Bool> {
    Binding(get: { value }, set: { newValue in shared.withLock { $0 = newValue } })
  }

  @ViewBuilder private var nearSection: some View {
    #if os(iOS)
    let showsMe = location.state != .withheld
    #else
    let showsMe = false
    #endif
    if hasApartment || showsMe {
      Section("Near") {
        if hasApartment {
          Picker("The apartment", selection: Binding(get: { apartmentRadius }, set: { radius in
            apartmentRadius = radius
            #if os(iOS)
            if radius != nil { location.setNearRadius(nil) }
            #endif
          })) {
            Text("Off").tag(NearRadius?.none)
            ForEach(NearRadius.allCases, id: \.self) { Text("Within \($0.title)").tag(NearRadius?.some($0)) }
          }
          .accessibilityIdentifier("places-near-apartment")
        }
        #if os(iOS)
        nearMeRow
        #endif
      }
    }
  }

  #if os(iOS)
  @ViewBuilder private var nearMeRow: some View {
    switch location.state {
    case .offered, .asking:
      Button("Near me") {
        Task {
          await location.nearMeTapped()
          if location.nearRadius != nil { apartmentRadius = nil }
        }
      }
      .disabled(location.state == .asking)
    case .tracking:
      Picker("Near me", selection: Binding(get: { location.nearRadius }, set: { radius in
        if radius != nil { apartmentRadius = nil }
        location.setNearRadius(radius)
      })) {
        Text("Off").tag(NearRadius?.none)
        ForEach(NearRadius.allCases, id: \.self) { Text("Within \($0.title)").tag(NearRadius?.some($0)) }
      }
    case .withheld:
      EmptyView()
    }
  }
  #endif

  private var openPicker: some View {
    let day = openFilterRaw.isEmpty ? nil : PlaceFilter.OpenDay(storedValue: openFilterRaw)
    return Picker("Open on", selection: Binding(get: { day }, set: { value in
      $openFilterRaw.withLock { $0 = value?.storedValue ?? "" }
    })) {
      Text("Any").tag(PlaceFilter.OpenDay?.none)
      Text("Today").tag(PlaceFilter.OpenDay?.some(.today))
      ForEach(PlaceFilter.OpenDay.weekdays, id: \.storedValue) { Text($0.title).tag(PlaceFilter.OpenDay?.some($0)) }
    }
    .accessibilityIdentifier("place-filter-open-menu")
  }

  private var mealPicker: some View {
    Picker("Meal", selection: Binding(get: { PlaceFilter.MealChoice(rawValue: mealFilterRaw) ?? .any }, set: { value in
      $mealFilterRaw.withLock { $0 = value.rawValue }
    })) {
      ForEach(PlaceFilter.MealChoice.allCases, id: \.self) { choice in
        Text(choice.title).tag(choice).accessibilityIdentifier("place-filter-meal-choice-\(choice.rawValue)")
      }
    }
    .accessibilityIdentifier("place-filter-meal-menu")
  }

  private var listPicker: some View {
    let sorted = lists.sorted {
      NameOrder.areInIncreasingOrder(PlaceListShortName.value(for: $0), PlaceListShortName.value(for: $1))
    }
    return Picker("List", selection: Binding(get: { listChoice }, set: { value in
      $listFilterRaw.withLock { $0 = value.storedValue }
    })) {
      Text("Any place").tag(PlaceFilter.ListChoice.anyPlace)
      Text("On any list").tag(PlaceFilter.ListChoice.onAnyList)
      ForEach(sorted) { Text(PlaceListShortName.value(for: $0)).tag(PlaceFilter.ListChoice.list($0.id)) }
    }
    .accessibilityIdentifier("place-filter-list-menu")
  }

  private var neighborhoodMenu: some View {
    let order = NeighborhoodFilter.order(neighborhoodLabels)
    return Menu {
      Button { selectNeighborhood(nil) } label: {
        if chosenNeighborhoods.isEmpty { Label("Any", systemImage: "checkmark") } else { Text("Any") }
      }
      Divider()
      ForEach(order.likely) { neighborhoodChoice($0) }
      if !order.more.isEmpty {
        Menu("More") { ForEach(order.more) { neighborhoodChoice($0) } }
      }
    } label: {
      LabeledContent("Neighborhood", value: NeighborhoodFilter.selectedName(chosenNeighborhoods) ?? "Any")
    }
    .tint(.primary)
    .accessibilityIdentifier("place-filter-neighborhood-menu")
  }

  @ViewBuilder private func neighborhoodChoice(_ label: PlaceLabel) -> some View {
    Button { selectNeighborhood(label.id) } label: {
      if chosenNeighborhoods.contains(where: { $0.id == label.id }) {
        Label(label.name, systemImage: "checkmark")
      } else { Text(label.name) }
    }
  }

  private func selectNeighborhood(_ labelID: UUID?) {
    let selected = NeighborhoodFilter.selecting(labelID, neighborhoodIDs: neighborhoodLabelIDs, from: selectedLabelIDs)
    $labelFilterRaw.withLock { $0 = selected.sorted { $0.uuidString < $1.uuidString }.map(\.uuidString).joined(separator: ",") }
  }

  /// Neighborhood has its own row, so the Labels page neither lists it nor clears it.
  private var labelsLink: some View {
    let count = selectedLabelIDs.subtracting(neighborhoodLabelIDs).count
    return NavigationLink {
      PlaceLabelFilterSheetContent(householdID: householdID,
        facets: facets.filter { $0.seedKey != .neighborhood },
        labels: labels.filter { !neighborhoodLabelIDs.contains($0.id) },
        selectedIDs: Binding(get: { selectedLabelIDs.subtracting(neighborhoodLabelIDs) }, set: { value in
          let kept = value.subtracting(neighborhoodLabelIDs).union(selectedLabelIDs.intersection(neighborhoodLabelIDs))
          $labelFilterRaw.withLock { $0 = kept.sorted { $0.uuidString < $1.uuidString }.map(\.uuidString).joined(separator: ",") }
        }))
    } label: {
      LabeledContent("Labels", value: count == 0 ? "Any" : "\(count)")
    }
    .accessibilityIdentifier("place-filter-labels")
  }
}
