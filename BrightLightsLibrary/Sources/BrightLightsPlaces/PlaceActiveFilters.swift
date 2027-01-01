import Foundation

extension PlaceFilter {
  /// One narrowing choice that is on, as the chip above the Places list shows it.
  public enum ActiveFilter: CaseIterable, Equatable, Sendable, Identifiable {
    case near, open, meal, list, neighborhood, labels, notForUs, outOfSeason, tryingForTable

    public var id: Self { self }
  }

  public struct ActiveChip: Equatable, Sendable, Identifiable {
    public var filter: ActiveFilter
    public var title: String
    public var id: ActiveFilter { filter }
  }

  /// The filters that are on, in a fixed order, titled by `ChipTitle`. The kind and the standing aren't here:
  /// they have their own controls. `nearRadius` is the radius picked, which can be set before a place to
  /// measure from is known. `neighborhoodLabelIDs` is every neighborhood label, so a neighborhood isn't
  /// counted as a label; `neighborhoodName` is what the chosen one is called. `nearIsApartment` says the
  /// radius is measured from the apartment rather than from the device.
  public func activeFilters(
    nearRadius: NearRadius? = nil, nearIsApartment: Bool = false, neighborhoodLabelIDs: Set<UUID> = [],
    neighborhoodName: String? = nil
  ) -> [ActiveChip] {
    var chips: [ActiveChip] = []
    if let radius = nearRadius ?? near?.radius {
      chips.append(ActiveChip(filter: .near, title: ChipTitle.near(radius, ofApartment: nearIsApartment)))
    }
    if let open { chips.append(ActiveChip(filter: .open, title: ChipTitle.open(open))) }
    if kind == .food, meal != .any { chips.append(ActiveChip(filter: .meal, title: ChipTitle.meal(meal))) }
    if listChoice != .anyPlace { chips.append(ActiveChip(filter: .list, title: ChipTitle.list(listChoice, lists: lists))) }
    if !selectedLabelIDs.isDisjoint(with: neighborhoodLabelIDs) {
      chips.append(ActiveChip(filter: .neighborhood, title: neighborhoodName ?? "Neighborhood"))
    }
    let labelCount = selectedLabelIDs.subtracting(neighborhoodLabelIDs).count
    if labelCount > 0 { chips.append(ActiveChip(filter: .labels, title: ChipTitle.labels(count: labelCount))) }
    if includesNotForUs { chips.append(ActiveChip(filter: .notForUs, title: "Not for us")) }
    if hidesOutOfSeason { chips.append(ActiveChip(filter: .outOfSeason, title: "Hide out of season")) }
    if onlyTryingForTable { chips.append(ActiveChip(filter: .tryingForTable, title: "Trying for a table")) }
    return chips
  }

  /// This filter with one of its choices off and every other choice as it was.
  public func turningOff(_ filter: ActiveFilter, neighborhoodLabelIDs: Set<UUID> = []) -> PlaceFilter {
    var result = self
    switch filter {
    case .near: result.near = nil
    case .open: result.open = nil
    case .meal: result.meal = .any
    case .list: result.listChoice = .anyPlace
    case .neighborhood: result.selectedLabelIDs.subtract(neighborhoodLabelIDs)
    case .labels: result.selectedLabelIDs.formIntersection(neighborhoodLabelIDs)
    case .notForUs: result.includesNotForUs = false
    case .outOfSeason: result.hidesOutOfSeason = false
    case .tryingForTable: result.onlyTryingForTable = false
    }
    return result
  }
}
