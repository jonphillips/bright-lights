import BrightLightsSchema
import Foundation

public enum PlaceCardAnchor: Sendable, Equatable {
  case pin
  case row
}

public struct PlaceCardListEntry: Equatable, Sendable {
  public var entry: PlaceListEntry
  public var list: PlaceList

  public init(entry: PlaceListEntry, list: PlaceList) {
    self.entry = entry
    self.list = list
  }
}

public struct PlaceCardContent: Equatable, Sendable {
  public struct ListEntry: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var badge: String?
    public var rank: Int?
    public var name: String?
    public var details: String?
    public var blurb: String?
  }

  public var name: String
  public var kind: PlaceKind
  public var standing: String
  public var season: String?
  public var factsSummary: String?
  public var hoursSummary: String?
  public var contextEntry: ListEntry?
  public var otherEntries: [ListEntry]

  public init(place: Place, entries: [PlaceCardListEntry], listContext: PlaceList.ID? = nil, today: Date) {
    name = place.name
    kind = place.kind
    standing = PlaceCardWords.standing(place.standing)
    season = PlaceCardWords.season(PlaceSeason.resolve(place.when, today: today), today: today)
    factsSummary = PlaceFactsSummary.make(place.facts)
    hoursSummary = PlaceFactsSummary.hoursLine(place.facts, hours: place.hours, today: today)

    let current = entries.filter { $0.entry.leftOn == nil }.sorted {
      PlaceList.order($0.list, $1.list)
    }
    let context = listContext.flatMap { id in current.first { $0.list.id == id } }
    contextEntry = context.map { item in
      let blurb = item.entry.blurb?.trimmingCharacters(in: .whitespacesAndNewlines)
      return ListEntry(id: item.entry.id, badge: nil, rank: item.entry.rank,
        name: item.entry.nameAsListed, details: item.entry.detailsAsListed,
        blurb: blurb?.isEmpty == false ? item.entry.blurb : nil)
    }
    otherEntries = current.filter { $0.entry.id != context?.entry.id }.map { item in
      let blurb = item.entry.blurb?.trimmingCharacters(in: .whitespacesAndNewlines)
      return ListEntry(id: item.entry.id,
        badge: PlaceListMembership(list: item.list, rank: item.entry.rank, rating: item.entry.ratingAsListed,
          mentions: item.entry.mentions).badgeText,
        rank: nil, name: nil, details: item.entry.mentions == nil ? nil : item.entry.detailsAsListed, blurb: blurb?.isEmpty == false ? item.entry.blurb : nil)
    }
  }
}
