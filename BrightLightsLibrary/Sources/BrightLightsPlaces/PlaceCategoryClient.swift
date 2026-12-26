import Dependencies
import Foundation
@preconcurrency import MapKit

public struct PlaceCategoryClient: Sendable {
  public var category: @Sendable (String) async throws -> String?

  public init(category: @escaping @Sendable (String) async throws -> String?) {
    self.category = category
  }

  public static let live = Self { identifier in
    guard let id = MKMapItem.Identifier(rawValue: identifier) else { throw URLError(.badURL) }
    let request = CategoryRequest(MKMapItemRequest(mapItemIdentifier: id))
    return try await withTaskCancellationHandler {
      try Task.checkCancellation()
      return try await request.item().pointOfInterestCategory?.rawValue
    } onCancel: {
      request.cancel()
    }
  }
}

// MapKit's request supports cancellation from the task's cancellation handler.
private final class CategoryRequest: @unchecked Sendable {
  private let request: MKMapItemRequest

  init(_ request: MKMapItemRequest) { self.request = request }

  func item() async throws -> MKMapItem { try await request.mapItem }
  func cancel() { request.cancel() }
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
