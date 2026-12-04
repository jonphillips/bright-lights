import BrightLightsExtraction
import BrightLightsSchema
import Dependencies
import Foundation
import ImagingKit
import SQLiteData

public struct ListPhotoSummary: Sendable, Equatable {
  public enum Stop: Sendable, Equatable { case blocked(String) }
  public var added = 0
  public var alreadyHadPicture = 0
  public var failed = 0
  public var disallowed = 0
  public var unpaired = 0
  public var stopped: Stop?

  public init(added: Int = 0, alreadyHadPicture: Int = 0, failed: Int = 0, disallowed: Int = 0,
    unpaired: Int = 0, stopped: Stop? = nil) {
    self.added = added; self.alreadyHadPicture = alreadyHadPicture; self.failed = failed
    self.disallowed = disallowed; self.unpaired = unpaired; self.stopped = stopped
  }
}

public struct ListPhotoFetcher: Sendable {
  private static let maximumImageBytes = 10 * 1024 * 1024
  @Dependency(\.defaultDatabase) private var database
  @Dependency(\.pictureFetchClient) private var client
  @Dependency(\.date.now) private var dateNow
  @Dependency(\.uuid) private var uuid
  @Dependency(\.continuousClock) private var clock

  public init() {}

  public static func uniquePhotos(_ photos: [PlaceListPhoto]) -> [PlaceListPhoto] {
    var seen = Set<UUID>()
    return photos.filter { seen.insert($0.placeID).inserted }
  }

  private enum ImageResult {
    case added
    case alreadyHadPicture
    case failed
    case blocked(String)
  }

  public func fetch(_ photos: [PlaceListPhoto], unpaired: Int = 0,
    progress: @escaping @Sendable (Int, Int) async -> Void = { _, _ in }) async throws -> ListPhotoSummary {
    var summary = ListPhotoSummary(unpaired: unpaired)
    let photos = Self.uniquePhotos(photos)
    var rulesByHost: [String: RobotsRules] = [:]
    var delayByHost: [String: TimeInterval] = [:]
    var imageRequests = 0

    for (index, photo) in photos.enumerated() {
      if Task.isCancelled { break }
      await progress(index, photos.count)
      let state: (Bool, Bool)
      do {
        state = try await database.read { db in
          (try Place.find(photo.placeID).fetchOne(db) != nil,
            try PlaceImage.where { $0.placeID.eq(photo.placeID) }.fetchCount(db) > 0)
        }
      } catch { summary.failed += 1; continue }
      guard state.0 else { continue }
      if state.1 { summary.alreadyHadPicture += 1; continue }
      guard let source = URL(string: photo.imageURL), let sourceHost = source.host,
        ["http", "https"].contains(source.scheme?.lowercased() ?? ""),
        let url = upgraded(source) else { summary.failed += 1; continue }
      let host = url.host?.lowercased() ?? sourceHost.lowercased()
      let rules: RobotsRules
      if let cached = rulesByHost[host] { rules = cached }
      else {
        let robotsURL = URL(string: "\(url.scheme ?? "https")://\(url.host ?? host)/robots.txt")!
        let response = try? await client.fetch(robotsURL, nil)
        if Task.isCancelled { break }
        if let response, response.statusCode == 403 || response.statusCode == 429 {
          summary.stopped = .blocked(host); break
        }
        rules = RobotsRules(text: response.flatMap { $0.statusCode == 200 ? String(decoding: $0.data, as: UTF8.self) : nil } ?? "")
        rulesByHost[host] = rules
        delayByHost[host] = max(1, rules.crawlDelay ?? 0)
      }
      guard rules.allows(url) else { summary.disallowed += 1; continue }

      var candidates = [url]
      if URLComponents(url: url, resolvingAgainstBaseURL: false)?.query != nil,
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
        components.query = nil
        if let fullSize = components.url, fullSize != url { candidates = [fullSize, url] }
      }
      let result: (result: ImageResult, requests: Int)
      do {
        result = try await fetchImage(photo, candidates: candidates, host: host,
          delay: delayByHost[host] ?? 1, previousRequests: imageRequests)
      } catch is CancellationError { break }
      catch { summary.failed += 1; continue }
      imageRequests += result.requests
      switch result.result {
      case .added: summary.added += 1
      case .alreadyHadPicture: summary.alreadyHadPicture += 1
      case .failed: summary.failed += 1
      case let .blocked(blockedHost): summary.stopped = .blocked(blockedHost)
      }
      if summary.stopped != nil { break }
    }
    await progress(photos.count, photos.count)
    return summary
  }

  private func fetchImage(_ photo: PlaceListPhoto, candidates: [URL], host: String, delay: TimeInterval,
    previousRequests: Int) async throws -> (result: ImageResult, requests: Int) {
    var requests = 0
    for candidate in candidates {
      if previousRequests + requests > 0 {
        try await clock.sleep(for: .milliseconds(Int64(delay * 1_000)))
      }
      requests += 1
      let response: PictureFetchResponse
      do { response = try await client.fetch(candidate, Self.maximumImageBytes) }
      catch { continue }
      if response.statusCode == 403 || response.statusCode == 429 { return (.blocked(host), requests) }
      guard (200..<300).contains(response.statusCode), response.data.count <= Self.maximumImageBytes,
        let image = await Task.detached(priority: .userInitiated, operation: {
          ImageProcessing.process(response.data)
        }).value else { continue }
      let wrote = try await database.write { db in
        try PlaceImageOperations.addIfNone(image, to: photo.placeID, source: .list,
          sourceURL: candidate.absoluteString, now: dateNow, id: uuid(), in: db)
      }
      return (wrote == nil ? .alreadyHadPicture : .added, requests)
    }
    return (.failed, requests)
  }

  private func upgraded(_ url: URL) -> URL? {
    guard url.scheme?.lowercased() == "http" else { return url }
    guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
    components.scheme = "https"
    return components.url
  }
}
