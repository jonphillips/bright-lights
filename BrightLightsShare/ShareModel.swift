import BrightLightsExtraction
import BrightLightsPlaces
import BrightLightsSchema
import CloudSyncKit
import Dependencies
import Foundation
import MapPlacesKit
import Observation
import SQLiteData
import WebExtractorKit

@MainActor
@Observable
final class ShareModel {
  enum Destination: Equatable {
    case loading
    case already(Place)
    case add(MapPlace)
    case search(String)
    case saving
    case saved
    case failure(String)
  }

  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @Dependency(\.uuid) private var uuid
  @ObservationIgnored @Dependency(\.date.now) private var dateNow

  private(set) var destination: Destination
  private(set) var householdID: UUID?
  var draftName = ""
  private(set) var sharedPageName: String?
  private(set) var sharedPageAddress: String?
  var kind: PlaceKind = .other
  var standing: PlaceStanding = .toTry(.normal)

  init(error: String? = nil) {
    destination = error.map(Destination.failure) ?? .loading
  }

  func prepare(providers: [NSItemProvider]) async {
    guard case .loading = destination else { return }
    do {
      let saved = try await savedPlaces()
      householdID = saved.householdID
      if let candidate = await MapPlaceShareCandidate.from(providers) {
        await resolve(candidate, savedPlaces: saved.places)
        return
      }
      guard let page = await SharedWebPage.from(providers),
        let details = (page.html.flatMap({ PlacePageDetails.read(from: $0) })
          ?? page.title.map({ PlacePageDetails(name: $0) }))
      else {
        destination = .failure("Bright Lights couldn't find a place name on this share.")
        return
      }
      sharedPageName = details.name
      sharedPageAddress = details.address
      let match = try await ListMatching().match([
        ExtractedListEntry(name: details.name, address: details.address)
      ])
      if case let .matched(candidate)? = match.matches.first {
        set(candidate, savedPlaces: saved.places)
      } else {
        destination = .search(details.name)
      }
    } catch is CancellationError {
      return
    } catch {
      destination = .failure(error.localizedDescription)
    }
  }

  func mapPlaceSelected(_ candidate: MapPlace) async {
    do {
      let saved = try await savedPlaces()
      householdID = saved.householdID
      set(candidate, savedPlaces: saved.places)
    } catch is CancellationError {
      return
    } catch {
      destination = .failure(error.localizedDescription)
    }
  }

  func saveButtonTapped() async {
    guard case let .add(candidate) = destination, let householdID else { return }
    destination = .saving
    do {
      let pendingBefore = try await CloudSync.pendingRecordZoneChangeCount(in: database)
      let newID = uuid()
      var editedCandidate = candidate
      editedCandidate.name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
      let captured = editedCandidate
      let selectedKind = kind
      let selectedStanding = standing
      let timestamp = dateNow
      let saved = try await database.write { db in
        try PlaceOperations.add(captured, kind: selectedKind, householdID: householdID,
          standing: selectedStanding, now: timestamp, id: newID, in: db)
      }
      guard saved.id == newID else {
        destination = .already(saved)
        return
      }
      _ = try? await CloudSync.waitForPendingRecordZoneChanges(
        in: database, exceeding: pendingBefore, timeout: .seconds(2)
      )
      destination = .saved
    } catch is CancellationError {
      destination = .add(candidate)
    } catch {
      destination = .failure(error.localizedDescription)
    }
  }

  /// A contact card or dropped pin has no Apple Maps identity; look for one near it. Without a match the
  /// shared location still stands (a contact card is added at its address), and the form offers Search Maps.
  private func resolve(_ candidate: MapPlace, savedPlaces: [Place]) async {
    guard candidate.mapItemIdentifier == nil else {
      set(candidate, savedPlaces: savedPlaces)
      return
    }
    do {
      let match = try await ListMatching().match([
        ExtractedListEntry(name: candidate.name, address: candidate.address,
          latitude: candidate.latitude, longitude: candidate.longitude)
      ])
      if case let .matched(resolved)? = match.matches.first {
        set(resolved, savedPlaces: savedPlaces)
      } else {
        set(candidate, savedPlaces: savedPlaces)
      }
    } catch is CancellationError {
      return
    } catch {
      set(candidate, savedPlaces: savedPlaces)
    }
  }

  private func set(_ candidate: MapPlace, savedPlaces: [Place]) {
    switch PlaceMapAction.resolve(candidate: candidate, savedPlaces: savedPlaces) {
    case .add:
      draftName = candidate.name
      kind = PlaceKind(pointOfInterestCategory: candidate.pointOfInterestCategory)
      standing = .toTry(.normal)
      destination = .add(candidate)
    case let .open(place):
      destination = .already(place)
    }
  }

  private func savedPlaces() async throws -> (householdID: UUID, places: [Place]) {
    try await database.read { db in
      let sharing = try Household.sharingLookup(in: db)
      guard let household = try Household.canonical(in: db, sharing: sharing) else {
        throw ShareError.householdUnavailable
      }
      let places = try Place.fetchAll(db).filter { $0.householdID == household.id }
      return (household.id, places)
    }
  }

  private enum ShareError: LocalizedError {
    case householdUnavailable
    var errorDescription: String? { "Bright Lights couldn't find the household's places." }
  }
}

extension PlaceKind {
  var shareTitle: LocalizedStringResource {
    switch self {
    case .food: "Food"
    case .drink: "Drink"
    case .coffee: "Coffee"
    case .park: "Park"
    case .shop: "Shop"
    case .sight: "Sight"
    case .activity: "Activity"
    case .other: "Other"
    }
  }
}

extension PlaceStanding {
  static var shareOptions: [ShareStandingOption] {
    [
      ShareStandingOption(title: "To try", standing: .toTry(.normal)),
      ShareStandingOption(title: "To try · High priority", standing: .toTry(.high)),
      ShareStandingOption(title: "To try · Someday", standing: .toTry(.someday)),
      ShareStandingOption(title: "Tried", standing: .tried(nil)),
      ShareStandingOption(title: "Our place", standing: .tried(.ourPlace)),
      ShareStandingOption(title: "Would return", standing: .tried(.wouldReturn)),
      ShareStandingOption(title: "Once was enough", standing: .tried(.onceWasEnough)),
      ShareStandingOption(title: "Not for us", standing: .notForUs),
    ]
  }

  var shareTitle: LocalizedStringResource {
    Self.shareOptions.first(where: { $0.standing == self })?.title ?? "To try"
  }
}

struct ShareStandingOption: Identifiable {
  var title: LocalizedStringResource
  var standing: PlaceStanding
  var id: String { standing.rawValue }
}
