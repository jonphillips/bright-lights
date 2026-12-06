import Foundation

public struct PlaceListLabeling: Equatable, Sendable {
  public var addNeighborhoods: Bool
  public var labelIDs: [UUID]

  public init(addNeighborhoods: Bool = true, labelIDs: [UUID] = []) {
    self.addNeighborhoods = addNeighborhoods
    self.labelIDs = labelIDs
  }

  public struct Count: Equatable, Sendable, Identifiable {
    public var name: String
    public var count: Int
    public var isNew: Bool
    public var id: String { name }

    public init(name: String, count: Int, isNew: Bool) {
      self.name = name
      self.count = count
      self.isNew = isNew
    }
  }

  public struct Summary: Equatable, Sendable {
    public var neighborhoods: [Count]
    public var alreadyHadNeighborhood: Int
    public var noMapName: Int
    public var chosenLabels: [Count]
    public var totalNeighborhoods: Int { neighborhoods.reduce(0) { $0 + $1.count } }
    public var totalChosenLabelAssignments: Int { chosenLabels.reduce(0) { $0 + $1.count } }
  }

  public struct Preview: Equatable, Sendable {
    public var summary: Summary
    public var neighborhoods: [(place: Place, name: String)]
    public var alreadyLabeledPlaceIDs: Set<UUID>
    public var noMapNamePlaceIDs: Set<UUID>

    public static func == (lhs: Self, rhs: Self) -> Bool {
      guard lhs.summary == rhs.summary, lhs.neighborhoods.count == rhs.neighborhoods.count,
        lhs.alreadyLabeledPlaceIDs == rhs.alreadyLabeledPlaceIDs,
        lhs.noMapNamePlaceIDs == rhs.noMapNamePlaceIDs else { return false }
      return zip(lhs.neighborhoods, rhs.neighborhoods).allSatisfy {
        $0.0.place.id == $0.1.place.id && $0.0.name == $0.1.name
      }
    }
  }

  public static func preview(places: [Place], assignments: [PlaceLabelAssignment], vocabulary: PlaceVocabulary,
    addNeighborhoods: Bool = true, labelIDs: [UUID] = [],
    neighborhoodName: @Sendable (Double, Double) -> String?) -> Preview {
    let neighborhoodFacet = vocabulary.facets.first(where: { $0.seedKey == .neighborhood })
    let neighborhoodIDs = Set(neighborhoodFacet?.labels.map(\.id) ?? [])
    let assignedByPlace = Dictionary(grouping: assignments, by: \.placeID)
    var already = Set<UUID>()
    for place in places {
      for assignment in assignedByPlace[place.id, default: []] {
        let survivor = vocabulary.survivorIDs[assignment.labelID] ?? assignment.labelID
        if neighborhoodIDs.contains(survivor) { already.insert(place.id); break }
      }
    }

    var mapped: [(place: Place, name: String)] = []
    var noName = Set<UUID>()
    if addNeighborhoods, neighborhoodFacet != nil {
      for place in places where !already.contains(place.id) {
        if let name = neighborhoodName(place.latitude, place.longitude) { mapped.append((place, name)) }
        else { noName.insert(place.id) }
      }
    }

    let existingNames = Set((neighborhoodFacet?.labels ?? []).map { PlaceLabel.normalized($0.name) })
    let groupedNeighborhoods = Dictionary(grouping: mapped, by: { PlaceLabel.normalized($0.name) })
    let neighborhoodCounts = groupedNeighborhoods.values.compactMap { group -> Count? in
      guard let first = group.first else { return nil }
      return Count(name: first.name, count: group.count,
        isNew: !existingNames.contains(PlaceLabel.normalized(first.name)))
    }.sorted { PlaceLabel.normalized($0.name) < PlaceLabel.normalized($1.name) }

    let allLabels = vocabulary.facets.flatMap(\.labels) + vocabulary.looseLabels
    let labelsByID = Dictionary(uniqueKeysWithValues: allLabels.map { ($0.id, $0) })
    let facetByLabelID = Dictionary(uniqueKeysWithValues: vocabulary.facets.flatMap { facet in
      facet.labels.map { ($0.id, facet.id) }
    })
    let assignmentsByPlace = Dictionary(grouping: assignments, by: \.placeID)
    let uniqueLabelIDs = Array(Set(labelIDs)).sorted { $0.uuidString < $1.uuidString }
    let labelCounts = uniqueLabelIDs.compactMap { requestedID -> Count? in
      let labelID = vocabulary.survivorIDs[requestedID] ?? requestedID
      guard let label = labelsByID[labelID] else { return nil }
      let labelFacetID = facetByLabelID[label.id]
      var count = 0
      for place in places {
        let hasNeighborhood = already.contains(place.id) || mapped.contains { $0.place.id == place.id }
        if labelFacetID == neighborhoodFacet?.id && hasNeighborhood { continue }
        let existingIDs = Set(assignmentsByPlace[place.id, default: []].map { vocabulary.survivorIDs[$0.labelID] ?? $0.labelID })
        if !existingIDs.contains(labelID) { count += 1 }
      }
      return Count(name: label.name, count: count, isNew: false)
    }

    return Preview(summary: Summary(neighborhoods: neighborhoodCounts, alreadyHadNeighborhood: already.count,
      noMapName: noName.count, chosenLabels: labelCounts), neighborhoods: mapped,
      alreadyLabeledPlaceIDs: already, noMapNamePlaceIDs: noName)
  }
}
