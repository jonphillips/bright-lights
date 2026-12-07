import BrightLightsExtraction
import Dependencies
import Foundation
import ImagingKit
import PageImagesKit

public struct ChatStagedImageFetcher: Sendable {
  @Dependency(\.pictureFetchClient) private var client
  @Dependency(\.continuousClock) private var clock

  public init() {}

  /// Fetches and processes staged images before import opens its database transaction.
  /// The byte cap matches ListPhotoFetcher so chat and list images share the same resource bound.
  public func fetch(_ contract: BLPlacesContract) async -> [Int: ProcessedImage] {
    let maximumImageBytes = 10 * 1024 * 1024
    var rulesByHost: [String: RobotsRules] = [:]
    var delayByHost: [String: TimeInterval] = [:]
    var images: [Int: ProcessedImage] = [:]

    for (index, place) in contract.places.enumerated() {
      guard let imageText = place.image_url, let url = URL(string: imageText),
        let host = url.host?.lowercased() else { continue }
      do {
        let rules: RobotsRules
        if let cached = rulesByHost[host] {
          rules = cached
        } else {
          guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { continue }
          components.path = "/robots.txt"
          components.query = nil
          guard let robotsURL = components.url else { continue }
          let response = try? await client.fetch(robotsURL, nil)
          if response?.statusCode == 403 || response?.statusCode == 429 { continue }
          rules = RobotsRules(text: response.flatMap {
            $0.statusCode == 200 ? String(decoding: $0.data, as: UTF8.self) : nil
          } ?? "")
          rulesByHost[host] = rules
          delayByHost[host] = max(1, rules.crawlDelay ?? 0)
        }
        guard rules.allows(url) else { continue }
        try await clock.sleep(for: .milliseconds(Int64((delayByHost[host] ?? 1) * 1_000)))
        let response = try await client.fetch(url, maximumImageBytes)
        guard (200..<300).contains(response.statusCode), response.data.count <= maximumImageBytes,
          let image = await Task.detached(priority: .userInitiated, operation: {
            ImageProcessing.process(response.data)
          }).value else { continue }
        images[index] = image
      } catch {
        continue
      }
    }
    return images
  }
}
