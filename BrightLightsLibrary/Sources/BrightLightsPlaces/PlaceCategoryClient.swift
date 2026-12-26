import Dependencies
import Foundation
import MapKit

public struct PlaceCategoryClient: Sendable {
  public var category: @Sendable (String) async throws -> String?

  public init(category: @escaping @Sendable (String) async throws -> String?) {
    self.category = category
  }

  public static let live = Self { identifier in
    guard let id = MKMapItem.Identifier(rawValue: identifier) else { throw URLError(.badURL) }
    let request = MKMapItemRequest(mapItemIdentifier: id)
    return try await request.mapItem.pointOfInterestCategory?.rawValue
  }
}

private enum PlaceCategoryClientKey: DependencyKey {
  static let liveValue = PlaceCategoryClient.live
  static let testValue = PlaceCategoryClient { _ in nil }
}

extension DependencyValues {
  public var placeCategoryClient: PlaceCategoryClient {
    get { self[PlaceCategoryClientKey.self] }
    set { self[PlaceCategoryClientKey.self] = newValue }
  }
}
