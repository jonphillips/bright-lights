import BrightLightsSchema
import Dependencies
import Foundation
import ImagingKit
import SQLiteData

public struct ListIconFetcher: Sendable {
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.pictureFetchClient) private var client
  @Dependency(\.continuousClock) private var clock

  public init() {}

  /// Reuses a site icon when possible and fills only missing icons in this household.
  public func fill(householdID: UUID, pageURL: URL, candidates: [URL]) async throws {
    guard let host = PlaceListOperations.publisherHost(pageURL.absoluteString) else { return }
    let lists = try await database.read { db in
      try PlaceList.where { $0.householdID.eq(householdID) }.fetchAll(db)
    }.filter { PlaceListOperations.publisherHost($0.pageURL) == host }
    guard lists.contains(where: { $0.publisherIcon == nil }) else { return }
    var icon = lists.compactMap(\.publisherIcon).first
    if icon == nil {
      for (index, candidate) in candidates.prefix(2).enumerated() {
        if index > 0 { try await clock.sleep(for: .seconds(1)) }
        let response: PictureFetchResponse
        do { response = try await client.fetch(candidate, 1_048_576) }
        catch { continue }
        if response.statusCode == 403 || response.statusCode == 429 { return }
        guard (200..<300).contains(response.statusCode), response.data.count <= 1_048_576 else { continue }
        let image = await Task.detached(priority: .utility) {
          ImageProcessing.process(response.data, displayMaxPixel: 180)
        }.value
        guard let image, min(image.width, image.height) >= 40 else { continue }
        icon = image.display
        break
      }
    }
    guard let icon else { return }
    try await database.write { db in
      let current = try PlaceList.where { $0.householdID.eq(householdID) }.fetchAll(db)
      for list in current where list.publisherIcon == nil && PlaceListOperations.publisherHost(list.pageURL) == host {
        try PlaceList.find(list.id).update { $0.publisherIcon = #bind(icon) }.execute(db)
      }
    }
  }

}
