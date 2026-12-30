import BrightLightsExtraction
import BrightLightsSchema
import Foundation
import MapPlacesKit

public enum IncomingPlaceOrigin: Sendable, Equatable {
  case list(pageURL: String, title: String?, publisher: String?, updating: PlaceList?)
  case chat(title: String, note: String?, fileURL: URL?)
}

public struct IncomingChatLabel: Sendable, Equatable, Identifiable {
  public var id: String { "\(facet ?? "")|\(name)" }
  public var facet: String?
  public var name: String
  public var existingLabelID: UUID?
  public var closestLabelName: String?
  public var accepted: Bool

  public init(facet: String?, name: String, existingLabelID: UUID?, closestLabelName: String? = nil, accepted: Bool) {
    self.facet = facet; self.name = name; self.existingLabelID = existingLabelID
    self.closestLabelName = closestLabelName; self.accepted = accepted
  }
}

public enum IncomingPlaceMatch: Sendable, Equatable {
  case matched(MapPlace, foundBy: ListSearchStep?)
  case uncertain([MapPlace])
  case searching
  case notFound
  case searchFailed
  case skipped
}

public struct IncomingPlaceRow: Identifiable, Sendable, Equatable {
  public var id: UUID
  public var entry: ExtractedListEntry
  public var match: IncomingPlaceMatch
  public var existingListEntry: PlaceListEntry?
  public var been: Bool
  public var standing: PlaceStanding?
  public var skippedMatch: IncomingPlaceMatch?
  public var savedPlaceID: UUID?
  public var chatWhy: String?
  public var chatImageURL: String?
  public var chatImagePage: String?
  public var chatLabels: [IncomingChatLabel]
  public var acceptsChatImage: Bool
  public var chatIndex: Int?

  public init(id: UUID = UUID(), entry: ExtractedListEntry, match: IncomingPlaceMatch,
    existingListEntry: PlaceListEntry? = nil, been: Bool = false, standing: PlaceStanding? = nil,
    chatWhy: String? = nil, chatImageURL: String? = nil, chatImagePage: String? = nil,
    chatLabels: [IncomingChatLabel] = [], acceptsChatImage: Bool = true, chatIndex: Int? = nil) {
    self.id = id; self.entry = entry; self.match = match; self.skippedMatch = nil; self.savedPlaceID = nil
    self.existingListEntry = existingListEntry; self.been = been; self.standing = standing
    self.chatWhy = chatWhy; self.chatImageURL = chatImageURL; self.chatImagePage = chatImagePage
    self.chatLabels = chatLabels; self.acceptsChatImage = acceptsChatImage
    self.chatIndex = chatIndex
  }

  public var needsReview: Bool {
    switch match { case .uncertain, .searching, .notFound, .searchFailed: true; case .matched, .skipped: false }
  }

  public var matchedPlace: MapPlace? {
    if case let .matched(place, _) = match { place } else { nil }
  }

  public var wasMatchedByNameOnly: Bool {
    if case let .matched(_, foundBy) = match { foundBy == .name && entry.address != nil } else { false }
  }
}

/// Review state shared by every source of incoming places. Only rows with a resolved place are writable.
public struct IncomingPlaces: Sendable, Equatable {
  public struct ListPhotoPairing: Sendable, Equatable {
    public var photos: [PlaceListPhoto]
    public var unpaired: Int
  }
  public private(set) var origin: IncomingPlaceOrigin
  public private(set) var rows: [IncomingPlaceRow]

  public init(origin: IncomingPlaceOrigin, rows: [IncomingPlaceRow]) {
    self.origin = origin; self.rows = rows
  }

  public mutating func setOrigin(_ origin: IncomingPlaceOrigin) { self.origin = origin }

  public var importableRows: [IncomingPlaceRow] { rows.filter { if case .matched = $0.match { true } else { false } } }
  public var canImport: Bool { rows.allSatisfy { !needsReview(rowID: $0.id) || isSkipped($0) } }
  public var writeCount: Int { importableRows.count }

  public var orderedRows: [IncomingPlaceRow] {
    rows.sorted { lhs, rhs in
      let leftNeedsReview = needsReview(rowID: lhs.id)
      let rightNeedsReview = needsReview(rowID: rhs.id)
      if leftNeedsReview != rightNeedsReview { return leftNeedsReview }
      switch (lhs.entry.rank, rhs.entry.rank) {
      case let (left?, right?) where left != right: return left < right
      case (_?, nil): return true
      case (nil, _?): return false
      default: return NameOrder.areInIncreasingOrder(lhs.entry.name, rhs.entry.name)
      }
    }
  }

  public mutating func resolve(rowID: UUID, to place: MapPlace) {
    guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
    rows[index].match = .matched(place, foundBy: nil)
    rows[index].existingListEntry = nil
    rows[index].standing = nil
    rows[index].savedPlaceID = nil
    rows[index].been = false
  }

  public mutating func skip(rowID: UUID) {
    guard let index = rows.firstIndex(where: { $0.id == rowID }), !isSkipped(rows[index]) else { return }
    rows[index].skippedMatch = rows[index].match
    rows[index].match = .skipped
  }

  public mutating func undoSkip(rowID: UUID) {
    guard let index = rows.firstIndex(where: { $0.id == rowID }), case .skipped = rows[index].match else { return }
    rows[index].match = rows[index].skippedMatch ?? .notFound
    rows[index].skippedMatch = nil
  }

  public mutating func applyExisting(rowID: UUID, entry: PlaceListEntry, place: MapPlace, standing: PlaceStanding? = nil) {
    guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
    rows[index].existingListEntry = entry
    rows[index].match = .matched(place, foundBy: nil)
    rows[index].standing = standing
    if let standing, case .tried = standing { rows[index].been = true }
  }

  public mutating func setStanding(rowID: UUID, _ standing: PlaceStanding?) {
    guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
    rows[index].standing = standing
    if let standing, case .tried = standing { rows[index].been = true }
  }

  public mutating func setBeen(rowID: UUID, _ been: Bool) {
    guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
    rows[index].been = been
  }

  public mutating func setChatLabel(rowID: UUID, labelID: String, accepted: Bool) {
    guard let rowIndex = rows.firstIndex(where: { $0.id == rowID }),
      let labelIndex = rows[rowIndex].chatLabels.firstIndex(where: { $0.id == labelID }) else { return }
    rows[rowIndex].chatLabels[labelIndex].accepted = accepted
  }

  public mutating func setAcceptsChatImage(rowID: UUID, _ accepts: Bool) {
    guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
    rows[index].acceptsChatImage = accepts
  }

  public mutating func setChatLabels(rowID: UUID, _ labels: [IncomingChatLabel]) {
    guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
    rows[index].chatLabels = labels
  }

  public mutating func setMatch(rowID: UUID, _ match: IncomingPlaceMatch) {
    guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
    rows[index].match = match
  }

  public mutating func setSavedPlaceID(rowID: UUID, _ placeID: UUID?) {
    guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
    rows[index].savedPlaceID = placeID
  }

  public func needsReview(rowID: UUID) -> Bool {
    guard let row = rows.first(where: { $0.id == rowID }) else { return false }
    return row.needsReview || duplicateRank(for: rowID) != nil
  }

  public func duplicateRank(for rowID: UUID) -> Int? {
    guard let row = rows.first(where: { $0.id == rowID }), let place = row.matchedPlace else { return nil }
    let key = identity(of: place)
    let duplicates = rows.filter { $0.id != rowID && $0.matchedPlace.map { identity(of: $0) } == key }
    guard !duplicates.isEmpty else { return nil }
    let winner = ([row] + duplicates).sorted(by: Self.duplicateOrder).first
    guard winner?.id != row.id else { return nil }
    return winner?.entry.rank
  }

  private func isSkipped(_ row: IncomingPlaceRow) -> Bool {
    if case .skipped = row.match { true } else { false }
  }

  private func identity(of place: MapPlace) -> String {
    if let identifier = place.mapItemIdentifier { return "map:\(identifier)" }
    let name = PlaceNameNormalization.normalized(place.name)
    return "place:\(name)|\(place.latitude.rounded(toPlaces: 5))|\(place.longitude.rounded(toPlaces: 5))"
  }

  private static func duplicateOrder(_ lhs: IncomingPlaceRow, _ rhs: IncomingPlaceRow) -> Bool {
    if (lhs.existingListEntry != nil) != (rhs.existingListEntry != nil) { return lhs.existingListEntry != nil }
    switch (lhs.entry.rank, rhs.entry.rank) {
    case let (left?, right?) where left != right: return left < right
    case (_?, nil): return true
    case (nil, _?): return false
    default: return NameOrder.areInIncreasingOrder(lhs.entry.name, rhs.entry.name)
    }
  }

  public static func existingEntries(for incoming: [ExtractedListEntry], among existing: [PlaceListEntry]) -> [Int: PlaceListEntry] {
    var available = existing.sorted { lhs, rhs in
      switch (lhs.rank, rhs.rank) {
      case let (left?, right?) where left != right: left < right
      case (_?, nil): true
      case (nil, _?): false
      default: lhs.id.uuidString < rhs.id.uuidString
      }
    }
    var result: [Int: PlaceListEntry] = [:]
    for (index, entry) in incoming.enumerated().sorted(by: {
      ($0.element.rank ?? Int.max, $0.offset) < ($1.element.rank ?? Int.max, $1.offset)
    }) {
      let name = PlaceNameNormalization.normalized(entry.name)
      guard let matchIndex = available.firstIndex(where: {
        PlaceNameNormalization.normalized($0.nameAsListed) == name
      }) else { continue }
      result[index] = available.remove(at: matchIndex)
    }
    return result
  }

  public static func listPhotos(for incoming: [ExtractedListEntry], among existing: [PlaceListEntry]) -> ListPhotoPairing {
    let current = existing.filter { $0.leftOn == nil }
    let matches = existingEntries(for: incoming, among: current)
    let photos = incoming.enumerated().compactMap { index, entry -> PlaceListPhoto? in
      guard let saved = matches[index], let imageURL = entry.imageURL?.trimmingCharacters(in: .whitespacesAndNewlines),
        !imageURL.isEmpty else { return nil }
      return PlaceListPhoto(placeID: saved.placeID, imageURL: imageURL)
    }
    return ListPhotoPairing(photos: photos, unpaired: incoming.count - matches.count)
  }
}

private extension Double {
  func rounded(toPlaces places: Int) -> Int { Int((self * pow(10, Double(places))).rounded()) }
}

public struct PlaceListScore: Sendable, Equatable {
  public var been: Int
  public var ourPlaces: Int
  public var notForUs: Int
  public var total: Int

  public init(been: Int, ourPlaces: Int, notForUs: Int, total: Int) {
    self.been = been; self.ourPlaces = ourPlaces; self.notForUs = notForUs; self.total = total
  }

  public init(places: [Place]) {
    total = places.count
    been = places.filter { if case .tried = $0.standing { true } else { false } }.count
    ourPlaces = places.filter { $0.standing == .tried(.ourPlace) }.count
    notForUs = places.filter { $0.standing == .notForUs }.count
  }
}

public struct PlaceListProjection: Sendable {
  public enum PinStyle: Sendable, Equatable {
    case been
    case notYet
    case notForUs
  }

  /// What a pin shows: the entry's rank as a monogram, or the place kind's symbol when unranked.
  public enum PinGlyph: Sendable, Equatable {
    case rank(Int)
    case count(String)
    case symbol(String)

    /// A crowd entry's count text, else its rank, else the place kind's symbol.
    public static func make(entry: PlaceListEntry?, kind: PlaceKind, coverage: CrowdCoverage?) -> Self {
      if let count = CrowdCount.text(mentions: entry?.mentions, coverage: coverage) { return .count(count) }
      if let rank = entry?.rank { return .rank(rank) }
      return .symbol(kind.symbol)
    }
  }

  public struct Row: Identifiable, Sendable {
    public var entry: PlaceListEntry
    public var place: Place
    public var coverage: CrowdCoverage?
    public var id: UUID { entry.id }
    public var pinStyle: PinStyle {
      switch place.standing {
      case .tried: .been
      case .toTry: .notYet
      case .notForUs: .notForUs
      }
    }
    public var pinGlyph: PinGlyph { .make(entry: entry, kind: place.kind, coverage: coverage) }
  }

  public var rows: [Row]
  public var notYetRows: [Row]
  public var formerRows: [PlaceListEntry]
  public var score: PlaceListScore

  public init(entries: [PlaceListEntry], places: [Place], coverage: CrowdCoverage? = nil) {
    let byID = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let activeEntries = entries.filter { $0.leftOn == nil }
    let isCrowd = activeEntries.contains { $0.mentions != nil }
    let current = activeEntries.compactMap { entry in
      byID[entry.placeID].map { Row(entry: entry, place: $0, coverage: coverage) }
    }.sorted {
      if isCrowd {
        let left = $0.entry.mentions ?? 0
        let right = $1.entry.mentions ?? 0
        if left != right { return left > right }
        return NameOrder.areInIncreasingOrder($0.place.name, $1.place.name)
      }
      return switch ($0.entry.rank, $1.entry.rank) {
      case let (left?, right?) where left != right: left < right
      case (_?, nil): true
      case (nil, _?): false
      default: NameOrder.areInIncreasingOrder($0.place.name, $1.place.name)
      }
    }
    rows = current
    notYetRows = current.filter { if case .toTry = $0.place.standing { true } else { false } }
    formerRows = entries.filter { $0.leftOn != nil }.sorted {
      if $0.leftOn != $1.leftOn { return ($0.leftOn ?? .distantPast) > ($1.leftOn ?? .distantPast) }
      return NameOrder.areInIncreasingOrder($0.nameAsListed, $1.nameAsListed)
    }
    score = PlaceListScore(places: current.map(\.place))
  }
}

public struct PlaceListMembership: Identifiable, Equatable, Sendable {
  public var list: PlaceList
  public var rank: Int?
  public var mentions: Int?
  public var dishes: String?
  public var rating: String?
  public var id: UUID { list.id }
  public init(list: PlaceList, rank: Int?, rating: String? = nil, mentions: Int? = nil, dishes: String? = nil) {
    self.list = list
    self.rank = rank
    self.rating = rating
    self.mentions = mentions
    self.dishes = dishes
  }
  public var badgeText: String {
    let count = CrowdCount.text(mentions: mentions, coverage: list.coverage)
    return [PlaceListShortName.value(for: list), count ?? rank.map { "#\($0)" }, rating].compactMap { $0 }.joined(separator: " · ")
  }
}

public enum PlaceListNames {
  private static func words(_ name: String) -> [String] {
    let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
      .replacingOccurrences(of: "’", with: "'")
      .precomposedStringWithCanonicalMapping
    let cleaned = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "'" ? String($0) : " " }.joined()
    let words = cleaned.split(whereSeparator: \.isWhitespace).map {
      String($0).trimmingCharacters(in: CharacterSet(charactersIn: "'"))
    }.filter { !$0.isEmpty }
    return words.first == "the" ? Array(words.dropFirst()) : words
  }

  /// Searches UTF-8 bytes while accepting matches only at original word boundaries.
  static func contains(_ text: [UInt8], target: [UInt8], starts: Set<Int>, ends: Set<Int>) -> (found: Bool, comparisons: Int) {
    guard !target.isEmpty else { return (false, 0) }
    var prefix = Array(repeating: 0, count: target.count)
    var matched = 0, comparisons = 0
    if target.count > 1 {
      for index in 1..<target.count {
        while matched > 0 {
          comparisons += 1
          if target[index] == target[matched] { break }
          matched = prefix[matched - 1]
        }
        comparisons += 1
        if target[index] == target[matched] { matched += 1 }
        prefix[index] = matched
      }
    }
    matched = 0
    for (index, byte) in text.enumerated() {
      while matched > 0 {
        comparisons += 1
        if byte == target[matched] { break }
        matched = prefix[matched - 1]
      }
      comparisons += 1
      if byte == target[matched] { matched += 1 }
      if matched == target.count {
        if starts.contains(index + 1 - matched) && ends.contains(index + 1) { return (true, comparisons) }
        matched = prefix[matched - 1]
      }
    }
    return (false, comparisons)
  }

  public static func differ(place: String, listed: String) -> Bool {
    func render(_ words: [String], apostrophe: String) -> (String, Set<Int>, Set<Int>) {
      var text = "", starts: Set<Int> = [], ends: Set<Int> = []
      var offset = 0
      for word in words {
        let part = word.replacingOccurrences(of: "'", with: apostrophe)
          .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !part.isEmpty else { continue }
        if !text.isEmpty { text += " "; offset += 1 }
        starts.insert(offset)
        text += part
        offset += part.utf8.count
        ends.insert(offset)
      }
      return (text, starts, ends)
    }
    func contains(_ longer: [String], _ shorter: [String]) -> Bool {
      guard !shorter.isEmpty else { return longer.isEmpty }
      let targets = Set(["", " "].map { render(shorter, apostrophe: $0).0 })
      for variant in ["", " "] {
        let (text, starts, ends) = render(longer, apostrophe: variant)
        for target in targets where !target.isEmpty {
          if PlaceListNames.contains(Array(text.utf8), target: Array(target.utf8), starts: starts, ends: ends).found {
            return true
          }
        }
      }
      return false
    }
    let a = words(place), b = words(listed)
    return !contains(a, b) && !contains(b, a)
  }

  public static func starsAvailable(ratings: [String]) -> Bool {
    let nonempty = ratings.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    return nonempty.isEmpty || nonempty.contains { $0.contains("★") }
  }
}

public enum PlaceListRowText {
  public static func nameAndRating(name: String, rating: String?) -> String {
    guard let rating, !rating.isEmpty else { return name }
    return "\(name) · \(rating)"
  }
}

public enum PlaceListMembershipProjection {
  /// Each place's current list entries (no `leftOn`), in lists' order (`PlaceList.order`).
  public static func make(lists: [PlaceList], entries: [PlaceListEntry]) -> [UUID: [PlaceListMembership]] {
    let currentByList = PlaceListSurvivors.entriesBySurvivor(lists: lists, entries: entries)
    var memberships: [UUID: [PlaceListMembership]] = [:]
    for list in PlaceListSurvivors.uniqueLists(lists) {
      for entry in currentByList[list.id, default: []] {
        guard entry.leftOn == nil else { continue }
        memberships[entry.placeID, default: []].append(PlaceListMembership(list: list, rank: entry.rank,
          rating: entry.ratingAsListed, mentions: entry.mentions, dishes: entry.mentions == nil ? nil : entry.detailsAsListed))
      }
    }
    return memberships
  }
}

/// Intentionally lossy projection of current list memberships into a ranked tally.
public enum PlaceListTally {
  public struct Row: Identifiable, Sendable {
    public var place: Place
    public var memberships: [PlaceListMembership]
    public var share: Double?
    public var id: Place.ID { place.id }
    public var line: String { "On \(memberships.count) lists: " + memberships.map(\.badgeText).joined(separator: ", ") }
  }

  public static func make(lists: [PlaceList], entries: [PlaceListEntry], places: [Place]) -> [Row] {
    let currentByList = PlaceListSurvivors.entriesBySurvivor(lists: lists, entries: entries)
    let lengths = currentByList.mapValues { entries in
      let current = entries.filter { $0.leftOn == nil }
      return max(current.count, current.compactMap(\.rank).max() ?? 0)
    }
    let memberships = PlaceListMembershipProjection.make(lists: lists, entries: entries)
    return places.compactMap { place -> Row? in
      let memberships = memberships[place.id, default: []]
      guard memberships.count >= 2 else { return nil }
      let shares = memberships.compactMap { membership -> Double? in
        guard membership.list.coverage == nil, let rank = membership.rank,
          let length = lengths[membership.list.id], length > 0 else { return nil }
        return Double(rank) / Double(length)
      }
      let share = shares.isEmpty ? nil : shares.reduce(0, +) / Double(shares.count)
      return Row(place: place, memberships: memberships, share: share)
    }.sorted { lhs, rhs in
      if lhs.memberships.count != rhs.memberships.count { return lhs.memberships.count > rhs.memberships.count }
      switch (lhs.share, rhs.share) {
      case let (left?, right?) where left != right: return left < right
      case (_?, nil): return true
      case (nil, _?): return false
      default: break
      }
      let nameOrder = NameOrder.compare(lhs.place.name, rhs.place.name)
      if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
      return lhs.id.uuidString < rhs.id.uuidString
    }
  }
}
