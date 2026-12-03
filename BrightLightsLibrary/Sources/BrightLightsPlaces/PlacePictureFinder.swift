import BrightLightsExtraction
import Dependencies
import Foundation
import ImagingKit
import PageImagesKit

private actor PictureRobotsCache {
  static let shared = PictureRobotsCache()
  private var values: [String: RobotsRules] = [:]

  func get(_ host: String) -> RobotsRules? { values[host] }
  func set(_ value: RobotsRules, for host: String) { values[host] = value }
}

public struct PlacePictureFinder: Sendable {
  public enum Failure: Error, LocalizedError, Equatable, Sendable {
    case noWebsite
    case disallowed
    case blocked
    case unreachable
    case noPicture

    public var errorDescription: String? {
      switch self {
      case .noWebsite: "This place has no website."
      case .disallowed: "The website does not allow this page to be checked."
      case .blocked: "The website blocked the request. Try again later."
      case .unreachable: "The website could not be reached."
      case .noPicture: "No new pictures were found on the website."
      }
    }
  }

  public struct Result: Sendable, Equatable {
    public var image: ProcessedImage
    public var imageURL: URL
  }

  private struct Candidate: Sendable {
    var index: Int
    var data: Data
    var url: URL
    var width: Int
    var height: Int
    var score: Double
  }

  private static let maximumImageCandidates = 8
  private static let maximumImageBytes = 10 * 1024 * 1024

  @Dependency(\.pictureFetchClient) private var client
  @Dependency(\.imageRecommender) private var imageRecommender

  public init() {}

  /// Finds and ranks up to `limit` usable images from a place's own website.
  /// Requests are sequential and bounded: one robots file, one page, then at most
  /// eight candidate images.
  public func find(
    websiteURL rawURL: String?, skipping: Set<String> = [], limit: Int = 4
  ) async throws -> [Result] {
    guard let rawURL, let storedURL = URL(string: rawURL), let host = storedURL.host,
      ["http", "https"].contains(storedURL.scheme?.lowercased() ?? "")
    else { throw Failure.noWebsite }

    let pageURL = upgraded(storedURL)
    let rules = try await robotsRules(for: pageURL, host: host)
    guard rules.allows(pageURL) else { throw Failure.disallowed }

    let page: PictureFetchResponse
    do {
      page = try await client.fetch(pageURL, nil)
    } catch {
      throw Failure.unreachable
    }
    if page.statusCode == 403 || page.statusCode == 429 { throw Failure.blocked }
    guard (200..<300).contains(page.statusCode),
      page.contentType?.lowercased().contains("text/html") == true
    else { throw Failure.noPicture }

    let urls = PageImageCandidates.urls(
      inHTML: String(decoding: page.data, as: UTF8.self), pageURL: page.effectiveURL
    ).filter { !skipping.contains($0.absoluteString) }

    var candidates: [Candidate] = []
    for (index, url) in urls.prefix(Self.maximumImageCandidates).enumerated() {
      guard !Task.isCancelled else { throw CancellationError() }
      guard let response = try? await client.fetch(url, Self.maximumImageBytes),
        (200..<300).contains(response.statusCode),
        response.data.count <= Self.maximumImageBytes,
        let dimensions = ImageDimensions.read(response.data),
        max(dimensions.width, dimensions.height) >= ImageRanking.minimumLongestEdge
      else { continue }

      let score = await imageRecommender(response.data)
      candidates.append(Candidate(
        index: index, data: response.data, url: url,
        width: dimensions.width, height: dimensions.height, score: score
      ))
    }

    let ordered = ImageRanking.ordered(candidates.map {
      ImageRankingCandidate(index: $0.index, visionScore: $0.score, width: $0.width, height: $0.height)
    })
    let candidatesByIndex = Dictionary(uniqueKeysWithValues: candidates.map { ($0.index, $0) })
    var results: [Result] = []
    for ranked in ordered.prefix(max(0, limit)) {
      guard let candidate = candidatesByIndex[ranked.index] else { continue }
      guard let image = await Task.detached(priority: .userInitiated, operation: {
        ImageProcessing.process(candidate.data)
      }).value else { continue }
      results.append(Result(image: image, imageURL: candidate.url))
    }

    guard !results.isEmpty else { throw Failure.noPicture }
    return results
  }

  private func robotsRules(for pageURL: URL, host: String) async throws -> RobotsRules {
    if let cached = await PictureRobotsCache.shared.get(host) { return cached }

    var components = URLComponents(url: pageURL, resolvingAgainstBaseURL: false)!
    components.path = "/robots.txt"
    components.query = nil
    let response = try? await client.fetch(components.url!, nil)
    if response?.statusCode == 403 || response?.statusCode == 429 { throw Failure.blocked }

    let text = response.flatMap {
      $0.statusCode == 200 ? String(decoding: $0.data, as: UTF8.self) : nil
    } ?? ""
    let rules = RobotsRules(text: text)
    // A robots.txt request that failed allows this find, but is retried next time.
    if response != nil { await PictureRobotsCache.shared.set(rules, for: host) }
    return rules
  }

  private func upgraded(_ url: URL) -> URL {
    guard url.scheme?.lowercased() == "http",
      var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    else { return url }
    components.scheme = "https"
    return components.url ?? url
  }
}
