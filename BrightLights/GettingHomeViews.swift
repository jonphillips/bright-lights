import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import SQLiteData
import SwiftUI

extension EnvironmentValues {
  @Entry var travelTimes: TravelTimes?
}

struct TravelRequest: Hashable {
  var from: Coordinate
  var to: Coordinate
  var departure: Date?
}

struct GettingHomeEstimate: ViewModifier {
  /// `inline` runs on after a row's detail.
  enum Style { case row, inline, listingDetail, placeDetail }
  let request: TravelRequest?
  let style: Style
  @Environment(\.travelTimes) private var travelTimes
  @Dependency(\.date.now) private var now
  @State private var walk: Int?
  @State private var transit: Int?

  func body(content: Content) -> some View {
    Group {
      content.task(id: request) {
        walk = nil; transit = nil
        guard let request, let travelTimes else { return }
        let departure = request.departure ?? (style == .placeDetail ? now : nil)
        let walking = await travelTimes.minutes(from: request.from, to: request.to, mode: .walking, departingAt: departure)
        guard !Task.isCancelled else { return }
        walk = walking
        if (style != .row && style != .inline) || walking.map({ $0 > 20 }) != false {
          let transitTime = await travelTimes.minutes(from: request.from, to: request.to, mode: .transit, departingAt: departure)
          guard !Task.isCancelled else { return }
          transit = transitTime
        }
      }
      switch style {
      case .row:
        if let text = GettingHome.rowText(walk: walk, transit: transit) {
          Label(text, systemImage: walk.map { $0 <= 20 } == true ? "figure.walk" : "tram.fill")
            .font(.caption).foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("listing-getting-home")
        }
      case .inline:
        if let text = GettingHome.rowText(walk: walk, transit: transit) {
          Text("· \(text)")
            .lineLimit(1)
            .layoutPriority(1)
            .accessibilityIdentifier("listing-getting-home")
        }
      case .listingDetail:
        if let text = GettingHome.detailText(walk: walk, transit: transit), let departure = request?.departure {
          VStack(alignment: .leading) {
            LabeledContent("Getting home", value: text)
            Text("leaving about \(departure.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: TimeZone(identifier: "America/New_York")!)))")
              .font(.caption).foregroundStyle(.secondary)
          }.accessibilityElement(children: .combine).accessibilityIdentifier("listing-detail-getting-home")
        }
      case .placeDetail:
        if let text = GettingHome.detailText(walk: walk, transit: transit) {
          LabeledContent("From the apartment", value: text)
            .accessibilityIdentifier("place-detail-from-apartment")
        }
      }
    }
  }
}

struct ListingGettingHome: ViewModifier {
  let listing: Listing
  let style: GettingHomeEstimate.Style
  @FetchAll(Source.none) private var sources: [Source]
  @FetchAll private var households: [Household]

  init(listing: Listing, style: GettingHomeEstimate.Style) {
    self.listing = listing
    self.style = style
    _sources = FetchAll(Source.where { $0.id.eq(listing.sourceID) })
  }

  private var request: TravelRequest? {
    guard let source = sources.first(where: { $0.id == listing.sourceID }),
      let venue = Source.venueLocation(for: source.registryID),
      let apartment = households.first(where: { $0.id == source.householdID })?.apartment,
      let departure = GettingHome.departure(for: listing) else { return nil }
    return TravelRequest(from: Coordinate(latitude: venue.latitude, longitude: venue.longitude),
      to: Coordinate(latitude: apartment.latitude, longitude: apartment.longitude), departure: departure)
  }

  func body(content: Content) -> some View {
    content.modifier(GettingHomeEstimate(request: request, style: style))
  }
}
